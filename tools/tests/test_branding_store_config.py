import json
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class BrandingStoreConfigTests(unittest.TestCase):
    def test_asc_submit_config_and_screenshot_dirs_exist(self):
        cfg_path = ROOT / ".github" / "asc-submit.json"
        cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
        self.assertEqual(cfg["bundle_id"], "com.biermancollective.miradita.app")
        self.assertTrue((ROOT / cfg["metadata_doc"]).is_file())
        screenshots_root = ROOT / cfg["screenshots_dir"]
        self.assertTrue(screenshots_root.is_dir())
        for platform_cfg in cfg["platforms"].values():
            for folder in platform_cfg.get("screenshots", {}):
                slot_dir = screenshots_root / folder
                self.assertTrue(slot_dir.is_dir(), f"Missing screenshot dir: {slot_dir}")
                self.assertTrue(any(slot_dir.glob("*.png")), f"No PNGs in {slot_dir}")

    def test_branding_assets_and_export_compliance_plists(self):
        self.assertTrue((ROOT / "docs" / "branding" / "miradita-logo.svg").is_file())
        assets = json.loads((ROOT / "docs" / "branding" / "assets.json").read_text(encoding="utf-8"))
        self.assertIsInstance(assets, (dict, list))
        checker = ROOT / "tools" / "check-export-compliance.py"
        for plist in [
            ROOT / "App" / "Info.plist",
            ROOT / "App" / "MiraditaMobile-Info.plist",
            ROOT / "App" / "MiraditaMac-Info.plist",
        ]:
            res = subprocess.run([sys.executable, str(checker), str(plist)], capture_output=True, text=True, check=False)
            self.assertEqual(res.returncode, 0, f"{plist}: {res.stdout}\n{res.stderr}")


if __name__ == "__main__":
    unittest.main()
