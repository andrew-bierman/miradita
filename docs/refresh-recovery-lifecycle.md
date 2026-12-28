# All-Day Refresh & Recovery Lifecycle

Owner issue: [#8](https://github.com/andrew-bierman/miradita/issues/8) (related: [#6](https://github.com/andrew-bierman/miradita/issues/6) View/Edit modes, [#16](https://github.com/andrew-bierman/miradita/issues/16) refresh stability).

## 1. Polling, Cancellation & Foreground/Background

- **`DashboardStore` & `OperationalStore`**: Cooperative `Task` cancellation (`PollLifecycleTests`, `RefreshLifecycleTests`) stops polling cleanly without publishing canceled results, keeps `loading` true until alerts finish, and leaves `loading == false` after cancellation. Overlapping refreshes are single-flight, including while alerts are loading. `StreamCancellationTests` verifies mid-stream HTTP body cancellation and last-good retention with retry.
- **Background/foreground pause and resume**: `App/MiraditaApp.swift` keys polling tasks on `isPollingActive`; leaving active scene cancels the poll task and foregrounding restarts it with an immediate refresh. `RefreshLifecycleTests` models that task boundary with controlled gates and verifies that a canceled in-flight refresh preserves last-known data and the resumed poll publishes current data. This is controlled lifecycle simulation, not a genuine OS interruption.
- **Auth pause**: `OperationalStore.poll` pauses a source after authentication failure until the provider's authorization revision or the source configuration changes; manual refresh can retry (`OperationalStoreTests`).

## 2. Error, Offline, Stale & Recovery Semantics

- **`DashboardStore`**: Transport failures retain last-known `hosts` and `lastSuccess` while surfacing `error`; failed retries do not advance `lastSuccess`. A subsequent successful refresh clears `error` and updates `lastSuccess` (`RefreshRecoveryLifecycleTests`, `RefreshLifecycleTests`).
- **`OperationalStore` (`FailureValuePolicy` & `WidgetFailedResponse`)**: Configured and `HomepageBeszelAdapter` sources opt into `retainLastSuccessful`, preserving last-good measurements and `sampledAt` while recording the latest failed response separately (`OperationalDomainFailureTests`). Transport failures and retries keep last-good values and timestamps without appending a sample to `ObservedTimeSeries`; recovery clears `issue`/`failedResponse` and starts a new chart segment (`RefreshLifecycleTests`). Source edits or removal invalidate cached samples.
- **Observations are honest**: `ObservedTimeSeries` keeps only actual session observations with finite timestamps/values, rejects future observations beyond 60 seconds and observations outside the source's `staleAfter`, dedupes second-level jitter, and breaks segments after gaps greater than 90 seconds or failed/unusable observations. Missing or stale values are never interpolated or prefilled.

## 3. Bounded Resource Retention

- **`ObservedTimeSeries`**: retains at most **60 points per configured field** in a rolling **1,800-second** window. Failed observations prune expired points and never append (`ObservedTimeSeriesTests`, `RefreshLifecycleTests`).
- **`AgentActivityFeed`**: retains at most **100 sessions** per configured activity feed, drops omitted partial-coverage sessions older than 86,400 seconds, and rejects future timestamps beyond 60 seconds (`AgentActivityTests`). `OperationalClient` bounds retained activity feeds to 32 per authorization revision and clears them when authorization changes (`OperationalActivityTests`).
- **Host requests**: `BeszelClient` requests the newest 50 alert-history entries plus a 50-entry active-alert query, deduplicating the result, and limits one-minute history requests to 60 samples (100 for longer ranges) (`ClientTests`). `OperationalStore` caps concurrent source requests at 6 (`OperationalStoreTests`).
- **App-scoped keep-awake (`DashboardIdlePolicy` / `DashboardIdleTimerLease`)**: Disables `UIApplication.shared.isIdleTimerDisabled` only while tvOS passive `.view` is active (`scenePhase == .active`), restoring the prior value on `.edit`, backgrounding, or exit (`DashboardIdleTimerLeaseTests`). It never alters Apple TV system sleep or network settings.

## 4. Verification Boundary & Remaining Physical Gates

The tests above are controlled fixtures: package tests, source checks, simulator tests and synthetic loopback HTTP runs do not establish a genuine all-day Apple TV soak. A green unit-test result here verifies state-machine and retention semantics only.

Remaining external gates for #8:

- Full **15-minute green physical Apple TV passive-View soak** on the candidate signed binary with memory metrics captured, screen-saver/idle behavior verified, and release-on-exit restoration verified. The earlier 2026-10-17 issue comment recorded an aborted run and cited a diagnosis receipt that is not present in repository history; no historical soak is claimed here as current evidence.
- Genuine OS wake/network interruption, prolonged all-day memory/leak behavior, and real remote interaction remain unqualified. Record sanitized device/live evidence or keep the blocker explicit; do not infer acceptance from static review or controlled fixtures.
