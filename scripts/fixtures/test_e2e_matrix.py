"""Checks that the E2E workflow runs every platform and still reports the check branch protection requires."""
from pathlib import Path
import re
import unittest

WORKFLOW = Path(__file__).resolve().parents[2] / ".github/workflows/e2e.yml"


def job(name):
    match = re.search(rf"(?ms)^  {re.escape(name)}:\n(.*?)(?=^  \S|\Z)", WORKFLOW.read_text())
    return match.group(1) if match else ""


class MatrixTests(unittest.TestCase):
    def test_every_platform_runs_its_own_journeys(self):
        journeys = job("e2e")
        self.assertIn("      fail-fast: false\n", journeys)
        for platform in ("iOS", "tvOS", "macOS", "watchOS"):
            self.assertIn(f"- platform: {platform}\n", journeys)
        for part in ("board", "editing-1", "editing-2"):
            self.assertIn(f"            part: {part}\n", journeys)
        self.assertIn("        run: python3 scripts/e2e --platform ${{ matrix.platform }} ${{ matrix.part && format('--part {0}', matrix.part) || '' }}\n", journeys)

    def test_required_check_fails_when_any_platform_fails(self):
        gate = job("e2e-result")
        self.assertIn("    name: e2e\n", gate)
        self.assertIn("    needs: e2e\n", gate)
        self.assertIn("    if: ${{ always() }}\n", gate)
        self.assertIn("          RESULT: ${{ needs.e2e.result }}\n", gate)
        self.assertRegex(gate, r'(?m)^          test "\$RESULT" = success \|\| test "\$RESULT" = skipped$')


if __name__ == "__main__":
    unittest.main()
