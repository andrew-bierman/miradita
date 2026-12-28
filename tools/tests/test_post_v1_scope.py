import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class PostV1ScopeTests(unittest.TestCase):
    def test_post_v1_evaluation_covers_homarr_ha_android_and_release_policy_excludes_homarr(self):
        eval_doc = (ROOT / "docs" / "plans" / "post-v1-evaluation.md").read_text(encoding="utf-8")
        for needle in ["HomarrBoardImporter", "HomarrStatistics", "Home Assistant", "Android"]:
            self.assertIn(needle, eval_doc)

        policy_src = (ROOT / "Sources" / "DashboardCore" / "CapabilityPolicy.swift").read_text(encoding="utf-8")
        match = re.search(r"static let release\s*=\s*try!\s*CapabilityPolicy\(enabled:\s*\[([^\]]+)\]\)", policy_src)
        self.assertIsNotNone(match, "Missing CapabilityPolicy.release definition")
        self.assertNotIn("homarrImport", match.group(1), "homarrImport must stay disabled in Release")


if __name__ == "__main__":
    unittest.main()
