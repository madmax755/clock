"""Exercise TestFlight upload checks without contacting Apple."""

import argparse
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import call, patch

import asc_dist_signing as asc


class TestFlightUploadTest(unittest.TestCase):
    def setUp(self):
        self.api = self.enterContext(patch.object(asc, "connect")).return_value
        self.apps = [{"id": "app-id", "attributes": {"bundleId": asc.BUNDLE}}]
        directory = self.enterContext(tempfile.TemporaryDirectory())
        self.output = Path(directory) / "output"
        self.enterContext(patch.dict(os.environ, {"GITHUB_OUTPUT": str(self.output)}))
        self.args = argparse.Namespace(build_name="0.1.8", build_number="2108")

    def test_skips_existing_build(self):
        self.api.get_all.side_effect = [self.apps, [{"id": "existing-build"}]]
        asc.check_upload(self.args)
        self.assertEqual(self.output.read_text(), "skip=true\n")
        self.assertEqual(self.api.get_all.call_count, 2)

    def test_skips_an_upload_still_processing(self):
        self.api.get_all.side_effect = [self.apps, [], [{"id": "existing-upload"}]]
        asc.check_upload(self.args)
        self.assertEqual(self.output.read_text(), "skip=true\n")
        self.assertEqual(
            self.api.get_all.call_args,
            call(
                "/v1/apps/app-id/buildUploads",
                {
                    "filter[cfBundleShortVersionString]": "0.1.8",
                    "filter[cfBundleVersion]": "2108",
                    "filter[platform]": "IOS",
                    "filter[state]": "PROCESSING,COMPLETE",
                },
            ),
        )

    def test_new_build_can_upload(self):
        self.api.get_all.side_effect = [self.apps, [], []]
        asc.check_upload(self.args)
        self.assertFalse(self.output.exists())

    def test_missing_app_fails(self):
        self.api.get_all.return_value = []
        with self.assertRaisesRegex(asc.Failure, "No App Store Connect app"):
            asc.check_upload(self.args)


if __name__ == "__main__":
    unittest.main()
