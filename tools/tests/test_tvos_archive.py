from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest


class ArchiveChecks(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.props = dict(ApplicationPath="Applications/Sample.app",
                          CFBundleIdentifier="example.test", CFBundleVersion="17",
                          CFBundleShortVersionString="1.2.3")
        self.app = dict(self.props, CFBundleSupportedPlatforms=["AppleTVOS"],
                        ITSAppUsesNonExemptEncryption=False)
        self.info = self.root / "Products/Applications/Sample.app/Info.plist"
        self.info.parent.mkdir(parents=True)

    def check(self, expected, encryption="false"):
        metadata = {"ApplicationProperties": self.props}
        (self.root / "Info.plist").write_bytes(plistlib.dumps(metadata))
        self.info.write_bytes(plistlib.dumps(self.app, fmt=plistlib.FMT_BINARY))
        command = [sys.executable, Path(__file__).resolve().parents[1] / "verify_tvos_archive.py",
                   self.root, "--bundle", "example.test", "--version", "1.2.3",
                   "--build", "17", "--encryption", encryption]
        result = subprocess.run(command, capture_output=True, text=True)
        self.assertEqual(result.returncode, expected, result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_exact_booleans(self):
        self.check(0)
        for value in [0, "false", True]:
            self.app["ITSAppUsesNonExemptEncryption"] = value
            self.check(1)
        self.check(0, "true")
        del self.app["ITSAppUsesNonExemptEncryption"]
        self.check(1)

    def test_identity_must_match_both_plists(self):
        for target in [self.props, self.app]:
            for key in ["CFBundleIdentifier", "CFBundleVersion", "CFBundleShortVersionString"]:
                with self.subTest(key=key, archive=target is self.props):
                    original = target[key]
                    target[key] = "different"
                    self.check(1)
                    target[key] = original

    def test_reject_simulator_and_traversal(self):
        self.app["CFBundleSupportedPlatforms"] = ["AppleTVSimulator"]
        self.check(1)
        self.app["CFBundleSupportedPlatforms"] = ["AppleTVOS"]
        self.props["ApplicationPath"] = "Applications/../Applications/Sample.app"
        self.check(1)
