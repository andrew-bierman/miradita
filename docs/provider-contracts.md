# Activity and Queue Provider Contracts

This document specifies Miradita's provider-neutral contracts for **agent activity** and **queue / operational summary** endpoints in `Sources/DashboardCore`.

## 1. Provenance and Capability Boundaries

- **Provenance (`SourceProvenance`)**: Every `OperationalSource` and `WidgetConfig` carries `.live` (default when omitted) or `.fixture`.
  - Preview/sample widgets such as `FixtureCustomWidget` (`homepage:queue`) are isolated behind `provenance == .fixture` and `issue == nil`; live or errored snapshots never fall back to fixture counts.
- **Zero vs. Unavailable / Auth-Required**:
  - Valid `0` counts (`0` running sessions, `0` pending jobs) are preserved as `.number(0)` / `0`.
  - Missing, `null`, non-finite, precision-losing, credential-named, or unauthenticated values become `.missing` (`"Unavailable"` / `nil` / `"Unknown"`), never `0`.

## 2. Activity Provider Contract (`AgentActivitySummary` v1)

Implemented in `AgentActivity.swift` and `AgentActivitySnapshots.swift`:

- **Providers**: `codex`, `claude-code` (`ActivityProvider`).
- **Source binding**: `OperationalSource` must use `presentation == .list`, `fields.isEmpty`, `freshness == nil`, and a valid ASCII `[A-Za-z0-9_-]` `activity.host` alias (`1...80` chars).
- **Top-level closed keyset** (max `262_144` bytes, max `100` sessions):
  `version` (`1`), `host`, `provider`, `coverage` (`connected-observed-sessions` | `complete`), `collectorGeneration`, `collectorCheckedAt` (ISO-8601), `sessions`; duplicate object keys are rejected as `invalidSummary`.
- **Per-session closed keyset**:
  `id` (unique alias), `state` (`running` | `idle` | `waiting` | `ended` | `error` | `unknown`), `observedAt` (ISO-8601), `evidence` (`runtime-status` | `validated-idle` | `session-end` | `unverified`), `sequence` (`UInt64`).
- **State / evidence coupling**:
  - `runtime-status` requires `state != .ended`.
  - `validated-idle` requires `state == .idle`.
  - `session-end` requires `state == .ended`.
  - `unverified` requires `state == .unknown`.
- **Ordering, freshness, and partial coverage**:
  - Future timestamps (`> now + 60s`) are rejected atomically before mutating feed state.
  - Replay (`collectorCheckedAt <= previous`) and stale per-session `sequence`/`observedAt` updates are ignored; `collectorGeneration` changes mark existing sessions `awaitingReconfirmation` until a higher `sequence` arrives.
  - `connected-observed-sessions` retains previously observed sessions (up to `100` / `86_400s`) without inferring omitted sessions ended.
  - `runningCount(at:)` / `idleCount(at:)` return `nil` (`"Running: Unknown · Idle: Unknown"`) unless `coverage == .complete`, collector is available and fresh (`-60s <= age < 90s`), and all non-`.ended` sessions are fresh and `!= .unknown`. Validated `.ended` sessions do not poison `complete` counts after 90s.
- **Health & auth semantics**:
  - HTTP `401`/`403` and `SourceAuthorizationError` map to `WidgetIssue.authentication`; malformed/non-2xx/future responses map to `.unavailable`. Both mark the feed unavailable and clear active counts to `Unknown` rather than fabricating `0`.

## 3. Queue & Operational Summary Contract (`OperationalSnapshots`)

Implemented in `OperationalSnapshots.swift`, `OperationalClient.swift`, and `OperationalStore.swift`:

- **Generic scalar projection**: Supports `statistics` (e.g., queue `pending`, `claimed`, `blocked`, `completed`), `list`, `health`, `timeSeries`, and `gauges` via `SourceDocument` (256 KiB cap, depth ≤ 32, value count ≤ 10,000, credential-key redaction).
- **Freshness & auth envelope**:
  - When `freshness` is configured, `stateKey` (`"state"`) must match `freshValue` (`"Fresh"`) or `staleValue` (`"Stale"`). `authenticationValue` (`"Credential required"`) sets `WidgetIssue.authentication`; any other state sets `.unavailable`, suppresses `sampledAt`, and forces all projected fields to `.missing` with `fieldNotices`.
  - `sampledAt` resolves from `freshness.timestampKey` (must be present and valid ISO-8601; never falls back to `ageKey` or local fetch time) when `timestampKey` is configured, or from `freshness.ageKey` (`"<N>s"`) otherwise.
  - Subsequent fetch failures in `OperationalStore` retain last-successful values while surfacing `issue` and `failedResponse` and never appending failed samples to `ObservedTimeSeries`.
