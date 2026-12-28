"""Contract checks for the E2E and Native checks workflows."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
E2E_WORKFLOW = ROOT / ".github/workflows/e2e.yml"
CI_WORKFLOW = ROOT / ".github/workflows/ci.yml"

FORK_GATE = "(github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository)"
PRIVATE_MANUAL_GATE = "(toJSON(github.event.repository.private) == 'false' || (github.ref == 'refs/heads/main' && github.event_name == 'workflow_dispatch'))"
PRIVATE_ANY_MAIN_GATE = "if: ${{ toJSON(github.event.repository.private) == 'false' || (github.ref == 'refs/heads/main' && (github.event_name == 'push' || github.event_name == 'workflow_dispatch')) }}"


def changes_gate(output):
    """Skip only when the changes job succeeded and found nothing relevant."""
    return f"(needs.changes.result != 'success' || needs.changes.outputs.{output} == 'true')"


def job_block(text, name):
    match = re.search(rf"\n  {re.escape(name)}:\n(.*?)(?=\n  [A-Za-z0-9_-]+:|\Z)", text, re.S)
    if not match:
        raise AssertionError(f"missing workflow job {name}")
    return match.group(1)


class E2EWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.e2e = E2E_WORKFLOW.read_text()
        self.ci = CI_WORKFLOW.read_text()

    def test_e2e_workflow_skips_macos_on_pr_and_runs_all_journeys_on_main(self):
        self.assertRegex(
            self.e2e,
            r"(?m)^on:\n  pull_request:\n  push:\n    branches: \[main\]\n    paths-ignore:\n      - '\*\*/\*\.md'\n      - 'docs/\*\*'\n      - '\.github/ISSUE_TEMPLATE/\*\*'\n  workflow_dispatch:",
        )
        job = job_block(self.e2e, "e2e")
        self.assertIn("if: ${{ github.event_name != 'pull_request' }}", job)
        self.assertIn("runs-on: macos-26", job)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode_26.5.app/Contents/Developer", job)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer", job)
        timeout = re.search(r"timeout-minutes: (\d+)", job)
        self.assertIsNotNone(timeout)
        self.assertGreaterEqual(int(timeout.group(1)), 75)
        self.assertIn("run: python3 scripts/e2e", job)

    def test_ci_workflow_skips_macos_jobs_on_prs_with_private_gating(self):
        self.assertRegex(
            self.ci,
            r"(?m)^on:\n  push:\n    branches: \[main\]\n    paths-ignore:\n      - '\*\*/\*\.md'\n      - 'docs/\*\*'\n      - '!docs/branding/\*\*'\n      - '!docs/release/\*\*'\n      - '\.github/ISSUE_TEMPLATE/\*\*'\n  pull_request:",
        )
        portable = job_block(self.ci, "portable")
        native = job_block(self.ci, "native")
        self.assertIn(PRIVATE_ANY_MAIN_GATE, portable)
        self.assertIn("runs-on: ubuntu-latest", portable)
        self.assertIn(f"if: ${{{{ !cancelled() && github.event_name != 'pull_request' && {PRIVATE_MANUAL_GATE} && {changes_gate('native')} }}}}", native)
        self.assertIn("runs-on: macos-26", native)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode_26.5.app/Contents/Developer", native)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer", native)
        self.assertIn("if: ${{ runner.environment != 'self-hosted' }}", native)
        self.assertNotIn("python3.14", native)

        macos = job_block(self.ci, "macos-ui-e2e")
        self.assertIn(f"if: ${{{{ !cancelled() && github.event_name != 'pull_request' && {PRIVATE_MANUAL_GATE} && {changes_gate('apple')} }}}}", macos)
        self.assertIn("runs-on: macos-26", macos)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode_26.5.app/Contents/Developer", macos)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer", macos)
        timeout = re.search(r"timeout-minutes: (\d+)", macos)
        self.assertIsNotNone(timeout)
        self.assertGreaterEqual(int(timeout.group(1)), 30)
        self.assertIn("test \"$(xcodebuild -version | sed -n '1p')\" = 'Xcode 26.5'", macos)
        self.assertIn("if [ \"${{ runner.environment }}\" != \"self-hosted\" ]; then", macos)
        self.assertIn("run: python3 scripts/e2e --platform macOS", macos)

    def test_portable_job_runs_workflow_contract_test(self):
        portable = job_block(self.ci, "portable")
        self.assertIn("python3 -m unittest discover -s tools/tests -p test_workflow_e2e.py", portable)

    def test_portable_job_runs_native_swiftui_guard_as_its_own_step(self):
        portable = job_block(self.ci, "portable")
        self.assertIn("      - name: Check native SwiftUI patterns\n"
                      "        run: python3 -m unittest discover -s tools/tests -p test_native_swiftui.py\n", portable)

    def test_portable_job_runs_reviewer_sandbox_and_tvos_verifier_tests(self):
        portable = job_block(self.ci, "portable")
        self.assertIn("python3 -B -m unittest discover -s tools/tests -p 'test_tvos_*.py'", portable)
        self.assertIn("node --test --test-concurrency=2 services/miradita-worker/test/*.test.mjs", portable)


if __name__ == "__main__":
    unittest.main()
