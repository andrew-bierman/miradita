# All-Day Refresh & Recovery Lifecycle

Owner issue: [#8](https://github.com/andrew-bierman/miradita/issues/8) (related: [#6](https://github.com/andrew-bierman/miradita/issues/6) View/Edit modes, [#16](https://github.com/andrew-bierman/miradita/issues/16) refresh stability).

## 1. Polling, Cancellation & Foreground/Background

- **`DashboardStore` & `OperationalStore`**: Cooperative `Task` cancellation (`PollLifecycleTests`) stops polling cleanly without publishing canceled results or leaving `loading == true`. `StreamCancellationTests` verifies mid-stream HTTP body cancellation.
- **App-scoped keep-awake (`DashboardIdlePolicy` / `DashboardIdleTimerLease`)**: Disables `UIApplication.shared.isIdleTimerDisabled` only while tvOS passive `.view` is active (`scenePhase == .active`), restoring the prior value on `.edit`, backgrounding, or exit — never altering OS sleep or network settings.

## 2. Error, Offline, Stale & Recovery Semantics

- **`DashboardStore`**: Transport/auth failures retain last-known `hosts` and `lastSuccess` while surfacing `error`; subsequent successful `refresh()` clears `error` and updates `lastSuccess`.
- **`OperationalStore` (`FailureValuePolicy` & `WidgetFailedResponse`)**: `customapi` and `HomepageBeszelAdapter` opt into `retainLastSuccessful`, preserving last-good measurements and `sampledAt` while recording the latest failed response separately (`OperationalDomainFailureTests`). Source edits or removal invalidate cached samples.
- **Bounded retention**: `ObservedTimeSeries` and `AgentActivityFeed` cap retained history/session windows (`<= 100` sessions / `<= 30` series points) for prolonged all-day display.

## 3. Remaining External / Physical Gates

- Full 15-minute physical Apple TV passive-View soak with memory metrics and release-on-exit verification remains an external device gate (`docs/release/passive-view-soak-diagnosis-2026-10-17.md`).
