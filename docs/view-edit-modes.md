# Dashboard View & Edit Modes

Owner issue: [#6](https://github.com/andrew-bierman/miradita/issues/6) (dependencies: [#7](https://github.com/andrew-bierman/miradita/issues/7) Settings, [#12](https://github.com/andrew-bierman/miradita/issues/12) layout editing; related: [#8](https://github.com/andrew-bierman/miradita/issues/8) all-day lifecycle).

## 1. Architecture

- **Shared policy (`Sources/DashboardCore/DashboardViewEditPolicy.swift`)**: `DashboardViewMode` is ephemeral and always starts in `.view`; it is never persisted as an admin mode. `DashboardViewEditPolicy` derives toolbar visibility, setup/VoiceOver entry, passive-surface focus, card interactivity, idle-timer eligibility, configuration notices, and root Menu handling from one value. `DashboardSettingsOwnedControl` enumerates the administration controls that are forbidden from dashboard chrome.
- **Dashboard shell (`App/DashboardViewMode.swift`, `App/MiraditaApp.swift`)**:
  - **tvOS idle View (`NativeDashboardMode` + `PassiveDashboardInteraction` + `DashboardIdlePolicy`)**: The navigation bar is `.hidden` only when the dashboard is configured and no setup/VoiceOver entry needs focus. No Refresh, Disconnect/forget, privacy-policy link, setup instructions, configuration notices, source inventory, or "sources configured" copy is rendered. The passive surface is the focus target (`dashboard-passive-surface`); remote `Menu`, tap, or VoiceOver `"Edit dashboard"` enters Edit. `PassiveDashboardInteraction` uses `.focusable(enabled)` instead of switching view trees, preserving scroll and focus identity when the mode changes.
  - **Edit mode**: Reveals the native navigation bar (`dashboard-edit-mode`) with **Arrange** (`dashboard-arrange-open`), **Settings** (`dashboard-settings-open`), and **Done** (`dashboard-edit-done`). Layout/card controls live behind Arrange; configuration diagnostics appear only in Edit.
  - **Touch/pointer platforms (`StandardDashboardMode`)**: View exposes Edit (`dashboard-edit-open`) and Settings (`dashboard-settings-open`); Edit exposes Arrange, Settings, and Done. Toolbar buttons all carry titles and SF Symbols. The Refresh toolbar action (`dashboard-refresh`) is removed from both modes; manual Refresh lives in Settings (`settings-refresh`). Non-tvOS may still use the native pull-to-refresh gesture.
  - **Idle lease (`DashboardIdleTimerLease`)**: `DashboardIdlePolicy` uses `DashboardViewEditPolicy.preventsIdleSleep`, which is true only for a configured, visible, active, unobstructed View. Edit, setup/VoiceOver, Settings/editor modals, session restore, backgrounding, or disappearance release the lease and restore the prior `isIdleTimerDisabled` value.
  - **Discoverability and focus**: First-run setup (`needsSetup`) and VoiceOver keep a focusable View toolbar entry (`Set up` / `Edit`), and connection/configuration failure banners keep Settings/connection recovery reachable. Modal presentation does not change `viewMode`; closing Settings/Arrange returns to the same mode with the same underlying dashboard state and focus identity. Root `onExitCommand` toggles View/Edit only when the dashboard root is visible and no modal is covering it; Done always returns to View.
  - **Persistence boundary**: Changing modes touches only ephemeral view state. Saved configuration, deployment sources, named layouts, and auth/session state are not rewritten by View → Edit → Settings → Back/Done cycles.

## 2. Automated Coverage

- **Core regression tests**: `Tests/DashboardCoreTests/ViewEditModeBoundaryTests.swift` (idle View chrome boundary, settings-owned control absence, Edit controls, setup/VoiceOver entry, modal/background/restore lease release, root exit command, lease writes across a full View → Edit → Settings → Done cycle, and configuration/deployment preservation); plus `DashboardIdleTimerLeaseTests`, `DashboardPresentationRulesTests`, `DashboardViewEditContractTests`.
- **Source guards**: `python3 -m unittest discover -s tools/tests -p 'test_native_swiftui.py'`, `... -p 'test_duo_adaptive_layout.py'`, and `... -p 'test_plist_verifiers.py'`.
- **UI coverage in repo**: `UITests/ViewModeUITests.swift`, `UITests/FlowStateUITests.swift`, `UITests/SessionPersistenceUITests.swift`, `UITests/DashboardCustomizationUITests.swift`, `MobileUITests/DashboardMobileUITests.swift`, `MacUITests/DashboardMacUITests.swift`. These require the matching simulator/device setup and signing described in `docs/testing.md`.

## 3. Remaining Gate Before Closing #6

Issue #6 stays open until the authorized Apple TV operator records fresh evidence against the deployed build:

- Real remote sequence View → Edit → Settings → Back/Done (repeated, including connection-failure recovery and first-run setup) with predictable Back behavior and no data reset.
- Fresh screenshots of View, Edit, and Settings from that same build, kept privately; record only sanitized results here. Track loading stability separately rather than asserting a static screenshot against live data.
- Sustained idle-motion/keep-awake observation on physical Apple TV and verification that leaving View restores the prior idle-timer state.

Owner: Andrew or the authorized Apple operator (signing, distribution, and review actions remain theirs).
