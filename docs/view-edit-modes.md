# Dashboard View & Edit Modes

Owner issue: [#6](https://github.com/andrew-bierman/miradita/issues/6) (related: [#7](https://github.com/andrew-bierman/miradita/issues/7) Settings, [#8](https://github.com/andrew-bierman/miradita/issues/8) all-day lifecycle, [#12](https://github.com/andrew-bierman/miradita/issues/12) layout editing).

## 1. Architecture (`App/DashboardViewMode.swift`)

- **Default launch state**: `DashboardView` initializes `viewMode = .view` (ephemeral; never persisted as an admin mode).
- **tvOS (`NativeDashboardMode` + `PassiveDashboardInteraction` + `DashboardIdlePolicy`)**:
  - **View mode (idle all-day display)**: Navigation bar is `.hidden` (unless `needsSetup` or VoiceOver is active). No Refresh, Disconnect, privacy-policy links, or "sources configured" admin chrome are rendered. `PassiveDashboardInteraction` makes the passive surface focusable (`dashboard-passive-surface`) so remote `Menu` / tap / VoiceOver `"Edit dashboard"` action transitions to `.edit` without hiding any focused control.
  - **`DashboardIdlePolicy` (`DashboardIdleTimerLease`)**: Disables system idle timer only while `.view` is active and `scenePhase == .active`, restoring the prior `isIdleTimerDisabled` value on `.edit`, backgrounding, or disappearance.
  - **Edit mode**: Reveals the navigation bar (`dashboard-edit-mode`) with **Arrange** (`dashboard-arrange-open`), **Settings** (`dashboard-settings-open`), and **Done** (`dashboard-edit-done`), and enables native card focus links for detail inspection.
- **iOS / macOS (`StandardDashboardMode`)**:
  - Touch/pointer platforms expose `Refresh` (`dashboard-refresh`), `Edit` (`dashboard-edit-open`), and `Settings` (`dashboard-settings-open`) in `.view`, switching to `Arrange`, `Settings`, and `Done` in `.edit`.

## 2. Automated Coverage & Remaining Gates

- **UI tests**: `UITests/ViewModeUITests.swift` (safe top/overflow scrolling, remote `Menu` → Edit → card detail → Back → `Done`), `UITests/FlowStateUITests.swift`, `UITests/SessionPersistenceUITests.swift`, `MacUITests/DashboardMacUITests.swift`, `MobileUITests/DashboardMobileUITests.swift`.
- **Unit tests**: `DashboardIdleTimerLeaseTests`, `DashboardPresentationRulesTests`, `DashboardViewEditContractTests`.
- **Remaining external gate**: Fresh physical Apple TV remote-navigation screenshots & sustained idle motion check before closing `#6`.
