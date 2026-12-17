# Miradita

A configurable native monitoring dashboard built with SwiftUI and Swift Charts. Apple TV is the release focus. TestFlight comes first, with App Store preparation in parallel. Other Apple targets remain experimental.

**Draft candidate: not release-ready.** Exported engineering checks and unsigned Release packaging passed at `b73e023`; scoped normal Release simulator and physical Apple TV journeys also passed. Distribution signing, TestFlight, connected reviewer access and live provider qualification remain open. See [testing](docs/testing.md), the [tvOS go-live roadmap](docs/ROADMAP.md), the [release checklist](docs/RELEASING.md) and the [release register](docs/release/release-readiness.md) for revision and acceptance boundaries; subsequent PR heads require their own checks.

## Native dashboard controls

View keeps the dashboard quiet. Edit exposes arrangement and Settings access. Settings holds connections, imports, manual refresh, disconnect, metrics and administrative information.

The candidate includes:

- In-place move/drop/cancel and card sizing/detail controls; device-local named layouts, density, paging and background/accent appearance.
- Add, edit, duplicate and confirmed removal of cards, with compatible configured-source choices. Computer cards can choose one or all computers; existing host-chart controls remain separate. Removing a card keeps its source connection and retained import inventory.
- Dashboard-title editing independent of the saved-layout name. Native sections can be added, renamed, reordered and removed while keeping their cards; removing a populated section requires a destination, or explicitly ungroups the final section.
- Per-card value selection/order and label override/reset for statistics, lists, health, gauges and time series. Follow-all keeps future source additions visible; custom selection controls explicit order. Missing selected identities remain unavailable rather than becoming zero.
- Visible computer metrics in ordinary Settings. Those existing controls save immediately; card, section, title and nested field edits inside the layout editor remain drafts until the parent Done action. Parent Cancel discards the transaction.

Dedicated tests cover the common editing journeys; this is not a claim that every provider or platform has passed. Raw provider/source definitions, gauge ranges, activity filters and source-path definitions still require Advanced configuration where their contracts are not expressed by the common controls.

## Sources and ownership

Direct Beszel sign-in supplies its own hosts and loaded history. Homepage board/proxy connections are independent and can use explicitly assigned origin-scoped HTTP Basic or bearer credentials. Remember uses this device's non-syncing Keychain; configuration stores references rather than secret values. HTTP remains available for self-hosted setups but does not encrypt credentials or data; prefer HTTPS where available.

Homepage import review retains bounded source inventory separately from the active layout's 32-card limit. Data-only import, available source grouping and reimport-with-native-changes have explicit identity/destination decisions. Unsupported, unselected, null and unavailable data stay accounted for. The inspector and local synthetic API do not establish full provider parity. Live Homepage settings extraction, full deployed-version layout fidelity and independent Homepage-to-Beszel acceptance remain outstanding. Live Homarr is disabled; bounded offline compatibility is separate.

Named layouts and active selection are device-local. iCloud sync is a future enhancement without an approved design; no sync entitlement or credential synchronization is included. The [Worker fixture](services/miradita-worker/README.md) is local synthetic API infrastructure, not a deployed reviewer service.

## Build and contribute

The verified release toolchain is Xcode 26.5 (17F42), including the tvOS 26.5 SDK and Swift 6; CI selects it explicitly. The app deployment target remains tvOS 17. Older Xcode versions are not currently verified; Xcode 16.4 reaches a compiler type-checking limit in the layout editor. Open `Miradita.xcodeproj` and choose `Miradita`. `project.yml` is the XcodeGen source; preserve neutral bundle identifiers and keep personal signing settings out of source control. See [setup](docs/setup.md), [testing](docs/testing.md), [architecture](docs/architecture.md) and [snapshot scope](docs/snapshot.md).

Never commit credentials, private endpoints, personal screenshots or raw authenticated test bundles. See [contributing](CONTRIBUTING.md), [security](SECURITY.md) and [third-party notices](THIRD_PARTY_NOTICES.md). The product name is **Miradita**; [engineering bundle identifiers preserve installation and Keychain compatibility](docs/release/product-identity.md). No public source license has been selected.

See the [tvOS go-live roadmap](docs/ROADMAP.md) for shipped work and launch priorities, and the [release checklist](docs/RELEASING.md) for build evidence and TestFlight and App Store steps.

The [acceptance ledger](https://github.com/andrew-bierman/miradita/issues/19) tracks remaining work, including [customization](https://github.com/andrew-bierman/miradita/issues/12), [Homepage fidelity](https://github.com/andrew-bierman/miradita/issues/4), [iCloud](https://github.com/andrew-bierman/miradita/issues/20), [saved layouts](https://github.com/andrew-bierman/miradita/issues/21), [E2E](https://github.com/andrew-bierman/miradita/issues/10) and [TestFlight/reviewer access](https://github.com/andrew-bierman/miradita/issues/13). Implemented features do not close their acceptance issues automatically.

## Provider and presentation contract

Provider adapters preserve supported relevant source data within explicit resource/pagination/history bounds. Typed descriptors carry known semantics, units and availability, with safe forward-compatible unknowns. Persisted presentation configuration selects fields/charts/density; compact defaults must not determine data fetched or retained. Credentials are excluded from field catalogs and raw display. The source inspector is a fallback, not completion of field discovery/customization. [Canonical checkbox ledger](https://github.com/andrew-bierman/miradita/issues/19).

## App Store screenshots

Run `bash scripts/app_store_screenshots.sh` on a clean Mac test account with English as the system language, Xcode 26.5, the iOS simulator runtime, uv and Screen Recording access. Use an account with no saved Miradita sources or credentials. The script builds Release, creates temporary iPhone 17 Pro Max and iPad Pro 13-inch (M5) simulators, and captures a separate Mac window. The capture checks for the visible demo label, CPU and disk headings before framing. Review the sample data and framed PNGs in `docs/app-store/screenshots` before committing. Keep authenticated evidence private. The tvOS submission uses separate Apple TV assets outside the Cirque device frames.

## iPhone and Apple TV end-to-end tests

Run `scripts/e2e` on macOS with Python 3.10+, Xcode 26 or later, and the iOS
and tvOS runtimes for iPhone 16 Pro Max and Apple TV 4K. Each suite gets a new
simulator. The command executes serially, rejects skipped or missing tests and
removes its simulators and build output. No live server or credentials are needed.

- `scripts/e2e --platform iOS` checks dashboard recovery, history, metrics,
  settings validation, customization and persistence.
- `scripts/e2e --platform tvOS` runs the MiraditaCloud plan. It uses remote
  control input to open Edit and Settings and return to the dashboard. Physical
  Apple TV acceptance remains a separate release gate.
