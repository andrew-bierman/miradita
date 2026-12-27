from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parents[1]


class PlistVerifierFailures(unittest.TestCase):
    """A bad plist is a reported failure with exit 1, never a Python traceback."""

    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)

    def run_tool(self, script, *args):
        result = subprocess.run([sys.executable, TOOLS / script, *map(str, args)], capture_output=True, text=True)
        self.assertNotIn("Traceback", result.stderr)
        return result

    def archive(self, app_info, application_path="Applications/S.app"):
        archive = self.root / "archive"
        info = archive / "Products" / "Applications/S.app/Contents/Info.plist"
        info.parent.mkdir(parents=True, exist_ok=True)
        (archive / "Info.plist").write_bytes(plistlib.dumps({"ApplicationProperties": {"ApplicationPath": application_path}}))
        info.write_bytes(app_info)
        return archive

    def test_mac_archive_accepts_a_valid_declaration(self):
        app = {"CFBundleSupportedPlatforms": ["MacOSX"], "ITSAppUsesNonExemptEncryption": False}
        self.assertEqual(self.run_tool("verify_mac_archive.py", self.archive(plistlib.dumps(app))).returncode, 0)

    def test_mac_archive_reports_malformed_xml_plist(self):
        result = self.run_tool("verify_mac_archive.py", self.archive(b"<plist><dict><key>x"))
        self.assertEqual(result.returncode, 1)
        self.assertIn("Cannot read macOS archive metadata", result.stderr)

    def test_mac_archive_reports_non_dictionary_plist(self):
        result = self.run_tool("verify_mac_archive.py", self.archive(plistlib.dumps([1])))
        self.assertEqual(result.returncode, 1)
        self.assertIn("Cannot read macOS archive metadata", result.stderr)

    def test_mac_archive_rejects_metadata_pointing_outside_the_archive(self):
        app = {"CFBundleSupportedPlatforms": ["MacOSX"], "ITSAppUsesNonExemptEncryption": False}
        outside = self.root / "Outside.app/Contents"
        outside.mkdir(parents=True)
        (outside / "Info.plist").write_bytes(plistlib.dumps(app))
        archive = self.archive(plistlib.dumps(app), application_path="../../Outside.app")
        result = self.run_tool("verify_mac_archive.py", archive)
        self.assertEqual(result.returncode, 1)
        self.assertIn("outside the archive", result.stderr)

    def test_export_compliance_reports_malformed_xml_plist(self):
        bad = self.root / "bad.plist"
        bad.write_text("<?xml version='1.0'?><plist><dict>")
        result = self.run_tool("check-export-compliance.py", bad)
        self.assertEqual(result.returncode, 1)
        self.assertTrue(result.stderr.strip())

    def test_export_compliance_accepts_boolean_false(self):
        good = self.root / "good.plist"
        good.write_bytes(plistlib.dumps({"ITSAppUsesNonExemptEncryption": False}))
        self.assertEqual(self.run_tool("check-export-compliance.py", good).returncode, 0)


if __name__ == "__main__":
    unittest.main()
