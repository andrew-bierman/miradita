# Testing and evidence

## Verification status

**The exported engineering baseline `b73e023` passed [hosted run 39047436552](https://github.com/andrew-bierman/miradita/actions/runs/39047436552).** It executed 476 XCTest cases: 473 passed, three expected skips and zero failures, plus seven formatter passes. The required production Swift-to-local-Worker HTTP test passed exactly once in 2.108 seconds; Worker handler/bundle/runtime checks and unsigned tvOS Release compilation passed. The skips cover the unsigned Security round trip and opt-in live Homepage/external Kitchen Sink checks; they do not establish acceptance of those paths.

The later documentation-only head `388bac9` passed [run 39049929388](https://github.com/andrew-bierman/miradita/actions/runs/39049929388) with the same counts and coverage, Worker checks and unsigned Release build; its required HTTP test passed once in 2.023s. This is the latest accepted prior CI interval and excludes the subsequent top-padding correction.

Production-only coverage at that baseline: DashboardCore 5,918/6,139 lines (96.4001%) and 3,514/3,888 regions (90.3807%); MetricFormatting 43/44 lines (97.7273%) and 22/23 regions (95.6522%). These package figures exclude SwiftUI App views. The branch denominator is zero, so no branch percentage is claimed. See the [release register](release/release-readiness.md#verification-register) for exact evidence and historical intervals. Later changes, including the top-padding correction below, require their own exported-head checks; this baseline does not qualify them.

The top-padding correction at private source `bf9925d` removes the extra 64-point tvOS top inset while retaining native top anchoring and horizontal/bottom clearance. Four simulator cases passed with no failures or skips. The normal Release physical restored-session/remote flow passed in 131.554s, and a separate 4.032s capture confirmed the top inset changed from 124 to 60 points. The real board overflows and scrolls; no whole-board vertical centering is claimed. Full Demo, the earlier soak and unsigned archive were not rerun on this binary.

Earlier development verification covered three affected native journeys on a signed disposable tvOS simulator: card add/edit/duplicate/removal with draft Cancel/Done and relaunch; the twelve-card healthy gallery across six populated families, a separately labeled unsupported fallback, details and five typed field forms; and nested fields/sections/title with source reimport and relaunch. Settled captures confirm separated field-form headings, readable title/section forms and the preserved native section title after reimport. These tests use Debug with Release capabilities and forced light/dark rendering. They are not a normal Release build or physical TV acceptance. Other native checks retain their own revision-specific receipts rather than forming a single final-build full-suite result.

That historical three-case native interval covered **5,066/10,815 App lines (46.8423%)**. Its embedded target covered 8,267/16,897 lines separately. These are interval-specific measurements, not merged across result bundles or with package coverage. Structural import fixtures without timestamps are not healthy telemetry evidence.

| Gate | Status |
|---|---|
| Common U4/U5 customization journeys and bounded settled rendered review | **Passed in synthetic development verification** |
| Live provider fidelity and enabled accessibility acceptance | **Open; scoped functional/rendered passes do not establish these** |
| Exported package, HTTP, Worker and unsigned Release compile checks | **Passed through prior documentation head `388bac9`; later top-padding candidate needs its own checks** |
| Earlier normal Release unsigned archive packaging | **Passed from exact `b73e023` source; excludes the later top-padding change and is not distributable or store validated** |
| Top-padding correction: simulator and normal Release physical live flow | **Passed at `bf9925d`; exact cases, binary and capture boundaries are in the register** |
| Earlier normal Release full Demo and account-free simulator journeys | **Passed before the top-padding correction; not rerun on its binary** |
| Physical 15-minute soak and disposable layout copy | **Passed on the earlier binary with automatic screen saver/sleep disabled** |
| Default-idle behavior, genuine OS wake/network recovery, resource leaks and spoken VoiceOver | **Unqualified** |
| Real Homepage settings/layout/provider fidelity and independent live Homepage-Beszel route | **Open** |
| Ordinary-internet reviewer sandbox | **Not provisioned or accepted** |
| Distribution identity/signing/export and TestFlight | **Pending; unsigned packaging does not establish upload readiness** |

The release register binds each physical or simulator result to its own revision and configuration. The latest physical live flow does not renew the earlier full Demo, clean account-free simulator, soak or copy results. View was captured inside XCTest; a later successful activation request is not an independently observed post-activation screen.

## Reproducible checks

From the repository root on a suitable macOS/Xcode toolchain:

```sh
swift test --enable-code-coverage --scratch-path .build/package-tests --cache-path .build/package-cache
xcodebuild -project Miradita.xcodeproj -scheme Miradita -configuration Release -sdk appletvsimulator -destination 'generic/platform=tvOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Use this checkout's reviewed `tools/build.py` locally where its external-storage policy applies, with fresh explicit SSD log/scratch/cache/result paths. Respect mounted-drive and free-space checks. Hosted CI uses portable commands rather than a developer-volume requirement. Unsigned compilation does not establish signed Keychain/session/UI acceptance.

The [Worker fixture](../services/miradita-worker/README.md) supplies handler tests, dry-run bundle, actual loopback workerd smoke and an opt-in production Swift HTTP test. Set `MIRADITA_LOCAL_WORKER_TEST=1` only for that synthetic fixture. Require `OperationalSourceAuthorizationIntegrationTests.testRealWorkerProtectedImportRecoveryAndIndependentDirectBeszel` to execute and pass; its presence or a skip is not success. Keep private/live opt-ins disabled. The configured CI executes the package once with coverage and requires that named result to pass; adoption and results are verified at the linked baseline.

Run `python3 -m unittest discover -s tools/tests -p test_native_swiftui.py` on any host with Python 3.10+ to check the `App`, `VisionApp` and `WatchApp` sources for hidden navigation bars, top safe-area insets, pinned views and `NavigationView`. It also fails when an app target would compile two files that declare the same top-level type, because Xcode builds the app sources and `Sources/DashboardCore` as one module while `swift test` builds them apart. The `portable` CI job runs it as its own step. It is a text check: it does not compile the app, and it does not detect a custom header stacked above a `ScrollView`, `List` or `Form`, which still needs review.

## Native testing

Use disposable simulator data and a correctly signed native test build. Report exact Debug/Release configuration and selected capability policy; Release defaults in Debug do not make it a normal Release binary. `DashboardCustomizationUITests` exercises card/section/title/field forms and draft/persistence boundaries. `SourceFieldsUITests` and `DashboardOwnershipUITests` require their disposable loopback fixture. `SourceAuthorizationUITests` requires explicit synthetic-only opt-in. Injected synthetic text may appear in XCTest activities; never substitute a real password.

One owner coordinates simulator/device work. Verify real remote focus and selection, nested Back/Cancel, confirmation outcomes, disappearance/return of values, target-layout isolation, unchanged source settings, source-generation reimport and saved identities after relaunch. Test the empty/unsupported/missing/auth/stale/last-good states and recovery. Screenshots need settled rendered inspection; AX audits alone do not establish enabled VoiceOver, Reduce Motion or human-held remote usability.

## Distribution boundary

TestFlight is first; App Store preparation proceeds in parallel. The publisher is confirmed, connected App Store Connect permissions were observed, and Free and Paid Apps Agreements were Active. Exact production identifier/app-record compatibility and relevant signing/profile metadata remain unchecked; permission labels do not establish usable signing or upload readiness. The earlier unsigned archive excludes the top-padding change. Connected reviewer access and final contact/privacy/support facts form separate release lanes. No upload or submission is claimed. Follow the [release setup checklist](release/release-readiness.md#release-setup) before distribution changes. Future iCloud synchronization has no approved design and is separate from this launch scope.

Keep credentials/private endpoints out of logs, screenshots and exported evidence. Report package, synthetic HTTP/workerd, signed native simulator and physical results separately. The [release register](release/release-readiness.md) records the verified export SHA, CI URL and scoped native/physical results; final signed distribution-build acceptance remains open. The [acceptance ledger](https://github.com/andrew-bierman/miradita/issues/19) remains authoritative for open work, including future iCloud work and full live provider fidelity.

## App Store screenshots

Run `bash scripts/app_store_screenshots.sh` on a Mac with Xcode 27, the iOS and tvOS simulator runtimes and uv. Pass target names (`iphone-6-9`, `ipad-13`, `apple-tv`, `macos`) to redo only some. It builds Debug with `--screenshot <scene>` data from `Sources/DashboardCore/ScreenshotMode.swift` (an invented homelab, compiled out of Release), creates and deletes its own simulators, and launches the Mac app hidden so it draws its window off every screen. Headlines, palette, sizes and scene order are in `scripts/screenshots.json`; framed PNGs land in `docs/app-store/screenshots`. Nothing is uploaded: App Store Connect changes only through the ASC submit workflow. Review every PNG before committing, and only show features the submitted build has.

## End-to-end tests

Run `scripts/e2e` on macOS with Python 3.10+, Xcode 26 or later, and the iOS, tvOS and watchOS runtimes for iPhone 16 Pro Max, Apple TV 4K and Apple Watch Series 10. Each simulator suite gets a new simulator; the Mac UI suite runs natively on the host with in-process fixture arguments and no saved user data. The command executes serially; the hosted `E2E` workflow runs one job per platform instead, and its `e2e` check passes only when every platform does. The runner rejects skipped or missing tests, and removes its simulators and build output. No live server or credentials are needed. `scripts/e2e --dry-run` prints the journeys and xcodebuild commands without creating simulators or running tests.

- `scripts/e2e --platform iOS` checks dashboard recovery, history, metrics, settings validation, customization and persistence. It also starts `scripts/fixtures/beszel_hub.py` on 127.0.0.1 and passes its origin as `TEST_RUNNER_MIRADITA_HUB_ORIGIN`. The signed-in journeys type a server, email and password into the real form and use real HTTP: three computers with live history, a rejected password, a remembered session across relaunch until it is forgotten, an outage with recovery, an expired session that keeps its last known computers and asks for sign-in again, an account with no computers that stays signed in, one failed history that keeps its old chart beside a new reading, a paused computer, the exact peak in a 24 hour chart, a range that fails and is retried, an alert that appears, opens its computer and moves to Recent, and an outage that is named and never reads "All clear". A missing origin fails these tests; it never skips them.
- `scripts/e2e --platform tvOS` runs the MiraditaCloud plan (14 `ViewModeUITests` covering the attention strip, native titles, View/Edit/Settings, draft cancel, widget sizing/reordering, relaunch persistence and light/dark accessibility audits). It then starts `tools/test-beszel-session-server.py` on 127.0.0.1 for `SessionPersistenceUITests` (self-hosted sign-in, Keychain restore after relaunch, and Forget using synthetic credentials) and `tools/test-flow-state-server.py` on 127.0.0.1 for `FlowStateUITests` (loading placeholders, offline last-good retention, and recovery). Last, it starts `tools/test-source-fields-server.py` for `DashboardCustomizationUITests` (cards, fields, sections and layout editing). Physical Apple TV acceptance remains a separate release gate.
- `scripts/e2e --platform macOS` runs the `MiraditaMac` scheme's `MiraditaMacUITests/DashboardMacUITests` on the `platform=macOS` destination, covering fixture history/details/back navigation, privacy/configuration navigation, and reaching the computer that needs attention with the keyboard.
- `scripts/e2e --platform watchOS` runs `DashboardWatchUITests` on a new Apple Watch simulator with sample data. The `native` CI job also builds the visionOS app, which has no UI suite.

The hub fixture follows PocketBase's rules: a list request with an expired token returns 200 with no items, `auth-refresh` returns 401, and filters on `system`, `type` and `created` apply. Its `/__fixture__/` routes switch scenarios and return request counts, and start or end an alert. Check it on any host with `python3 -m unittest discover -s scripts/fixtures -p 'test_*.py'`; the `portable` CI job runs the same command.

## Self-hosted HTTP and DNS verification

`ServerAddressTests`, `ClientTests` and `BeszelSessionTests` cover explicit HTTP/HTTPS DNS, IPv4 and IPv6 roots; trailing slash, whitespace, host case and default-port normalization; rejection of credentials, paths, queries and fragments; HTTP DNS/IP sign-in, host and history request mapping; normalized saved origins; legacy private-IPv4 compatibility without allowing forged DNS policy; and action-oriented DNS, connection, timeout, TLS and transport-security errors. Session tests also verify that HTTP roots restore without a launch argument, renewal/403/404/transport failures keep the saved credential, cancellation stays cancellation, and `auth-refresh` 401 expires the session.

Release transport declarations are intentionally split: `App/Info.plist` and the `Miradita` target in `project.yml` allow arbitrary loads for explicit self-hosted HTTP roots on tvOS, while `App/MiraditaMobile-Info.plist`, `App/MiraditaMac-Info.plist` and their `project.yml` targets allow local networking only. All three declare `NSLocalNetworkUsageDescription` for LAN/mDNS access. The tvOS loopback fixture in `scripts/e2e` exercises real HTTP sign-in, host/history fetch, Keychain restore after relaunch and Forget, but it uses `127.0.0.1` and is synthetic simulator evidence. Live verification on an Apple TV against real self-hosted HTTP endpoints using both a DNS name and an IP address, including local-network permission, login, host/history fetch, background/relaunch restore and Forget, remains required by issue #1; package tests and fixture suites do not replace it.
