"""Exercise Play publication without contacting Google."""

import os
import unittest
from unittest.mock import Mock, call, patch

import play_internal_upload as play


class PlayUploadTest(unittest.TestCase):
    edit = f"{play.EDIT_PATH}/test-edit"
    upload = f"/upload{edit}/bundles?uploadType=media"
    code = 2108

    def setUp(self):
        self.client = Mock(spec=play.PlayClient)
        self.responses = {
            ("POST", play.EDIT_PATH): {"id": "test-edit"},
            ("GET", f"{self.edit}/tracks"): {"tracks": []},
            ("GET", f"{self.edit}/bundles"): {"bundles": [{"versionCode": 2107}]},
            ("GET", f"{self.edit}/apks"): {"apks": []},
            ("POST", self.upload): {"versionCode": self.code},
            ("PUT", f"{self.edit}/tracks/internal"): {},
            ("POST", f"{self.edit}:commit"): {},
            ("DELETE", self.edit): {},
        }
        self.client.request.side_effect = self.respond

    def respond(self, method, path, **kwargs):
        response = self.responses[(method, path)]
        if isinstance(response, Exception):
            raise response
        return response

    def publish(self):
        play.upload_internal(self.client, b"signed AAB", self.code, "0.1.8")

    def test_publishes_completed_internal_release(self):
        self.publish()
        self.assertEqual(
            self.client.request.call_args_list[-3:],
            [
                call("POST", self.upload, body=b"signed AAB", timeout=300),
                call(
                    "PUT",
                    f"{self.edit}/tracks/internal",
                    body={
                        "track": "internal",
                        "releases": [
                            {
                                "name": "0.1.8",
                                "status": "completed",
                                "versionCodes": ["2108"],
                            }
                        ],
                    },
                ),
                call("POST", f"{self.edit}:commit"),
            ],
        )

    def test_already_completed_version_is_a_no_op(self):
        self.responses[("GET", f"{self.edit}/tracks")] = {
            "tracks": [
                {
                    "track": "internal",
                    "releases": [{"status": "completed", "versionCodes": ["2108"]}],
                }
            ]
        }
        self.publish()
        self.assertEqual(
            self.client.request.call_args_list,
            [
                call("POST", play.EDIT_PATH, body={}),
                call("GET", f"{self.edit}/tracks"),
                call("DELETE", self.edit),
            ],
        )

    def test_rejects_equal_or_older_version_across_tracks_and_artifacts(self):
        for endpoint, payload in (
            ("bundles", {"bundles": [{"versionCode": 2108}]}),
            ("apks", {"apks": [{"versionCode": 2109}]}),
            (
                "tracks",
                {
                    "tracks": [
                        {
                            "track": "production",
                            "releases": [
                                {"status": "completed", "versionCodes": ["2109"]}
                            ],
                        }
                    ]
                },
            ),
        ):
            with self.subTest(endpoint=endpoint):
                self.client.request.reset_mock()
                with patch.dict(
                    self.responses, {("GET", f"{self.edit}/{endpoint}"): payload}
                ):
                    with self.assertRaisesRegex(play.Failure, "must be greater"):
                        self.publish()
                self.assertEqual(
                    self.client.request.call_args, call("DELETE", self.edit)
                )
                self.assertFalse(
                    any(
                        request.args[1] == self.upload
                        for request in self.client.request.call_args_list
                    )
                )

    def test_discards_edit_when_play_reports_wrong_version(self):
        self.responses[("POST", self.upload)] = {"versionCode": 2109}
        with self.assertRaisesRegex(play.Failure, "did not confirm"):
            self.publish()
        self.assertEqual(self.client.request.call_args, call("DELETE", self.edit))
        self.assertFalse(
            any(
                request.args[0] == "PUT"
                for request in self.client.request.call_args_list
            )
        )

    def test_discards_edit_on_commit_failure(self):
        self.responses[("POST", f"{self.edit}:commit")] = play.Failure("commit failed")
        with self.assertRaisesRegex(play.Failure, "commit failed"):
            self.publish()
        self.assertEqual(self.client.request.call_args, call("DELETE", self.edit))

    def test_retries_commit_when_play_requires_review_flag(self):
        commit = f"{self.edit}:commit"
        self.responses[("POST", commit)] = play.RequestFailure(
            "Play requires the flag", needs_review_flag=True
        )
        self.responses[("POST", f"{commit}?changesNotSentForReview=true")] = {}
        self.publish()
        self.assertEqual(
            self.client.request.call_args_list[-2:],
            [
                call("POST", commit),
                call("POST", f"{commit}?changesNotSentForReview=true"),
            ],
        )

    def test_missing_secret_fails_before_network_access(self):
        with (
            patch.dict(os.environ, {}, clear=True),
            patch.object(play, "urlopen") as urlopen,
        ):
            with self.assertRaisesRegex(play.Failure, "PLAY_SERVICE_ACCOUNT_JSON"):
                play.main()
        urlopen.assert_not_called()


if __name__ == "__main__":
    unittest.main()
