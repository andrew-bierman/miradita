# Xcode Cloud for tvOS

`MiraditaCloud` is the shared scheme for the first native cloud build and test lane. The sanitized release repository is private on GitHub; Cloud access must be limited to that repository. Existing GitHub checks continue to cover the Swift packages, Worker contracts and runtime, and unsigned Release compilation.

## Source configuration

- [Project definition](../../project.yml): `CloudDebug` and `CloudRelease` use the production `com.biermancollective.miradita.app` identifier for the tvOS, iOS and macOS apps with team `666HGMV2LU` and automatic signing. Ordinary Debug/Release configurations retain the engineering identifiers; local and CI simulator builds pass `CODE_SIGNING_ALLOWED=NO` explicitly. The TestFlight workflow builds unsigned archives and signs them ad hoc with their entitlements (`tools/archive-signing.sh`), so a fresh runner creates no development certificate; the export then signs with App Store Connect's cloud-managed distribution certificate, using API credentials received at runtime.
- [Shared scheme](../../Miradita.xcodeproj/xcshareddata/xcschemes/MiraditaCloud.xcscheme): testing uses `CloudDebug`; its archive configuration is `CloudRelease` for product discovery. That scheme setting does not enable a workflow Archive action.
- [Test plan](../../UITests/MiraditaCloud.xctestplan): selects only `ViewModeUITests/testContentOnlyViewSettingsAndDone()`, with English/U.S. locale and `SOURCE_FIELDS_DISPOSABLE_SIMULATOR=1` in the test environment.

The ordinary `Miradita` scheme and Debug/Release configurations retain the [engineering bundle identity](product-identity.md). No private URL, credentials, profile or signing key belongs in source control; the distribution team identifier is shared through `project.yml` and `App/ExportOptions-AppStore.plist`.

The focused test imports synthetic data on a disposable DEBUG simulator and checks View, Edit, Settings, demo details and return navigation. It needs no loopback server or live provider. Do not select the whole UI target: other cases have separate live, device or fixture prerequisites. A skipped selected test is a failed acceptance gate.

## First workflow

After the reviewed source revision is pushed:

1. Open the release repository's Xcode project and select `MiraditaCloud`. Use Reports → Cloud → Get Started.
2. Select the tvOS product with the production identifier above, under the confirmed publisher and existing Miradita App Store Connect record. Do not create another app record.
3. Connect only the Miradita repository through the supported source-provider flow. Stop if an agreement, additional credentials, broader repository access or paid upgrade is required.
4. Configure a manual workflow with **Build and Test** actions on one supported tvOS simulator. Pin the available released Xcode/macOS versions and record the chosen simulator runtime. The test action must use `MiraditaCloud` and its focused test plan.
5. Remove suggested Archive actions, automatic branch/PR triggers and distribution postactions. Verify the saved workflow before starting one manual run against the intended source revision.
6. Verify that Build succeeds and the selected test executes once with zero failures and zero skips. Retain failures and their source revision; a queued, skipped or failed run is not a working pipeline.

Use the included compute allowance. This initial lane adds no signing assets and does not deliver a build to TestFlight or submit it for review. Distribution signing and archive workflows require their own verified settings within the existing approved asset limits.

## Evidence and artifacts

The source preparation at [`cf40ea8`](https://github.com/andrew-bierman/miradita/commit/cf40ea87ab34c4cf8880fbd99ee0d434f1ca2e53) passed the focused local tvOS 26.5 simulator test: **1 passed, 0 failed, 0 skipped**, with a 102.573-second test duration. Its test-plan environment supplied the simulator opt-in without a command-line override. Original configuration objects, source membership and five shared schemes were preserved; effective Debug/Release settings also matched for the installed tvOS, iOS, macOS and watchOS destinations. VisionOS preservation was checked structurally because its destination was unavailable.

This is local simulator evidence. Service activation and actual Cloud run status are recorded in the [release acceptance ledger](https://github.com/andrew-bierman/miradita/issues/19#issuecomment-6234348531); committed configuration alone does not establish either.

For each Cloud run, retain the source SHA, workflow settings, selected toolchain/runtime, action statuses, test counts, result links and downloaded artifacts. Apple retains build information and artifacts for [30 days](https://developer.apple.com/documentation/xcode/configuring-your-first-xcode-cloud-workflow). Store downloaded evidence on the external SSD; omit private account values from public reports.

Cloud simulator results do not establish physical The Chamber acceptance, live provider parity, a distribution-signed archive or IPA, Validate App, TestFlight processing or App Review acceptance. The local production archive remains a separate recovery lane: reuse the existing Active **Miradita tvOS Development** profile rather than recreating it.
