# Miradita

Native configurable monitoring dashboard built with SwiftUI and Swift Charts. tvOS is the first release target; TestFlight comes before App Store submission.

**tvOS development baseline.** This branch includes the reviewed HTTP/DNS, retention and stable-refresh fixes. View, Edit and Settings are being integrated separately. See the [roadmap](docs/ROADMAP.md) and [release checklist](docs/RELEASING.md) for the uploaded build and remaining acceptance.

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

See the [tvOS go-live roadmap](docs/ROADMAP.md) for shipped work and launch priorities, and the [release checklist](docs/RELEASING.md) for build evidence and TestFlight and App Store steps.

## Provider and presentation contract

Provider adapters preserve supported relevant source data within explicit resource/pagination/history bounds. Typed descriptors carry known semantics, units and availability, with safe forward-compatible unknowns. Persisted presentation configuration selects fields/charts/density; compact defaults must not determine data fetched or retained. Credentials are excluded from field catalogs and raw display. The source inspector is a fallback, not completion of field discovery/customization. [Canonical checkbox ledger](https://github.com/andrew-bierman/miradita/issues/19).
