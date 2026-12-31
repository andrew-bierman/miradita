"""Dispatch tests for scripts/e2e using stub Xcode tools, runnable without macOS."""
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import unittest
import ast

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/e2e"

XCODEBUILD_STUB = '''#!/usr/bin/env python3
import json, os, re, sys
from pathlib import Path

args = sys.argv[1:]
log = os.environ["FAKE_XCODEBUILD_LOG"]
env = {key: value for key, value in os.environ.items() if key.startswith("TEST_RUNNER_")}
with open(log, "a") as handle:
    handle.write(json.dumps({"args": args, "env": env}) + "\\n")
joined = " ".join(args)
fail = os.environ.get("FAKE_FAIL")
if fail and fail in joined:
    print("simulated xcodebuild failure", file=sys.stderr)
    sys.exit(65)
result = Path(args[args.index("-resultBundlePath") + 1])
result.mkdir(parents=True, exist_ok=True)
if "-only-testing:MiraditaMacUITests/DashboardMacUITests" in args:
    passed = len(re.findall(r"\\bfunc (test\\w+)\\(", Path("MacUITests/DashboardMacUITests.swift").read_text()))
elif "-only-testing:MiraditaMobileUITests/DashboardMobileUITests" in args:
    passed = len(re.findall(r"\\bfunc (test\\w+)\\(", Path("MobileUITests/DashboardMobileUITests.swift").read_text()))
elif "-only-testing:MiraditaWatchUITests/DashboardWatchUITests" in args:
    passed = len(re.findall(r"\\bfunc (test\\w+)\\(", Path("WatchUITests/DashboardWatchUITests.swift").read_text()))
elif "-only-testing:MiraditaUITests/DashboardCustomizationUITests" in args:
    passed = len(re.findall(r"\\bfunc (test\\w+)\\(", Path("UITests/DashboardCustomizationUITests.swift").read_text()))
elif "-testPlan" in args:
    plan = json.loads(Path("UITests/MiraditaCloud.xctestplan").read_text())
    passed = sum(len(target["selectedTests"]) for target in plan["testTargets"])
else:
    passed = 1
skipped = 1 if os.environ.get("FAKE_SKIP") else 0
(result / "summary.json").write_text(json.dumps({"passedTests": passed, "skippedTests": skipped}))
'''

XCRUN_STUB = '''#!/usr/bin/env python3
import json, sys
from pathlib import Path

args = sys.argv[1:]
simctl_log = Path(__import__("os").environ["FAKE_SIMCTL_LOG"])
if args[:1] == ["simctl"]:
    with simctl_log.open("a") as handle:
        handle.write(" ".join(args) + "\\n")
    if args[1] == "create":
        print("FAKE-SIMULATOR-UDID")
    sys.exit(0)
if args[:1] == ["xcresulttool"]:
    path = Path(args[args.index("--path") + 1])
    print((path / "summary.json").read_text())
    sys.exit(0)
sys.exit(2)
'''


class E2EScriptTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.bin = base / "bin"
        self.bin.mkdir()
        self.xcodebuild_log = base / "xcodebuild.log"
        self.simctl_log = base / "simctl.log"
        self.simctl_log.write_text("")
        self.scratch = base / "scratch"
        self.scratch.mkdir()
        for name, body in (("xcodebuild", XCODEBUILD_STUB), ("xcrun", XCRUN_STUB)):
            stub = self.bin / name
            stub.write_text(body)
            stub.chmod(stub.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    def tearDown(self):
        self.tmp.cleanup()

    def run_script(self, *args, extra_env=None, with_stubs=True):
        env = dict(os.environ)
        env["TMPDIR"] = str(self.scratch)
        env["FAKE_XCODEBUILD_LOG"] = str(self.xcodebuild_log)
        env["FAKE_SIMCTL_LOG"] = str(self.simctl_log)
        if with_stubs:
            env["PATH"] = str(self.bin) + os.pathsep + env["PATH"]
        else:
            env["PATH"] = os.path.dirname(sys.executable) + os.pathsep + "/usr/bin" + os.pathsep + "/bin"
        for key in ("FAKE_FAIL", "FAKE_SKIP"):
            env.pop(key, None)
        env.update(extra_env or {})
        return subprocess.run([sys.executable, str(SCRIPT), *args], cwd=ROOT, env=env,
                              text=True, capture_output=True)

    def xcodebuild_calls(self):
        if not self.xcodebuild_log.exists():
            return []
        return [json.loads(line) for line in self.xcodebuild_log.read_text().splitlines() if line]

    def assert_success(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_dry_run_prints_all_journeys_without_xcode(self):
        result = self.run_script("--dry-run", with_stubs=False)
        self.assert_success(result)
        self.assertEqual(self.xcodebuild_calls(), [])
        self.assertIn("Running 6 macOS tests", result.stdout)
        self.assertIn("-scheme MiraditaMac", result.stdout)
        self.assertIn("-destination platform=macOS", result.stdout)
        self.assertIn("-only-testing:MiraditaMacUITests/DashboardMacUITests", result.stdout)
        self.assertIn("-only-testing:MiraditaMobileUITests/DashboardMobileUITests", result.stdout)
        self.assertIn("-testPlan MiraditaCloud", result.stdout)
        self.assertIn("Running 14 tvOS tests", result.stdout)
        self.assertIn("Running 6 tvOS tests", result.stdout)
        self.assertIn("-only-testing:MiraditaUITests/DashboardCustomizationUITests", result.stdout)
        self.assertIn("Running 2 watchOS tests", result.stdout)
        self.assertIn("-only-testing:MiraditaWatchUITests/DashboardWatchUITests", result.stdout)
        self.assertNotIn("TEST_RUNNER", result.stdout)

    def test_platform_choices_include_macOS_and_reject_unknown(self):
        help_result = self.run_script("--help", with_stubs=False)
        self.assertIn("--platform {iOS,tvOS,macOS,watchOS}", help_result.stdout)
        self.assertIn("--part {board,editing-1,editing-2}", help_result.stdout)
        self.assertIn("--dry-run", help_result.stdout)
        bad = self.run_script("--platform", "linux", with_stubs=False)
        self.assertNotEqual(bad.returncode, 0)
        bad_part = self.run_script("--platform", "tvOS", "--part", "bogus", with_stubs=False)
        self.assertNotEqual(bad_part.returncode, 0)
        non_tvos = self.run_script("--platform", "iOS", "--part", "board", with_stubs=False)
        self.assertNotEqual(non_tvos.returncode, 0)
        self.assertIn("--part requires --platform tvOS", non_tvos.stderr)
        no_platform = self.run_script("--part", "board", with_stubs=False)
        self.assertNotEqual(no_platform.returncode, 0)

    def test_dry_run_tvOS_board_part_runs_only_board_journeys(self):
        result = self.run_script("--platform", "tvOS", "--part", "board", "--dry-run", with_stubs=False)
        self.assert_success(result)
        self.assertIn("Running 14 tvOS tests", result.stdout)
        self.assertIn("-testPlan MiraditaCloud", result.stdout)
        self.assertIn("-only-testing:MiraditaUITests/SessionPersistenceUITests/testRememberRelaunchAndForgetWithLoopbackFixture", result.stdout)
        self.assertIn("-only-testing:MiraditaUITests/FlowStateUITests/testLoadingOfflineAndRecovery", result.stdout)
        self.assertNotIn("DashboardCustomizationUITests", result.stdout)
        self.assertNotIn("Running 6 tvOS tests", result.stdout)

    def test_dry_run_tvOS_editing_parts_run_only_their_tests(self):
        expected = {
            "editing-1": ["testHealthyKitchenSinkPagesDetailsAndTypedFieldChoices",
                          "testNestedFieldsSectionsAndBoardTitleStayInParentTransaction"],
            "editing-2": ["testNormalSettingsMetricGroupToggleSurvivesViewAndRelaunch",
                          "testStandaloneFieldLabelsInheritCancelSaveResetAndRelaunch",
                          "testFirstCardFormAcceptsExplicitEmptySectionsAndCancelPreservesEmptyBoard",
                          "testCardFormsCancelDuplicateRemovalSaveAndRelaunch"],
        }
        for part, tests in expected.items():
            with self.subTest(part=part):
                result = self.run_script("--platform", "tvOS", "--part", part, "--dry-run", with_stubs=False)
                self.assert_success(result)
                self.assertIn(f"Running {len(tests)} tvOS tests", result.stdout)
                for test in tests:
                    self.assertIn(f"-only-testing:MiraditaUITests/DashboardCustomizationUITests/{test}", result.stdout)
                self.assertNotIn("-testPlan", result.stdout)
                self.assertNotIn("SessionPersistenceUITests", result.stdout)
                self.assertNotIn("FlowStateUITests", result.stdout)
                self.assertNotIn("-only-testing:MiraditaUITests/DashboardCustomizationUITests ", result.stdout)

    def test_customization_parts_cover_every_test(self):
        tree = ast.parse(SCRIPT.read_text())
        parts = next(ast.literal_eval(node.value) for node in tree.body
                     if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "CUSTOMIZATION_PARTS" for t in node.targets))
        swift_tests = re.findall(r"\bfunc (test\w+)\(", (ROOT / "UITests/DashboardCustomizationUITests.swift").read_text())
        assigned = [test for part in parts.values() for test in part]
        self.assertEqual(sorted(assigned), sorted(swift_tests))
        self.assertEqual(len(assigned), len(set(assigned)))

    def test_customization_part_guard_names_unassigned_test(self):
        # A copy of the runner with one extra test must fail before any fixture starts.
        copy = Path(self.tmp.name) / "copy"
        for relative in ("scripts/e2e", "tools/test-beszel-session-server.py",
                         "tools/test-flow-state-server.py", "tools/test-source-fields-server.py",
                         "UITests/MiraditaCloud.xctestplan", "UITests/DashboardCustomizationUITests.swift"):
            target = copy / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text((ROOT / relative).read_text())
        swift = copy / "UITests/DashboardCustomizationUITests.swift"
        swift.write_text(swift.read_text() + "\nfunc testUnassignedGuardProbe() {}\n")
        env = dict(os.environ)
        env["TMPDIR"] = str(self.scratch)
        env["PATH"] = os.path.dirname(sys.executable) + os.pathsep + "/usr/bin" + os.pathsep + "/bin"
        result = subprocess.run([sys.executable, str(copy / "scripts/e2e"), "--platform", "tvOS", "--part", "board", "--dry-run"],
                                 cwd=copy, env=env, text=True, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("testUnassignedGuardProbe", result.stderr)

    def test_macOS_journey_dispatches_mac_ui_target_without_simulator(self):
        result = self.run_script("--platform", "macOS")
        self.assert_success(result)
        calls = self.xcodebuild_calls()
        self.assertEqual(len(calls), 1)
        args = calls[0]["args"]
        self.assertEqual(args[args.index("-scheme") + 1], "MiraditaMac")
        self.assertEqual(args[args.index("-destination") + 1], "platform=macOS")
        self.assertIn("-only-testing:MiraditaMacUITests/DashboardMacUITests", args)
        self.assertIn("CODE_SIGNING_ALLOWED=YES", args)
        self.assertIn("CODE_SIGN_IDENTITY=-", args)
        self.assertIn("CODE_SIGN_ENTITLEMENTS=", args)
        self.assertEqual(self.simctl_log.read_text(), "")

    def test_macOS_failure_exits_nonzero(self):
        result = self.run_script("--platform", "macOS", extra_env={"FAKE_FAIL": "MiraditaMacUITests"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(len(self.xcodebuild_calls()), 1)
        self.assertIn("simulated xcodebuild failure", result.stderr)

    def test_macOS_skip_fails_expected_count_gate(self):
        result = self.run_script("--platform", "macOS", extra_env={"FAKE_SKIP": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Expected 6 UI passes, got 6 with 1 skipped", result.stderr)

    def test_a_skipped_watch_or_customization_test_fails_the_run(self):
        for platform in ("watchOS", "tvOS"):
            result = self.run_script("--platform", platform, extra_env={"FAKE_SKIP": "1"})
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("with 1 skipped", result.stderr)

    def test_default_run_covers_every_platform_in_order(self):
        result = self.run_script()
        self.assert_success(result)
        calls = self.xcodebuild_calls()
        self.assertEqual(len(calls), 7)
        schemes = [call["args"][call["args"].index("-scheme") + 1] for call in calls]
        self.assertEqual(schemes, ["MiraditaMobile", "MiraditaCloud", "MiraditaCloud", "MiraditaCloud", "MiraditaCloud", "MiraditaMac", "MiraditaWatch"])
        destinations = [call["args"][call["args"].index("-destination") + 1] for call in calls]
        self.assertEqual(destinations[:5], ["platform=iOS Simulator,id=FAKE-SIMULATOR-UDID"]
                         + ["platform=tvOS Simulator,id=FAKE-SIMULATOR-UDID"] * 4)
        self.assertEqual(destinations[5:], ["platform=macOS", "platform=watchOS Simulator,id=FAKE-SIMULATOR-UDID"])
        self.assertEqual(calls[1]["args"][calls[1]["args"].index("-resultBundlePath") + 1].rsplit("/", 1)[-1], "ui.xcresult")
        self.assertEqual(calls[2]["args"][calls[2]["args"].index("-resultBundlePath") + 1].rsplit("/", 1)[-1], "session.xcresult")
        self.assertEqual(calls[3]["args"][calls[3]["args"].index("-resultBundlePath") + 1].rsplit("/", 1)[-1], "flow.xcresult")
        self.assertTrue(calls[2]["env"]["TEST_RUNNER_MIRADITA_SESSION_FIXTURE_ORIGIN"].startswith("http://127.0.0.1:"))
        self.assertTrue(calls[3]["env"]["TEST_RUNNER_FLOW_FIXTURE_ORIGIN"].startswith("http://127.0.0.1:"))
        self.assertIn("-only-testing:MiraditaUITests/DashboardCustomizationUITests", calls[4]["args"])
        self.assertEqual(calls[4]["env"]["TEST_RUNNER_SOURCE_FIELDS_DISPOSABLE_SIMULATOR"], "1")
        self.assertTrue(calls[4]["env"]["TEST_RUNNER_SOURCE_FIELDS_FIXTURE_ORIGIN"].startswith("http://127.0.0.1:"))
        simctl = self.simctl_log.read_text().splitlines()
        self.assertEqual(sum(line.startswith("simctl create ") for line in simctl), 3)
        self.assertEqual(sum(line.startswith("simctl delete ") for line in simctl), 3)


if __name__ == "__main__":
    unittest.main()
