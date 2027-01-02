"""Exercise TestFlight signing and upload checks without contacting Apple."""

import argparse
from datetime import datetime, timedelta, timezone
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import call, patch

import asc_dist_signing as asc


class DistributionSigningTest(unittest.TestCase):
    def setUp(self):
        directory = self.enterContext(tempfile.TemporaryDirectory())
        self.work = Path(directory)
        self.api = self.enterContext(patch.object(asc, "connect")).return_value
        self.enterContext(patch.dict(os.environ, {
            "IOS_DISTRIBUTION_P12_BASE64": "cDEy",
            "IOS_DISTRIBUTION_P12_PASSWORD": "p12-password",
            "IOS_DISTRIBUTION_CERT_ID": "shared",
        }, clear=True))

    def test_requires_both_p12_secrets_before_contacting_apple(self):
        for secret in ("IOS_DISTRIBUTION_P12_BASE64", "IOS_DISTRIBUTION_P12_PASSWORD"):
            with self.subTest(secret=secret), patch.dict(os.environ, {secret: ""}):
                with self.assertRaisesRegex(asc.Failure, secret):
                    asc.credentials(self.work)
        asc.connect.assert_not_called()

    def test_both_static_profiles_skip_api(self):
        with patch.dict(os.environ, {
            "IOS_PROVISIONING_PROFILE_BASE64": "YXBw",
            "IOS_WIDGET_PROFILE_BASE64": "d2lkZ2V0",
        }):
            self.assertEqual(asc.credentials(self.work), ("p12-password", b"app", b"widget"))
        self.assertEqual((self.work / "signing.p12").read_bytes(), b"p12")
        asc.connect.assert_not_called()

    def test_certificate_serial_lookup(self):
        del os.environ["IOS_DISTRIBUTION_CERT_ID"]
        self.api.get_all.return_value = [
            {"id": "other", "attributes": {"serialNumber": "12"}},
            {"id": "shared", "attributes": {"serialNumber": "00abcd"}},
        ]
        p12 = self.work / "signing.p12"
        with patch.object(asc, "command", side_effect=[b"pem", b"serial=ABCD\n"]) as command:
            self.assertEqual(asc.distribution_certificate_id(self.api, p12), "shared")
        self.assertEqual(command.call_args_list, [
            call("openssl", "pkcs12", "-in", p12, "-clcerts", "-nokeys",
                 "-passin", "env:IOS_DISTRIBUTION_P12_PASSWORD"),
            call("openssl", "x509", "-noout", "-serial", input=b"pem"),
        ])
        self.api.get_all.assert_called_once_with(
            "/v1/certificates", {"filter[certificateType]": "DISTRIBUTION"})

    def test_static_override_applies_only_to_its_bundle(self):
        for secret, dynamic_bundle in (
            ("IOS_PROVISIONING_PROFILE_BASE64", asc.WIDGET),
            ("IOS_WIDGET_PROFILE_BASE64", asc.BUNDLE),
        ):
            with self.subTest(secret=secret), patch.dict(os.environ, {secret: "c3RhdGlj"}):
                with patch.object(asc, "app_store_profile", return_value=b"dynamic") as fetch:
                    _, app, widget = asc.credentials(self.work)
                self.assertEqual((app, widget), (b"static", b"dynamic") if dynamic_bundle == asc.WIDGET
                                 else (b"dynamic", b"static"))
                self.assertEqual(fetch.call_count, 1)
                self.assertEqual(fetch.call_args.args[2:4], (dynamic_bundle, "shared"))

    def test_reuses_app_profile_and_creates_widget_profile(self):
        def profile(bundle, cert, days):
            return {
                "attributes": {
                    "expirationDate": (datetime.now(timezone.utc) + timedelta(days=days)).isoformat(),
                    "profileContent": "YXBw",
                },
                "relationships": {
                    "bundleId": {"data": {"id": bundle}},
                    "certificates": {"data": [{"id": cert}]},
                },
            }

        def bundle(identifier, resource_id):
            return [{"id": resource_id, "attributes": {"identifier": identifier, "platform": "IOS"}}]

        self.api.get_all.side_effect = [
            [profile("app", "shared", 30), profile("widget", "shared", 6),
             profile("widget", "other", 30)],
            bundle(asc.BUNDLE, "app"),
            bundle(asc.WIDGET, "widget"),
        ]
        self.api.request.return_value = {"data": {"attributes": {"profileContent": "d2lkZ2V0"}}}
        self.assertEqual(asc.credentials(self.work), ("p12-password", b"app", b"widget"))
        self.assertEqual(self.api.get_all.call_args_list, [
            call("/v1/profiles", {"filter[profileType]": "IOS_APP_STORE",
                                 "filter[profileState]": "ACTIVE", "include": "bundleId,certificates"}),
            call("/v1/bundleIds", {"filter[identifier]": asc.BUNDLE}),
            call("/v1/bundleIds", {"filter[identifier]": asc.WIDGET}),
        ])
        self.api.request.assert_called_once_with("POST", "/v1/profiles", body={"data": {
            "type": "profiles",
            "attributes": {"name": self.work.name + "-widget", "profileType": "IOS_APP_STORE"},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": "widget"}},
                "certificates": {"data": [{"type": "certificates", "id": "shared"}]},
            },
        }})

    def test_cleanup_ignores_legacy_remote_resource_markers(self):
        work = self.work / "signing"
        work.mkdir()
        asc.register(work, "bundle-id", asc.BUNDLE)
        asc.register(work, "cert-id", "legacy-cert")
        asc.register(work, "profile-id", "legacy-profile")
        asc.cleanup(work)
        self.assertFalse(work.exists())
        asc.connect.assert_not_called()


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
