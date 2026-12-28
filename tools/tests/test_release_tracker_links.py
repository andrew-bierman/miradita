import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class ReleaseTrackerLinksTests(unittest.TestCase):
    def test_release_tracker_referenced_docs_and_tests_exist(self):
        tracker = (ROOT / "docs" / "release" / "release-tracker.md").read_text(encoding="utf-8")
        doc_paths = re.findall(r"`(docs/[^`]+\.md)`", tracker)
        self.assertGreaterEqual(len(doc_paths), 8)
        for rel in doc_paths:
            self.assertTrue((ROOT / rel).is_file(), f"Missing doc: {rel}")

        swift_tests = list((ROOT / "Tests" / "DashboardCoreTests").glob("*.swift"))
        swift_names = {p.stem for p in swift_tests}
        for name in re.findall(r"`([A-Za-z0-9]+Tests)`", tracker):
            if name.endswith("UITests"):
                continue
            self.assertIn(name, swift_names, f"Missing Swift test file: {name}.swift")

        py_tests = {p.name for p in (ROOT / "tools" / "tests").glob("test_*.py")}
        for name in re.findall(r"`(test_[a-z0-9_]+\.py)`", tracker):
            self.assertIn(name, py_tests, f"Missing Python test file: {name}")


if __name__ == "__main__":
    unittest.main()
