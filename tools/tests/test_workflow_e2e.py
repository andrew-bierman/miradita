"""Contract checks for the E2E, Native checks and TestFlight release workflows."""
from pathlib import Path
import plistlib
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
E2E_WORKFLOW = ROOT / ".github/workflows/e2e.yml"
CI_WORKFLOW = ROOT / ".github/workflows/ci.yml"
TESTFLIGHT_WORKFLOW = ROOT / ".github/workflows/testflight.yml"
EXPORT_OPTIONS = ROOT / "App/ExportOptions-AppStore.plist"
PROJECT_YML = ROOT / "project.yml"
PBXPROJ = ROOT / "Miradita.xcodeproj/project.pbxproj"
TESTFLIGHT_BUNDLE_ID = "com.biermancollective.miradita.app"
TEAM_ID = "666HGMV2LU"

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


def concurrency_settings(text, indent=0):
    """Return the settings of the concurrency block at the given indentation, without comments."""
    pad = " " * indent
    match = re.search(rf"(?m)^{pad}concurrency:\n((?:{pad}  .*(?:\n|\Z))+)", text)
    if not match:
        raise AssertionError(f"missing concurrency block at indent {indent}")
    lines = [line.strip() for line in match.group(1).splitlines()]
    return dict(line.split(": ", 1) for line in lines if not line.startswith("#"))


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
        self.assertIn("runs-on: ${{ matrix.platform == 'iOS' && 'macos-26' || 'macos-latest' }}", job)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode_26.5.app/Contents/Developer", job)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer", job)
        timeout = re.search(r"timeout-minutes: (\d+)", job)
        self.assertIsNotNone(timeout)
        self.assertGreaterEqual(int(timeout.group(1)), 75)
        self.assertIn("run: python3 scripts/e2e", job)

    def test_ci_workflow_skips_native_job_on_prs_with_private_gating(self):
        self.assertRegex(
            self.ci,
            r"(?m)^on:\n  push:\n    branches: \[main\]\n    paths-ignore:\n      - '\*\*/\*\.md'\n      - 'docs/\*\*'\n      - '!docs/branding/\*\*'\n      - '!docs/release/\*\*'\n      - '\.github/ISSUE_TEMPLATE/\*\*'\n  pull_request:",
        )
        portable = job_block(self.ci, "portable")
        native = job_block(self.ci, "native")
        self.assertIn(PRIVATE_ANY_MAIN_GATE, portable)
        self.assertIn("runs-on: ubuntu-latest", portable)
        self.assertIn(f"if: ${{{{ !cancelled() && github.event_name != 'pull_request' && {PRIVATE_MANUAL_GATE} && {changes_gate('native')} }}}}", native)
        self.assertIn("runs-on: macos-latest", native)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode_26.5.app/Contents/Developer", native)
        self.assertIn("DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer", native)
        self.assertIn("if: ${{ runner.environment != 'self-hosted' }}", native)
        self.assertNotIn("python3.14", native)

    def test_macos_journeys_run_only_in_the_e2e_matrix(self):
        # Any call to the journey runner, not only `--platform macOS`: with no platform it runs them all.
        self.assertNotIn("scripts/e2e", self.ci)
        self.assertNotIn("\n  macos-ui-e2e:\n", self.ci)
        journeys = job_block(self.e2e, "e2e")
        for platform in ("iOS", "tvOS", "macOS", "watchOS"):
            self.assertIn(f"- platform: {platform}", journeys)
        for part in ("board", "editing-1", "editing-2"):
            self.assertIn(f"            part: {part}\n", journeys)
        self.assertIn("run: python3 scripts/e2e --platform ${{ matrix.platform }} ${{ matrix.part && format('--part {0}', matrix.part) || '' }}", journeys)

    def test_native_checks_finish_on_main_and_cancel_superseded_pull_request_runs(self):
        self.assertEqual(
            concurrency_settings(self.ci),
            {
                "group": "${{ github.workflow }}-${{ github.ref }}",
                "cancel-in-progress": "${{ github.ref != 'refs/heads/main' }}",
            },
        )

    def test_e2e_main_runs_do_not_share_a_workflow_group_but_pull_requests_do(self):
        self.assertEqual(
            concurrency_settings(self.e2e),
            {
                "group": "${{ github.workflow }}-${{ github.ref == 'refs/heads/main' && github.run_id || github.ref }}",
                "cancel-in-progress": "true",
            },
        )

    def test_e2e_hosted_platforms_finish_on_main_while_newer_runs_replace_ios(self):
        self.assertEqual(
            concurrency_settings(job_block(self.e2e, "e2e"), indent=4),
            {
                "group": "e2e-${{ matrix.platform }}-${{ matrix.part || 'all' }}-${{ github.ref }}",
                "cancel-in-progress": "${{ github.ref != 'refs/heads/main' || matrix.platform == 'iOS' }}",
            },
        )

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


def step_block(text, name):
    match = re.search(rf"      - name: {re.escape(name)}\n(.*?)(?=\n      - name: |\Z)", text, re.S)
    if not match:
        raise AssertionError(f"missing workflow step {name}")
    return match.group(1)


def project_target_block(text, target):
    match = re.search(rf"(?m)^  {re.escape(target)}:\n(.*?)(?=^  [A-Za-z0-9_-]+:|\Z)", text, re.S)
    if not match:
        raise AssertionError(f"missing project target {target}")
    return match.group(1)


class TestFlightReleaseContractTests(unittest.TestCase):
    def setUp(self):
        self.workflow = TESTFLIGHT_WORKFLOW.read_text(encoding="utf-8")

    def test_secrets_support_issue_names_and_existing_aliases_without_silent_skip(self):
        self.assertIn("secrets.ASC_KEY_ID || secrets.APP_STORE_CONNECT_API_KEY_ID", self.workflow)
        self.assertIn("secrets.ASC_ISSUER_ID || secrets.APP_STORE_CONNECT_ISSUER_ID", self.workflow)
        self.assertIn("secrets.ASC_API_KEY_P8 || secrets.APP_STORE_CONNECT_API_KEY_BASE64", self.workflow)
        self.assertIn("APPLE_TEAM_ID: ${{ secrets.APPLE_TEAM_ID || '666HGMV2LU' }}", self.workflow)
        prepare = step_block(self.workflow, "Prepare TestFlight credentials and build number")
        for var in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_API_KEY_P8"):
            self.assertIn(f"check_secret {var} ", prepare)
        self.assertIn('if [ "$missing" = 1 ]; then', prepare)
        self.assertIn("exit 1", prepare)
        self.assertIn("openssl pkey", prepare)
        self.assertRegex(self.workflow, r"(?i)missing required app store connect secret")
        self.assertNotRegex(self.workflow, r"(?i)skip(ping)? (the )?(testflight )?upload")
        self.assertNotIn("configured=false", self.workflow)

    def test_prepare_exports_from_a_temp_copy_of_checked_in_export_options(self):
        prepare = step_block(self.workflow, "Prepare TestFlight credentials and build number")
        self.assertIn('cp App/ExportOptions-AppStore.plist "$EXPORT_OPTIONS"', prepare)
        self.assertIn('/usr/bin/plutil -replace teamID -string "$APPLE_TEAM_ID" "$EXPORT_OPTIONS"', prepare)
        self.assertIn('/usr/bin/plutil -replace destination -string "export" "$EXPORT_OPTIONS"', prepare)
        self.assertNotIn("plutil -replace destination -string \"export\" App/ExportOptions-AppStore.plist", self.workflow)

    def test_archives_ad_hoc_and_exports_with_asc_api_auth(self):
        platforms = {
            "Archive & upload tvOS build to TestFlight": ("MiraditaCloud", "generic/platform=tvOS"),
            "Archive & upload iOS build to TestFlight": ("MiraditaMobile", "generic/platform=iOS"),
            "Archive & upload macOS build to TestFlight": ("MiraditaMac", "generic/platform=macOS"),
        }
        for step, (scheme, destination) in platforms.items():
            with self.subTest(platform=step):
                block = step_block(self.workflow, step)
                self.assertIn("-scheme " + scheme, block)
                self.assertIn("-configuration CloudRelease", block)
                self.assertIn("-destination '" + destination + "'", block)
                archive, export = block.split("xcodebuild -exportArchive", 1)
                # A development certificate per fresh runner exhausts the account's limit.
                self.assertNotIn("-allowProvisioningUpdates", archive)
                self.assertNotIn("-authenticationKey", archive)
                self.assertIn("CODE_SIGNING_ALLOWED=NO", archive)
                # The export takes the entitlements from the ad hoc signature.
                self.assertRegex(archive, r'tools/archive-signing\.sh sign [^\n]+\\\n +App/\w+\.entitlements ')
                self.assertLess(export.index('tools/archive-signing.sh verify "$ARTIFACT"'), export.index("--upload-app"))
                self.assertIn('DEVELOPMENT_TEAM="$APPLE_TEAM_ID"', archive)
                self.assertIn(f'PRODUCT_BUNDLE_IDENTIFIER="{TESTFLIGHT_BUNDLE_ID}"', archive)
                self.assertIn('CURRENT_PROJECT_VERSION="$BUILD_NUMBER"', archive)
                self.assertIn('-exportOptionsPlist "$EXPORT_OPTIONS_PLIST"', export)
                self.assertIn("-allowProvisioningUpdates", export)
                self.assertIn('-authenticationKeyPath "$ASC_KEY_PATH"', export)
                self.assertIn('-authenticationKeyID "$ASC_KEY_ID"', export)
                self.assertIn('-authenticationKeyIssuerID "$ASC_ISSUER_ID"', export)
                self.assertIn('--apiKey "$ASC_KEY_ID"', block)
                self.assertIn('--apiIssuer "$ASC_ISSUER_ID"', block)

    def test_preserves_version_tag_check_xcode_27_guard_and_export_compliance_checks(self):
        self.assertIn("runs-on: xcode-27", self.workflow)
        self.assertIn("name: Require a version tag", self.workflow)
        self.assertIn("^refs/tags/v[0-9]+\\.[0-9]+\\.[0-9]+$", self.workflow)
        self.assertIn("/Applications/Xcode*.app", self.workflow)
        self.assertIn('S_MIN" -ge 2', self.workflow)
        for plist in ("App/Info.plist", "App/MiraditaMobile-Info.plist", "App/MiraditaMac-Info.plist"):
            self.assertIn(f"python3 tools/check-export-compliance.py {plist}", self.workflow)
        self.assertIn("python3 tools/check-export-compliance.py --self-test", self.workflow)
        self.assertIn("SCORE=$((S_MAJ * 10000 + S_MIN * 100 + X_MIN))", self.workflow)

    def test_export_options_and_export_compliance_plists_are_store_ready(self):
        with EXPORT_OPTIONS.open("rb") as handle:
            options = plistlib.load(handle)
        self.assertEqual(options["destination"], "upload")
        self.assertEqual(options["method"], "app-store-connect")
        self.assertEqual(options["signingStyle"], "automatic")
        self.assertEqual(options["teamID"], TEAM_ID)
        self.assertIs(options["manageAppVersionAndBuildNumber"], False)
        self.assertIs(options["generateAppStoreInformation"], False)
        self.assertIs(options["stripSwiftSymbols"], True)
        self.assertIs(options["uploadSymbols"], True)
        for relative in (
            "App/Info.plist",
            "App/MiraditaMobile-Info.plist",
            "App/MiraditaMac-Info.plist",
        ):
            with (ROOT / relative).open("rb") as handle:
                info = plistlib.load(handle)
            self.assertIs(info["ITSAppUsesNonExemptEncryption"], False, relative)

    def test_project_and_xcodeproj_keep_engineering_ids_and_supply_production_cloud_signing(self):
        yml = PROJECT_YML.read_text(encoding="utf-8")
        self.assertRegex(yml, rf"DEVELOPMENT_TEAM:\s*['\"]?{TEAM_ID}['\"]?")
        self.assertIn("CODE_SIGN_STYLE: Automatic", yml)
        self.assertNotIn("CODE_SIGNING_ALLOWED: NO", yml)
        self.assertNotIn('CODE_SIGN_IDENTITY: "iPhone Developer"', yml)
        self.assertNotIn('CODE_SIGN_IDENTITY: "Apple Distribution"', yml)

        for target in ("Miradita", "MiraditaMobile", "MiraditaMac"):
            block = project_target_block(yml, target)
            self.assertGreaterEqual(block.count(f"PRODUCT_BUNDLE_IDENTIFIER: {TESTFLIGHT_BUNDLE_ID}"), 2, target)
            self.assertIn("CloudDebug:", block, target)
            self.assertIn("CloudRelease:", block, target)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: local.miradita.BeszelMobile", project_target_block(yml, "MiraditaMobile"))
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: local.miradita.BeszelMac", project_target_block(yml, "MiraditaMac"))

        for scheme in ("MiraditaCloud", "MiraditaMobile", "MiraditaMac"):
            scheme_file = ROOT / "Miradita.xcodeproj/xcshareddata/xcschemes" / f"{scheme}.xcscheme"
            xml = scheme_file.read_text(encoding="utf-8")
            archive = re.search(r"<ArchiveAction\s+buildConfiguration\s*=\s*\"([^\"]+)\"", xml)
            self.assertIsNotNone(archive, scheme)
            self.assertEqual(archive.group(1), "CloudRelease", scheme)

        pbxproj = PBXPROJ.read_text(encoding="utf-8")
        self.assertNotIn("CODE_SIGNING_ALLOWED = NO;", pbxproj)
        self.assertNotIn('CODE_SIGN_IDENTITY = "iPhone Developer";', pbxproj)
        self.assertNotIn('CODE_SIGN_IDENTITY = "Apple Distribution";', pbxproj)
        self.assertGreaterEqual(pbxproj.count(f"DEVELOPMENT_TEAM = {TEAM_ID};"), 4)
        self.assertGreaterEqual(pbxproj.count("CODE_SIGN_STYLE = Automatic;"), 4)
        self.assertGreaterEqual(pbxproj.count(f"PRODUCT_BUNDLE_IDENTIFIER = {TESTFLIGHT_BUNDLE_ID};"), 6)
        self.assertGreaterEqual(pbxproj.count("PRODUCT_BUNDLE_IDENTIFIER = local.miradita.BeszelMobile;"), 2)
        self.assertGreaterEqual(pbxproj.count("PRODUCT_BUNDLE_IDENTIFIER = local.miradita.BeszelMac;"), 2)


if __name__ == "__main__":
    unittest.main()
