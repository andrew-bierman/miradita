---
title: Post-v1 evaluation — Homarr, Home Assistant, and Android
status: scoped evaluation (post-v1)
date: 2026-12-19
issue: https://github.com/andrew-bierman/miradita/issues/14
---

# Post-v1 evaluation: Homarr, Home Assistant, and Android

This document scopes the post-v1 evaluation tracked in [issue #14](https://github.com/andrew-bierman/miradita/issues/14). None of the three tracks are part of the initial tvOS `1.0.0` launch; see [ROADMAP.md](../ROADMAP.md) and [snapshot.md](../snapshot.md) for current release boundaries. No live-backend or cross-platform shipping claims are made here.

## 1. Homarr (bounded experimental prototype)

### Current state on `main`
- **Board import**: [`HomarrBoardImporter`](../../Sources/DashboardCore/HomarrBoardImporter.swift) decodes a bounded Homarr v2.6.0 board projection (`version == nil`, at most 32 items, unique item and layout IDs, a `base` layout with `1...64` columns). `stats` widgets (up to 100 entries, excluding `hidden`) map to `statistics` cards with `homarr:<integrationId>` source bindings and explicit `fieldKeys`/`fieldLabels`. Unknown widget kinds remain visible as `homarr:<kind>` with `homarr:unresolved` rather than guessing a direct-hub match.
- **Statistics mapping**: [`HomarrStatistics`](../../Sources/DashboardCore/HomarrStatistics.swift) provides read-only decoding for unbatched Homarr v2.6.0 tRPC + SuperJSON catalog/snapshot responses (rejecting SuperJSON `meta` envelopes). [`HomarrStatisticsExamples`](../../Sources/DashboardCore/HomarrStatistics.swift) supplies constructed fixture samples only, not recorded live responses.
- **Capability gate**: [`Capability.homarrImport`](../../Sources/DashboardCore/CapabilityPolicy.swift) is disabled in Release builds, and [`DashboardConfiguration`](../../Sources/DashboardCore/DashboardConfiguration.swift) rejects `homarr:` imports/cards when the capability is disallowed.
- **Regression coverage**: [`HomarrBoardTests`](../../Tests/DashboardCoreTests/HomarrBoardTests.swift), [`HomarrIndependentTests`](../../Tests/DashboardCoreTests/HomarrIndependentTests.swift), and [`HomarrStatisticsTests`](../../Tests/DashboardCoreTests/HomarrStatisticsTests.swift).

### Remaining gaps & promotion criteria
1. **No live transport or auth adapter**: Miradita has no live Homarr HTTP client, session lifecycle, or origin-scoped credential binding.
2. **Widget breadth**: Non-`stats` Homarr widgets remain unresolved placeholders; each additional widget kind needs an explicit typed schema rather than arbitrary web-widget embedding.
3. **Promotion gate**: Keep `homarrImport` disabled in Release until a live-client slice proves the same provider-neutral contract ([architecture.md](../architecture.md))—origin-scoped auth, explicit payload bounds, zero/unavailable/stale distinction, and sanitized live parity against a real Homarr v2.6.0+ instance.

---

## 2. Home Assistant (read-only inventory & auth boundary)

### Current state on `main`
- Zero Home Assistant implementation, fixtures, or documentation exist on `main`.

### Scoped evaluation
1. **Read-only entity/service inventory first**:
   - Start with a bounded, read-only inventory that maps selected Home Assistant REST state objects (`/api/states` or filtered entity IDs) into Miradita's existing provider-neutral card families (`statistics`, `health`, `lists`, `gauges`, `time series`).
   - Initial candidate domains: `sensor`, `binary_sensor`, `climate`, `switch`/`light` (read-only state & attributes).
   - Explicitly out of scope for initial evaluation: state-mutating service calls (`POST /api/services/...`), WebSocket event streaming, and Lovelace YAML/web-card rendering.
2. **Auth & transport boundary**:
   - Follow the origin-scoped authorization rules in [architecture.md](../architecture.md): bind a user-supplied Long-Lived Access Token (Bearer) to an explicit origin (`http://` or `https://`, noting plaintext implications for local HTTP).
   - Session-only tokens stay in memory; `Remember` stores tokens in the non-syncing device Keychain. Tokens must never enter exported configurations, diagnostic logs, or future sync payloads, and `Forget` performs local deletion only.
   - Transport must reject HTTP redirects and must not borrow credentials from Beszel or Homepage sources.
3. **Payload, freshness, and retention bounds**:
   - Large Home Assistant instances can expose hundreds of entities; enforce an explicit response-size cap and entity allowlist/filter before projecting into the 32-card active layout limit and the 480 KiB tvOS preferences budget.
   - Map `unavailable` and `unknown` states explicitly (distinct from numeric `0` or `false`), and derive freshness from Home Assistant's `last_updated` / `last_changed` timestamps rather than local fetch time.
4. **Verification gate**:
   - Start with synthetic fixture contract tests in `DashboardCoreTests` before any live-server work, followed by sanitized live-instance parity and independent review.

---

## 3. Android (explicitly deferred until after Apple v1 acceptance)

### Current state on `main`
- Zero Android code or build targets exist on `main`; Android is explicitly marked unsupported in release documentation.

### Scoped evaluation
1. **Sequencing gate**:
   - Android work is **deferred** until Apple tvOS `1.0.0` clears the launch blockers in [ROADMAP.md](../ROADMAP.md) (integrated source qualification, live Homepage/Beszel parity, physical Apple TV Siri Remote acceptance, and TestFlight/App Store release).
2. **Shared contract vs. native implementation**:
   - `Sources/DashboardCore` is Swift 6 / `Foundation`. Rather than introducing a Swift-to-Kotlin FFI bridge upfront, the recommended first step is formalizing versioned, provider-neutral JSON schemas and fixture suites for `DashboardConfiguration`, `WidgetSnapshot`, and source bindings so a Kotlin client can validate identical semantics independently.
   - UI scope: Kotlin + Jetpack Compose (phone/tablet) and Compose for TV (Android TV / Google TV D-pad focus navigation, preserving Miradita's clean `View` vs. deliberate `Edit` / `Settings` separation).
   - Auth & storage scope: Android Keystore / encrypted local storage for origin-scoped credentials (`Remember` / `Forget`), keeping credentials device-local and non-syncing.
3. **Out of scope for initial Android evaluation**:
   - Embedded WebView dashboards, cross-platform cloud sync (blocked on [issue #20](https://github.com/andrew-bierman/miradita/issues/20) design), and Swift/Kotlin shared-binary FFI unless schema-only sharing proves insufficient.
