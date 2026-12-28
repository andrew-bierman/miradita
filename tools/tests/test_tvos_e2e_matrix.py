import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class TvosE2EMatrixTests(unittest.TestCase):
    def test_miradita_cloud_xctestplan_tests_exist_in_swift_and_matrix(self):
        plan = json.loads((ROOT / "UITests" / "MiraditaCloud.xctestplan").read_text(encoding="utf-8"))
        matrix = (ROOT / "docs" / "release" / "tvos-e2e-matrix.md").read_text(encoding="utf-8")
        selected = [
            entry
            for target in plan["testTargets"]
            for entry in target["selectedTests"]
        ]
        self.assertGreaterEqual(len(selected), 14)
        for entry in selected:
            self.assertIn(entry, matrix, f"Missing from tvos-e2e-matrix.md: {entry}")
            cls, method = entry.removesuffix("()").split("/", 1)
            swift_source = (ROOT / "UITests" / f"{cls}.swift").read_text(encoding="utf-8")
            self.assertIn(f"func {method}(", swift_source, f"Missing {method} in {cls}.swift")


if __name__ == "__main__":
    unittest.main()
