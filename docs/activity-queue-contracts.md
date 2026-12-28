# Activity & Queue Provider Contracts

Owner issue: [#5](https://github.com/andrew-bierman/miradita/issues/5).

## 1. Activity Provider Contracts (`codex`, `claude-code`)

- **Providers**: `ActivityProvider.codex` (`"codex"`), `ActivityProvider.claudeCode` (`"claude-code"`).
- **Schema (`AgentActivitySummary` v1)**: Strict top-level keys (`version`, `host`, `provider`, `coverage`, `collectorGeneration`, `collectorCheckedAt`, `sessions`), `<= 262_144` bytes, `<= 100` sessions, unique opaque `id` aliases (`[A-Za-z0-9_-]`, `<= 80` chars), and evidence-to-state invariants:
  - `runtime-status` -> any state except `ended`
  - `validated-idle` -> `idle`
  - `session-end` -> `ended`
  - `unverified` -> `unknown`
- **Ordering & Coverage (`AgentActivityFeed`)**:
  - Strictly increasing `collectorCheckedAt` prevents replay of stale snapshots; `collectorGeneration` change marks prior sessions `awaitingReconfirmation` until re-observed.
  - `connected-observed-sessions` (partial coverage) retains prior sessions not present in the latest payload rather than inferring `ended`; `complete` replaces omitted sessions.
  - Both `collectorIsFresh(at:)` and `session.isStale(at:)` enforce a `90s` freshness window (`[-60s, +90s)`).
- **Counts & Auth/Unavailable Semantics (`AgentActivitySnapshots`, `OperationalClient`)**:
  - `runningCount` / `idleCount` require complete, fresh, verified evidence; otherwise `AgentActivitySnapshots` renders `"Running: Unknown · Idle: Unknown"` — never `0`.
  - HTTP `401`/`403` or `SourceAuthorizationError` sets `WidgetIssue.authentication`; transport/5xx/invalid payloads mark the feed `unavailable` (`.unavailable`). Credential revision changes clear cached `activityFeeds`.

## 2. Queue & Status Provider Contracts (`customapi` + `Freshness`)

- **Freshness (`OperationalSource.Freshness`)**: Configured `stateKey` (`"state"`), `ageKey` (`"age"`), `timestampKey`, and distinct `freshValue` (`"Fresh"`), `staleValue` (`"Stale"`), `authenticationValue` (`"Credential required"`).
- **Health & Zero Distinction (`OperationalSnapshots`)**:
  - Only `freshValue` or `staleValue` authorizes measurement projection; `authenticationValue` produces `WidgetIssue.authentication`, `sampledAt: nil`, and `.missing` for every field.
  - Any other or ambiguous `state` produces `WidgetIssue.unavailable` and `.missing` fields — never numeric `0`.
  - Explicit numeric `0` is preserved only when `issue == nil` and the field resolves to `0`.

## 3. Remaining External / Live Gates

- Live end-to-end verification against authorized `codex` / `claude-code` collectors and physical Apple TV evidence remains an external/operator gate.
