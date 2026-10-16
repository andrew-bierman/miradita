# Miradita

Native configurable monitoring dashboard built with SwiftUI and Swift Charts. tvOS is the first release target; TestFlight comes before App Store submission.

**Development snapshot, not a release candidate.** This snapshot includes the reviewed HTTP/DNS, retention and stable-refresh fixes; View/Edit/Settings integration remains in progress. The stability build passed bounded physical checks, but the requested View/Edit/Settings UI is not yet installed and physically accepted. It is not ready for user UI review or distribution. Existing Apple targets outside tvOS are experimental.

## 🛠 Build and test

Use macOS with Xcode, Swift 6 and the tvOS SDK. Open `BeszelTV.xcodeproj`, select `BeszelTV` and an installed Apple TV simulator. No credentials are needed for fixture tests.

```sh
swift test --scratch-path .build/package-tests --cache-path .build/package-cache
xcodebuild -project BeszelTV.xcodeproj -scheme BeszelTV -configuration Release -sdk appletvsimulator -destination 'generic/platform=tvOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

`project.yml` is the XcodeGen source. Regenerate only with XcodeGen installed and inspect the resulting diff. Device signing, App Store Connect configuration and distribution are separate owner-controlled steps.

See [setup](docs/setup.md), [testing](docs/testing.md) and [architecture](docs/architecture.md) for contributor workflows. The product name is Miradita; `BeszelTV` remains the current Xcode project/scheme name.

## 🧭 Architecture and scope

`Sources/DashboardCore` contains provider clients, typed configuration, session lifecycle, persistence contracts, metrics and deterministic fixtures. `App` contains native presentation and Charts. `Tests` covers contracts and state; `UITests` covers simulator/device workflows.

Beszel uses a direct provider, so omissions in its native charts are not automatically Homepage limitations. Homepage is the first dashboard integration being proved against an explicit source inventory. Homarr is limited offline/import compatibility, not a completed second live backend. Synthetic renderer examples do not establish live integration fidelity.

## 🔐 Privacy and contribution

Never commit credentials, session tokens, private server URLs, account exports, screenshots of personal data or test result bundles. Store local test material outside version control. Use dedicated test accounts and sanitized outcomes. See [contributing](CONTRIBUTING.md), [security](SECURITY.md), [snapshot scope](docs/snapshot.md) and [third-party notices](THIRD_PARTY_NOTICES.md). No public source license has been selected.

## 🗺 Roadmap

Checkboxes describe individual milestones, not blanket integration completion. The linked issues remain open until all their acceptance criteria pass. Partial work is explicitly separated from remaining release gates.

### Verified milestones

- [x] [Publish the initial sanitized source privately (#15)](https://github.com/andrew-bierman/miradita/issues/15) — fresh history, private deployment material excluded, baseline `9c948f0`.
- [x] [Establish generic renderer families and deterministic fixtures (#3)](https://github.com/andrew-bierman/miradita/issues/3) — populated statistics, lists, health, gauges and time-series examples; this is renderer coverage, not full backend parity.
- [x] [Run the exported baseline's local package checks (#10)](https://github.com/andrew-bierman/miradita/issues/10) — 215 XCTest tests, three explicit opt-in skips, zero failures; seven additional formatting tests passed.
- [x] [Verify physical authentication and clean restoration in a newer local Release build (#1, #9)](https://github.com/andrew-bierman/miradita/issues/1) — implementation-owner device evidence reports a real-auth test passing in 58.250 seconds and clean restoration in 26.723 seconds. **Physical evidence applies to the owner-built normal Release;** this export carries the sanitized implementation. This does not close the full auth, persistence or E2E acceptance scope.

- [x] [Preserve Homepage source data and distinguish failed responses (#4)](https://github.com/andrew-bierman/miradita/issues/4) — typed nested values and source-scoped last-good recovery; selected fields no longer define retained response data. Dynamic field editing and full board parity remain open.
- [x] [Verify stable refresh on physical TV (#16)](https://github.com/andrew-bierman/miradita/issues/16) — three manual refreshes and 35 seconds across polling showed zero card shift; real two-host detail/back and session relaunch passed in 77.871 seconds. This is not all-day soak acceptance.
- [x] [Verify updated sanitized export locally (#15)](https://github.com/andrew-bierman/miradita/issues/15) — 242 XCTest cases, three skips, zero failures; seven formatter tests; unsigned Release build passed.

### Remaining acceptance and partial work

The renderer, fixtures, private publication and local device checks above are completed portions of these open workstreams. Further field discovery, Settings and provider parity work remains active. No full-platform or release-ready claim follows from these milestones.

- [ ] [Fix real authentication and self-hosted HTTP/DNS setup](https://github.com/andrew-bierman/miradita/issues/1) — release blocker
- [ ] [Inventory and close Beszel field, chart and history gaps](https://github.com/andrew-bierman/miradita/issues/2) — release
- [ ] [Validate backend-neutral configuration and feature policy](https://github.com/andrew-bierman/miradita/issues/3) — release
- [ ] [Prove Homepage integration against source inventory](https://github.com/andrew-bierman/miradita/issues/4) — release
- [ ] [Validate activity and queue provider contracts](https://github.com/andrew-bierman/miradita/issues/5) — follow-up
- [ ] [Add clean viewing mode and safe idle controls](https://github.com/andrew-bierman/miradita/issues/6) — release
- [ ] [Organize native Settings and reliable remote configuration](https://github.com/andrew-bierman/miradita/issues/7) — release blocker
- [ ] [Verify all-day refresh and recovery lifecycle](https://github.com/andrew-bierman/miradita/issues/8) — release
- [ ] [Verify session security and persistence boundaries](https://github.com/andrew-bierman/miradita/issues/9) — release blocker
- [ ] [Gate release on real E2E and screenshot evidence](https://github.com/andrew-bierman/miradita/issues/10) — release blocker
- [ ] [Audit native Apple accessibility, localization and Charts](https://github.com/andrew-bierman/miradita/issues/11) — release
- [ ] [Complete dashboard customization persistence](https://github.com/andrew-bierman/miradita/issues/12) — release
- [ ] [Prepare TestFlight and App Store review access](https://github.com/andrew-bierman/miradita/issues/13) — release blocker
- [ ] [Evaluate Homarr, Home Assistant and Android after v1](https://github.com/andrew-bierman/miradita/issues/14) — future
- [ ] [Maintain sanitized source and reproducible CI baseline](https://github.com/andrew-bierman/miradita/issues/15) — release

- [ ] [Finish stable refresh across the new UI and all-day use (#16)](https://github.com/andrew-bierman/miradita/issues/16)
- [ ] [Complete rich demo and card coverage (#17)](https://github.com/andrew-bierman/miradita/issues/17)
- [ ] [Finalize product branding (#18)](https://github.com/andrew-bierman/miradita/issues/18)
- [ ] [Plan safe optional iCloud configuration sync (#20)](https://github.com/andrew-bierman/miradita/issues/20)
- [ ] [Support named saved layouts without overwriting personal boards (#21)](https://github.com/andrew-bierman/miradita/issues/21)

[Hosted native checks passed](https://github.com/andrew-bierman/miradita/actions/runs/38957798097) for source snapshot `6cc7ee2d2c0fbbd62019b1c101ab7d60b9b7332a`. CI checks package contracts and an unsigned tvOS Release build; physical UI, authentication and distribution remain separate gates.

## Provider and presentation contract

Provider adapters preserve supported relevant source data within explicit resource/pagination/history bounds. Typed descriptors carry known semantics, units and availability, with safe forward-compatible unknowns. Persisted presentation configuration selects fields/charts/density; compact defaults must not determine data fetched or retained. Credentials are excluded from field catalogs and raw display. The source inspector is a fallback, not completion of field discovery/customization. [Canonical checkbox ledger](https://github.com/andrew-bierman/miradita/issues/19).
