# Miradita tvOS release checklist

## December 15 engineering verification

The Mini ran Xcode 26.5 on `38fb5db42d9ac89c541af8d3eb9cf1aeb2bbb394`. The unsigned tvOS Release simulator build passed and the built Info.plist contained Boolean false for `ITSAppUsesNonExemptEncryption`. The package rerun with the refresh regression at `1b0e0f8` passed 475 XCTest cases with three skips and seven Swift Testing cases. The required production-client HTTP case passed once. All 11 Worker tests and the local runtime smoke passed.

Compared with signed source `7386924`, 13 paths changed under App, Sources, the Xcode project and project.yml, including dashboard rendering, refresh and three plists. Keep build 1 evidence separate. Before selecting a successor, obtain independent review and green current checks, confirm actual encryption usage with the Apple operator and inspect the signed archive. No new archive or upload was made.

## Candidate and release notes

The recorded distribution build is **Miradita tvOS 1.0.0 (1)** from native source `7386924ac7f481c17d41894b3ec93107641ac3a6`. PR #23 merged at `e8330ad67eaf16ed92d4df8d85e59b60c01c08e3` (base `4cd12e5c7e38153b246b1e334ae07df36176a373`, head `b3ba0239ab96951446d03fe1383d532be07a2f50`). That base already included the Mac and tvOS compliance changes from #26 and #25. Andrew owns candidate selection and any replacement of an existing submission. [PR #23](https://github.com/andrew-bierman/miradita/pull/23) · [Apple checkpoint](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531)

Build 1 brings native Apple TV dashboards with a clean View, Edit and Settings flows, configurable cards and layouts, Beszel history, Homepage source setup and import, and an offline demo. Signed simulator receipts cover offline demo, Beszel and Homepage setup, authorization, persistence and Forget. Live provider parity, physical TestFlight installation, broad hardware acceptance and release authorization remain open. Other Apple platforms and additional providers are outside this tvOS release. [Scope and acceptance ledger](https://github.com/andrew-bierman/miradita/issues/19)

Use #13 to track packaging and access and #19 to record the selected revision, gate results and evidence. The latest Apple account receipt in #19 was updated 2026-10-18 at 07:22 UTC. It records both External Beta App Review and App Store review as **Waiting for Review**, with manual App Store release selected. Check the current state before restarting either process. [Packaging and access](https://github.com/andrew-bierman/miradita/issues/13) · [Submission receipt](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531)

## Operator checklist

| Gate and owner | Prerequisite, action and expected result | Observed status and receipt |
| --- | --- | --- |
| Swift package contracts · native integrator | On the selected SHA, run its macOS package step and verify its named required tests. For build 1, record the run URL, source SHA and exactly one pass for `OperationalSourceAuthorizationIntegrationTests.testRealWorkerProtectedImportRecoveryAndIndependentDirectBeszel`, with zero skips or failures for that test. | **Passed** for `7386924` on 2026-10-17 at 23:30 UTC, including the required Swift HTTP integration. No native result was recorded for the 2026-12-07 PR #23 head `a6c9ddb`. [Build 1 CI](https://github.com/andrew-bierman/miradita/actions/runs/39079092282) |
| Unsigned tvOS Release · native integrator | On the same SHA, run its Release simulator build with signing disabled. Record the compilation result independently. | **Passed** for `7386924` in the same run. No native result was recorded for the 2026-12-07 PR #23 head `a6c9ddb`. [Unsigned build receipt](https://github.com/andrew-bierman/miradita/actions/runs/39079092282/job/117532203746) |
| Xcode Cloud smoke · Apple operator | In Xcode Cloud, check the saved **Miradita tvOS Smoke** workflow and the existing build first. Verify the `MiraditaCloud` scheme uses `UITests/MiraditaCloud.xctestplan` for build 1. Confirm the equivalent plan for any selected successor before manually starting its branch on the configured Apple TV 4K simulator on tvOS 26.5. Record SHA, workflow build, test plan, Build and Test outcomes. | **Passed** for `7386924`, Xcode Cloud build 1 on 2026-10-18 around 00:12 UTC. Unsigned Build and the selected synthetic test passed with one test and zero skips. [Build](https://github.com/andrew-bierman/miradita/runs/117539744134) · [Test](https://github.com/andrew-bierman/miradita/runs/117540424495) · [Apple manual-start instructions](https://developer.apple.com/documentation/xcode/configuring-start-conditions) |
| Physical acceptance · Mac mini / Apple TV operator | Coordinate exclusive device use and confirm the selected signed build and install channel. Complete [roadmap blocker 3](ROADMAP.md#launch-blockers-in-order) before recording a pass. Record the device and OS, detail and Back navigation results, and whether each source was live or synthetic. Preserve personal and engineering app state. | **Not run** on the internal TestFlight build as of the latest ledger receipt. The earlier engineering Release and the signed simulator results have their own revisions. [Physical history](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6227944465) · [Build 1 receipt](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531) |
| Signed archive, upload and compliance · Andrew or authorized Apple operator | In App Store Connect, check build 1 processing, expiry and compliance before any upload. If Andrew selects a successor, verify the production app record, normal `Miradita` tvOS Release scheme, chosen version and next unique build number. Archive with existing approved signing assets. In Xcode Organizer validate, upload once and confirm processing and export compliance. Record the source SHA, archive identity, version/build and Apple outcome. | **Passed** for the signed `7386924` archive and its upload. The October receipt records completed processing and resolved compliance. **Not run** for a successor. [Packaging receipt](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531) · [Apple upload guide](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds) · [Apple compliance guide](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-export-compliance-information-for-beta-builds) |
| Internal TestFlight install · Andrew and device operator | In TestFlight, check the existing internal group, invitation, candidate association and expiry. Andrew accepts the existing invitation and installs the selected build on Apple TV using the authorized TestFlight route. Record invitation acceptance, install channel, version/build, device and test result. | **Passed** for build assignment and invitation in the October receipt. **Not run** for accepted invitation and physical installation in the available evidence. [Ledger](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531) · [Apple internal testing guide](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers) |
| Reviewer access over ordinary internet · service operator and Andrew | From outside the private network, use the approved HTTPS sandbox and reviewer instructions for the selected build. Exercise the account-free demo and the authorized reviewer setup and sign-in flow. Confirm privacy/support and review contact metadata. Record timestamp, app build, sanitized outcomes and owner authorization in #19. Keep reviewer secrets in App Store Connect or the approved handoff channel. | **Passed** for 22 HTTPS checks and the separate signed simulator journeys in the October receipt. **Not run** for a fresh ordinary-internet reviewer walkthrough on the selected installed build during this delivery. [Reviewer receipt](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531) · [Apple beta review information](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-test-information) |
| External beta · Andrew or authorized Apple operator | Check the existing external group, build assignment, beta review status and tester availability. If a new submission is required, select the approved processed build, verify beta details and working reviewer access, submit for Beta App Review and verify availability after approval. Record the submission status, reviewer response and tester availability. | **Blocked** pending current Apple readback. The October receipt records Waiting for Review and no available build for the external tester. [Beta receipt](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531) · [Apple external testing guide](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers) |
| App Store review and release · Andrew | In App Store Connect, open the existing tvOS version and verify its review status, submitted build, listing, privacy and support information, tvOS screenshots, reviewer access and Manual Release setting. Leave the existing submission in review until Andrew authorizes a successor and confirms the physical and release gates. For an authorized replacement in a removable review state, choose **Remove this version from review**, confirm **Remove**, and record the resulting status (**Developer Rejected**). Once the version is editable, remove the prior build selection in **Build** if it is still present and save that change. Use **Add Build** to select the processed successor, save, confirm Manual Release, and resubmit. If Apple approves, recheck readiness and release only on Andrew's decision. Record these checks, status, version/build, approval time and storefront availability once observed. | **Blocked** pending current Apple readback and owner authorization. The October receipt records Waiting for Review with manual release selected. [Submission receipt](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531) · [Apple removal guide](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/remove-a-submission-from-review/) · [Apple build selection](https://developer.apple.com/help/app-store-connect/manage-builds/choose-a-build-to-submit/) · [Apple submission guide](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/) · [Apple release options](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option) |

## macOS verification commands

Check `.github/workflows/ci.yml` at the tested revision for required environment, toolchain and companion steps. For the integrated project or build 1 source `7386924`, use Node 24 to bundle the Worker into `.out/worker.js` and opt in to the synthetic Swift HTTP integration. Confirm the named test result in the package output as specified above. Build 1 uses `Miradita.xcodeproj` and `Miradita`.

```sh
(cd services/miradita-worker && npm ci && npm run check)
MIRADITA_LOCAL_WORKER_TEST=1 swift test --enable-code-coverage --scratch-path .build/package-tests --cache-path .build/package-cache
xcodebuild -project Miradita.xcodeproj -scheme Miradita -configuration Release -sdk appletvsimulator -destination 'generic/platform=tvOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Only the historical pre-integration baseline `8b590244` uses the following BeszelTV commands. Both hosted steps passed on 2026-12-05 at 18:32 UTC. [Main CI](https://github.com/andrew-bierman/miradita/actions/runs/47554003547)

```sh
swift test --scratch-path .build/package-tests --cache-path .build/package-cache
xcodebuild -project BeszelTV.xcodeproj -scheme BeszelTV -configuration Release -sdk appletvsimulator -destination 'generic/platform=tvOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Use [testing and evidence](testing.md) for record format and the [roadmap](ROADMAP.md#launch-blockers-in-order) for current engineering dependencies.

## Check the selected tvOS archive locally

Andrew selects the archive and confirms the expected non-exempt encryption declaration.
Set the inputs independently from the approved release record. Use lowercase
`true` or `false` for the declaration. Run from the repo root with Python 3.10+.

```sh
python3 tools/verify_tvos_archive.py "$ARCHIVE" --bundle "$BUNDLE_ID" \
  --version "$VERSION" --build "$BUILD_NUMBER" --encryption "$NON_EXEMPT"
```

Stop on missing values, a simulator build or any mismatch. Record the candidate SHA,
version, build and pass or fail privately. The check reads archive and application
metadata only. Verify signing and provisioning separately before an authorized upload.

## Reviewer source rehearsal

Run `node --test --test-concurrency=2 test/*.test.mjs` in `services/miradita-worker`.
Prepare the Worker bundle there with `npm ci && npm run check`. On a Mac, run
`MIRADITA_LOCAL_WORKER_TEST=1 swift test -j 3 --filter OperationalSourceAuthorizationIntegrationTests`
at the repository root. Confirm the named test ran with zero skips. The fixture
under `test/reviewer` uses a reserved origin and must stay out of submissions.

On an ordinary internet connection with VPN disabled, the authorized reviewer
should extract only README.txt and reviewer-source.json from the approved ZIP.
Inspect the single-line JSON for the expected public HTTPS origin on the board
and all three sources. Stop on credentials, unexpected hosts or redirects.
Paste into Settings → Homepage sources → Advanced source JSON and save. Confirm
anonymous preview requires authorization. Supply the separate private Basic
credentials for that origin, preview and import the overview, server and queue.
Forget the connection, relaunch and confirm authorization is required again.
On failure check reachability, origin and account separately before retrying.
Record only the build, date, network type and outcome. See the [reviewer guide](release/reviewer-guide.md).

## Record the Apple operator’s readback

Copy [the JSON template](release/tvos-receipt.json) outside the checkout. Replace
the placeholder version, invalid build 0 and date with the selected version,
positive build number and observation date (YYYY-MM-DD). Use a separate snapshot
per build and date. Omit names, device IDs, account identifiers and free text.

| Field | Allowed values | Source |
| --- | --- | --- |
| internalInstall | pending, passed, failed | Confirm the selected TestFlight build installed on the agreed Apple TV. |
| internalLaunch | pending, passed, failed | Launch that installed build and verify the dashboard. Leave pending until installed. |
| betaReview | pending, in-review, approved, rejected, not-required | Check TestFlight separately for the chosen audience. |
| appReview | pending, in-review, approved, rejected | Check the submitted tvOS version and build in App Store Connect. |
| manualRelease | pending, held, released | Confirm manual release selection and record publication only after authorization and storefront verification. |

Run `python3 tools/verify_tvos_receipt.py "$RECEIPT"`. A valid snapshot can
describe a blocked build. Stop on failed installation or launch, unresolved
required review, a build mismatch or missing authorization. Andrew owns each
distribution decision. Keep the receipt private and retain the previous snapshot.
