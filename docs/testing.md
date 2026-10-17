# Testing and evidence

## Verification status

**Final sanitized-export verification is pending.** Development package verification executed **464 XCTest cases: 460 passed, four expected skips**, plus seven formatter tests. The skips cover unsigned Keychain integration and opt-in live, local Worker and external-configuration checks; a skip is not acceptance of those paths. Production-only coverage: DashboardCore 5,855/6,084 lines and 3,467/3,849 regions; MetricFormatting 43/44 lines and 22/23 regions. Combined: 5,898/6,128 lines (96.247%) and 3,489/3,872 regions (90.108%). SwiftUI presentation is excluded from that package denominator; branch coverage is not claimed.

The three affected native journeys passed on a signed disposable tvOS simulator: card add/edit/duplicate/removal with draft Cancel/Done and relaunch; the twelve-card healthy gallery across six populated families, a separately labeled unsupported fallback, details and five typed field forms; and nested fields/sections/title with source reimport and relaunch. Settled captures confirm separated field-form headings, readable title/section forms and the preserved native section title after reimport. These tests use Debug with Release capabilities and forced light/dark rendering. They are not a normal Release build or physical TV acceptance. Other native checks retain their own revision-specific receipts rather than forming a single final-build full-suite result.

The single three-case native interval covered **5,066/10,815 App lines (46.8423%)**. Its embedded target covered 8,267/16,897 lines separately. These are interval-specific measurements, not merged across result bundles or with package coverage. Structural import fixtures without timestamps are not healthy telemetry evidence.

| Gate | Status |
|---|---|
| Common U4/U5 customization journeys and bounded settled rendered review | **Passed in synthetic development verification** |
| Final combined integration/provider review and enabled accessibility acceptance | **Pending** |
| Sanitized export commit and its package/native compile checks | **Pending: no final exported receipt** |
| Hosted CI with named synthetic HTTP PASS and coverage artifact | **Pending: workflow adoption and actual results** |
| Latest physical TV acceptance, sustained 15-minute observation and genuine wake/network recovery | **Pending; earlier hardware results do not cover the final exported candidate** |
| Real Homepage settings/layout/provider fidelity and independent live Homepage-Beszel route | **Open** |
| Ordinary-internet reviewer sandbox | **Not provisioned or accepted** |
| Distribution signing/archive/export and TestFlight | **Pending; no upload** |

The final exported commit and actual CI link must accompany public verification results. Development receipts do not substitute for exact exported-code checks.

## Reproducible checks

From the repository root on a suitable macOS/Xcode toolchain:

```sh
swift test --enable-code-coverage --scratch-path .build/package-tests --cache-path .build/package-cache
xcodebuild -project BeszelTV.xcodeproj -scheme BeszelTV -configuration Release -sdk appletvsimulator -destination 'generic/platform=tvOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Use this checkout's reviewed `tools/build.py` locally where its external-storage policy applies, with fresh explicit SSD log/scratch/cache/result paths. Respect mounted-drive and free-space checks. Hosted CI uses portable commands rather than a developer-volume requirement. Unsigned compilation does not establish signed Keychain/session/UI acceptance.

The [Worker fixture](../services/miradita-worker/README.md) supplies handler tests, dry-run bundle, actual loopback workerd smoke and an opt-in production Swift HTTP test. Set `MIRADITA_LOCAL_WORKER_TEST=1` only for that synthetic fixture. Require `OperationalSourceAuthorizationIntegrationTests.testRealWorkerProtectedImportRecoveryAndIndependentDirectBeszel` to execute and pass; its presence or a skip is not success. Keep private/live opt-ins disabled. The proposed CI executes the package once with coverage and checks that named result; final adoption/results remain pending.

## Native testing

Use disposable simulator data and a correctly signed native test build. Report exact Debug/Release configuration and selected capability policy; Release defaults in Debug do not make it a normal Release binary. `DashboardCustomizationUITests` exercises card/section/title/field forms and draft/persistence boundaries. `SourceFieldsUITests` and `DashboardOwnershipUITests` require their disposable loopback fixture. `SourceAuthorizationUITests` requires explicit synthetic-only opt-in. Injected synthetic text may appear in XCTest activities; never substitute a real password.

One owner coordinates simulator/device work. Verify real remote focus and selection, nested Back/Cancel, confirmation outcomes, disappearance/return of values, target-layout isolation, unchanged source settings, source-generation reimport and saved identities after relaunch. Test the empty/unsupported/missing/auth/stale/last-good states and recovery. Screenshots need settled rendered inspection; AX audits alone do not establish enabled VoiceOver, Reduce Motion or human-held remote usability.

## Distribution boundary

TestFlight is first; App Store preparation proceeds in parallel. Authorized distribution signing/export, App Store Connect app record and permissions, agreements, review contacts/privacy/support facts and ordinary-internet review access remain unverified or pending. No upload or submission is claimed. Future iCloud synchronization has no approved design and is separate from this launch scope.

Keep credentials/private endpoints out of logs, screenshots and exported evidence. Report package, synthetic HTTP/workerd, signed native simulator and physical results separately. Final export SHA, CI URL and native/physical receipts are **pending**, not implied by the source checkpoint. The [acceptance ledger](https://github.com/andrew-bierman/miradita/issues/19) remains authoritative for open work, including future iCloud work and full live provider fidelity.
