import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class ApplePlatformReadinessTests(unittest.TestCase):
    def test_project_yml_declares_all_five_apple_targets_and_readiness_doc_lists_them(self):
        project_yml = (ROOT / "project.yml").read_text(encoding="utf-8")
        readiness = (ROOT / "docs" / "release" / "apple-platform-readiness.md").read_text(encoding="utf-8")
        for target in ["Miradita", "MiraditaMobile", "MiraditaMac", "MiraditaWatch", "MiraditaVision"]:
            self.assertIn(f"  {target}:", project_yml, f"Missing target in project.yml: {target}")
            self.assertIn(f"`{target}`", readiness, f"Missing target in apple-platform-readiness.md: {target}")


if __name__ == "__main__":
    unittest.main()
