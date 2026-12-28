# Activity & Queue Provider Contracts

Owner issue: [#5](https://github.com/andrew-bierman/miradita/issues/5).

This document inventories the provider adapters, decoders, provenance tracking, failure
classification, and regression coverage for agent activity (`codex`, `claude-code`) and configured
queue / operational summary endpoints. The wire-level rules also appear in
[provider-contracts.md](provider-contracts.md).

## 1. Contract Inventory

| Layer | Components | Contract |
| --- | --- | --- |
| Activity provider binding | `ActivityProvider`, `ActivityCoverage`, `ActivityState`, `ActivityEvidence`, `OperationalSource.ActivityBinding`, `OperationalSource.validated()` | Providers are `codex` and `claude-code`. Activity sources require `presentation == .list`, no `fields`, no `freshness`, and an ASCII `[A-Za-z0-9_-]` host alias (`1...80` chars). |
| Activity payload decoder | `AgentActivitySummary.decode`, `ActivityError` | Closed top-level and per-session keysets, `262_144`-byte limit, at most `100` sessions, unique id aliases, version `1`, ISO-8601 timestamps, duplicate object keys rejected, and evidence/state coupling: `runtime-status` excludes `ended`, `validated-idle` requires `idle`, `session-end` requires `ended`, `unverified` requires `unknown`. Host/provider mismatches throw `.wrongSource` and become unavailable at the client boundary. |
| Activity ordering & counts | `AgentActivityFeed`, `AgentActivitySnapshots` | Strictly increasing `collectorCheckedAt` rejects replay. A changed `collectorGeneration` marks sessions awaiting reconfirmation until a higher sequence arrives. Partial coverage retains prior sessions instead of inferring `ended`; complete coverage replaces omitted sessions. `runningCount` / `idleCount` return `nil` unless coverage is complete, the collector is fresh (`[-60s, +90s)`), and all non-ended sessions are fresh, verified, and not awaiting reconfirmation. Validated `.ended` rows do not poison complete counts. |
| Activity transport & auth | `OperationalClient.fetch`, `requestData`, `SourceAuthorizationService` | HTTP `401`/`403` and `SourceAuthorizationError` map to `.authentication`; other non-2xx, malformed, future-timestamp, oversized, and transport failures map to `.unavailable`. Both mark the feed unavailable and clear counts to `"Running: Unknown · Idle: Unknown"`. Credential revision changes clear cached activity feeds; a missing credential makes no request. |
| Queue source & freshness binding | `OperationalSource.Freshness`, `OperationalSource.validated()` | Configures `stateKey`, `ageKey` or explicit `timestampKey`, and distinct `freshValue` / `staleValue` / `authenticationValue`. Explicit `timestampKey` never falls back to `ageKey` or local fetch time. |
| Queue payload decoder | `SourceDocument`, `SourceFieldPath`, `OperationalSnapshots.decode` | `SourceDocument` enforces the `256 KiB` limit, depth `<= 32`, value count `<= 10,000`, credential-key redaction, and duplicate-key detection for selected paths. `OperationalSnapshots` preserves configured field order, explicit `0` counts, typed scalar validation, finite/precision checks, and per-field notices. Ambiguous credential or duplicate selected paths become `.missing`. |
| Queue transport & state | `OperationalClient.requestData`, `OperationalStore` | `requestData` enforces 2xx status, the `262_144`-byte streaming cap, cancellation, origin-bound credentials, and maps 401/403 to authentication and other HTTP/transport failures distinctly. `OperationalClient.fetch` throws those errors for generic sources; `OperationalStore` records `.authentication`/`.unavailable`, pauses polling on authentication, and retains last-successful values only through `FailureValuePolicy.retainLastSuccessful`. |
| Provenance & fixture isolation | `SourceProvenance`, `WidgetConfig`, `FixtureCustomWidget`, `WidgetFixtures` | Omitted source provenance defaults to `.live`; fixtures must opt in explicitly as `.fixture`. Successful and failed snapshots preserve declared provenance. `FixtureCustomWidget` (`homepage:queue`) reads only `.fixture` snapshots with no issue; live or failed snapshots never fall back to fixture counts. |

## 2. Failure Classification Matrix

| Payload or event | Activity result | Queue / status result |
| --- | --- | --- |
| Healthy complete/current evidence with zero sessions | `issue == nil`, counts `Running: 0 · Idle: 0` | Fresh or stale configured `state` values with explicit `0` preserve `.number(0)` |
| Healthy explicit zero queue fields | Not applicable | `issue == nil`, sampled timestamp resolved from freshness, `.number(0)` preserved |
| Explicit stale state | Source stale; unexpired last-known rows may remain, but overall counts require current evidence | `sourceIsStale == true`, `issue == nil`, explicit counts preserved |
| Auth required (`authenticationValue`, HTTP `401`/`403`, missing/rejected credential) | `WidgetIssue.authentication`, unknown counts, no sampled timestamp on initial failure | `WidgetIssue.authentication`, `sampledAt == nil`, all projected fields `.missing` (`"Unavailable"`) |
| Unavailable state, non-2xx, oversized response | `WidgetIssue.unavailable`, unknown counts, payload not accepted | `WidgetIssue.unavailable`, `sampledAt == nil`, fields `.missing` |
| Malformed JSON/schema, duplicate keys, wrong host/provider, future timestamp | Invalid summary rejected atomically; feed marked unavailable; counts unknown | `WidgetIssue.unavailable` when the document/freshness envelope is unusable; ambiguous selected fields become `.missing`, never `0` |
| Transport failure | `WidgetIssue.unavailable`; prior feed retained only as stale last-known evidence with unknown counts | `requestData` throws; initial store failure is `.unavailable` with no sample; later failure retains last-good sample separately from the issue |
| Partial coverage / restarted collector | Counts `"Running: Unknown · Idle: Unknown"` until reconfirmed | Not applicable |

## 3. Regression Coverage

`Tests/DashboardCoreTests/ActivityQueueContractTests.swift` covers:

- Both activity providers across HTTP `401`/`403`/`503`, transport errors, malformed/duplicate/future/invalid-evidence payloads, missing source credentials (no request), and recovery to a healthy complete empty snapshot (`Running: 0 · Idle: 0`).
- Activity duplicate-key rejection and wrong-source classification.
- Queue healthy all-zero fields, malformed/oversized/ambiguous-state payloads, duplicate selected fields becoming `.missing`, auth/unavailable/transport failures through `OperationalClient` and `OperationalStore`, and fixture provenance across activity and queue failures.
- Existing supporting suites cover feed ordering, partial coverage, generation restart, credential revision eviction, homepage fixture isolation, and generic snapshot projection (`AgentActivityTests`, `OperationalActivityTests`, `OperationalSnapshotTests`, `OperationalDomainFailureTests`, `WidgetContractTests`, `FixtureCustomWidgetTests`).

Local non-Swift verification commands:

```sh
python3 -m unittest tools/tests/test_native_swiftui.py tools/tests/test_duo_adaptive_layout.py tools/tests/test_plist_verifiers.py
git diff --check
```

## 4. Remaining External / Live-Provider Verification Gate

Package tests and synthetic `URLProtocol` fixtures prove parsing, ordering, provenance, and failure
classification only; they do not establish live provider fidelity or physical Apple TV behavior. The
issue #5 release gate remains open until an authorized operator records sanitized results for:

- Real `codex` and `claude-code` collectors showing complete zero, active counts, partial coverage,
  generation restart/reconfirmation, auth-required/revoked, unavailable, malformed, and transport
  failure states on a signed build.
- A real configured queue/status endpoint showing fresh zero, explicit stale zero, auth-required,
  unavailable, malformed, and transport failure states with `Unknown`/`Unavailable` never replaced by
  `0`.
- Physical Apple TV presentation confirming the non-zero failure labels and last-known/stale states
  without exposing credentials or private endpoints. Keep authenticated result bundles private and
  record only sanitized results against the exact tested SHA, build configuration, and device/session
  conditions; do not claim this gate from package or synthetic fixture runs.
