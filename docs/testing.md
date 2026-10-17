# Testing and evidence

## Verification status

**The exported engineering baseline `b73e023` passed [hosted run 39047436552](https://github.com/andrew-bierman/miradita/actions/runs/39047436552).** It executed 476 XCTest cases: 473 passed, three expected skips and zero failures, plus seven formatter passes. The required production Swift-to-local-Worker HTTP test passed exactly once in 2.108 seconds; Worker handler/bundle/runtime checks and unsigned tvOS Release compilation passed. The skips cover the unsigned Security round trip and opt-in live Homepage/external Kitchen Sink checks; they do not establish acceptance of those paths.

Production-only coverage at that baseline: DashboardCore 5,918/6,139 lines (96.4001%) and 3,514/3,888 regions (90.3807%); MetricFormatting 43/44 lines (97.7273%) and 22/23 regions (95.6522%). These package figures exclude SwiftUI App views. The branch denominator is zero, so no branch percentage is claimed. See the [release register](release/release-readiness.md#verification-register) for exact evidence and historical intervals. Later documentation commits have their own PR checks; this baseline is not a claim about every future head.

Earlier development verification covered three affected native journeys on a signed disposable tvOS simulator: card add/edit/duplicate/removal with draft Cancel/Done and relaunch; the twelve-card healthy gallery across six populated families, a separately labeled unsupported fallback, details and five typed field forms; and nested fields/sections/title with source reimport and relaunch. Settled captures confirm separated field-form headings, readable title/section forms and the preserved native section title after reimport. These tests use Debug with Release capabilities and forced light/dark rendering. They are not a normal Release build or physical TV acceptance. Other native checks retain their own revision-specific receipts rather than forming a single final-build full-suite result.

That historical three-case native interval covered **5,066/10,815 App lines (46.8423%)**. Its embedded target covered 8,267/16,897 lines separately. These are interval-specific measurements, not merged across result bundles or with package coverage. Structural import fixtures without timestamps are not healthy telemetry evidence.

| Gate | Status |
|---|---|
| Common U4/U5 customization journeys and bounded settled rendered review | **Passed in synthetic development verification** |
| Live provider fidelity and enabled accessibility acceptance | **Open; scoped functional/rendered passes do not establish these** |
| Exported package, HTTP, Worker and unsigned Release compile checks | **Passed at `b73e023` in the linked hosted run** |
| Normal Release unsigned archive packaging | **Passed from exact `b73e023` source; not distributable or store validated** |
| Normal Release physical live and full Demo journeys | **Passed on the updated installed app; exact scopes are in the register** |
| Physical 15-minute soak and disposable layout copy | **Passed on the earlier binary with automatic screen saver/sleep disabled** |
| Default-idle behavior, genuine OS wake/network recovery, resource leaks and spoken VoiceOver | **Unqualified** |
| Real Homepage settings/layout/provider fidelity and independent live Homepage-Beszel route | **Open** |
| Ordinary-internet reviewer sandbox | **Not provisioned or accepted** |
| Distribution identity/signing/export and TestFlight | **Pending; unsigned packaging does not establish upload readiness** |

The release register binds each physical or simulator result to its own revision and configuration. The updated physical live flow and full Demo passed separately from the clean account-free normal Release simulator route; the earlier soak/copy results are not new-archive acceptance.

## Reproducible checks

From the repository root on a suitable macOS/Xcode toolchain:

```sh
swift test --enable-code-coverage --scratch-path .build/package-tests --cache-path .build/package-cache
xcodebuild -project BeszelTV.xcodeproj -scheme BeszelTV -configuration Release -sdk appletvsimulator -destination 'generic/platform=tvOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Use this checkout's reviewed `tools/build.py` locally where its external-storage policy applies, with fresh explicit SSD log/scratch/cache/result paths. Respect mounted-drive and free-space checks. Hosted CI uses portable commands rather than a developer-volume requirement. Unsigned compilation does not establish signed Keychain/session/UI acceptance.

The [Worker fixture](../services/miradita-worker/README.md) supplies handler tests, dry-run bundle, actual loopback workerd smoke and an opt-in production Swift HTTP test. Set `MIRADITA_LOCAL_WORKER_TEST=1` only for that synthetic fixture. Require `OperationalSourceAuthorizationIntegrationTests.testRealWorkerProtectedImportRecoveryAndIndependentDirectBeszel` to execute and pass; its presence or a skip is not success. Keep private/live opt-ins disabled. The configured CI executes the package once with coverage and requires that named result to pass; adoption and results are verified at the linked baseline.

## Native testing

Use disposable simulator data and a correctly signed native test build. Report exact Debug/Release configuration and selected capability policy; Release defaults in Debug do not make it a normal Release binary. `DashboardCustomizationUITests` exercises card/section/title/field forms and draft/persistence boundaries. `SourceFieldsUITests` and `DashboardOwnershipUITests` require their disposable loopback fixture. `SourceAuthorizationUITests` requires explicit synthetic-only opt-in. Injected synthetic text may appear in XCTest activities; never substitute a real password.

One owner coordinates simulator/device work. Verify real remote focus and selection, nested Back/Cancel, confirmation outcomes, disappearance/return of values, target-layout isolation, unchanged source settings, source-generation reimport and saved identities after relaunch. Test the empty/unsupported/missing/auth/stale/last-good states and recovery. Screenshots need settled rendered inspection; AX audits alone do not establish enabled VoiceOver, Reduce Motion or human-held remote usability.

## Distribution boundary

TestFlight is first; App Store preparation proceeds in parallel. Normal Release unsigned packaging is verified; production identity, authorized distribution signing/export, App Store Connect app record, permissions and agreements remain unverified. Connected reviewer access and final contact/privacy/support facts form separate release lanes. No upload or submission is claimed. Follow the [release register](release/release-readiness.md) before distribution changes. Future iCloud synchronization has no approved design and is separate from this launch scope.

Keep credentials/private endpoints out of logs, screenshots and exported evidence. Report package, synthetic HTTP/workerd, signed native simulator and physical results separately. The [release register](release/release-readiness.md) records the verified export SHA, CI URL and scoped native/physical results; final signed distribution-build acceptance remains open. The [acceptance ledger](https://github.com/andrew-bierman/miradita/issues/19) remains authoritative for open work, including future iCloud work and full live provider fidelity.
