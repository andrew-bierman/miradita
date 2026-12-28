# tvOS E2E Flow & State Matrix

Owner issue: [#10](https://github.com/andrew-bierman/miradita/issues/10) (related: [#19](https://github.com/andrew-bierman/miradita/issues/19) release tracker).

## 1. Automated Simulator Gate (`scripts/e2e` + `UITests/MiraditaCloud.xctestplan`)

All 14 `MiraditaCloud.xctestplan` smoke cases run on disposable tvOS simulators (`SOURCE_FIELDS_DISPOSABLE_SIMULATOR=1`):

- `ViewModeUITests/testAttentionStripIsPassiveInViewAndOpensItsComputerInEdit()`
- `ViewModeUITests/testCandidateLightDarkAccessibilityAndSettings()`
- `ViewModeUITests/testContentOnlyViewSettingsAndDone()`
- `ViewModeUITests/testDraftCancelPreservesSavedBoard()`
- `ViewModeUITests/testEmptyDashboardSetupRemainsDiscoverable()`
- `ViewModeUITests/testLayoutEditorAndAppearanceUseNativeTitlesAndReachableToolbar()`
- `ViewModeUITests/testLegacyHostRemoteDetailFromNeutralView()`
- `ViewModeUITests/testNativeEditPersistsUntilExplicitExit()`
- `ViewModeUITests/testNativeSourceFormClosesWithoutSaving()`
- `ViewModeUITests/testRelaunchStartsInViewAndKeepsSavedBoard()`
- `ViewModeUITests/testSettingsFormsUseNativeTitlesAndReachInlineClose()`
- `ViewModeUITests/testSizedWidgetsNeutralViewArrangeAndRelaunch()`
- `ViewModeUITests/testStandardViewBalancesFullRowMargins()`
- `ViewModeUITests/testViewUsesSafeTopAndKeepsOverflowScrollable()`

## 2. Extended Real-User & Provider Journeys (`UITests/*.swift`)

| Domain | Suite | Simulator / Physical Status |
| --- | --- | --- |
| Clean install & Demo walkthrough | `CleanReleaseDemoUITests`, `PhysicalReviewerDemoUITests` | **Passed** on simulator (`83.91s`) and physical TV (`218.53s` at `b73e023`). |
| Auth, Keychain restore, forget/re-login | `SessionPersistenceUITests`, `SourceAuthorizationUITests` | **Passed** on simulator & public Beszel/Homepage runs; physical forget/re-login & DNS/IP variants remain open. |
| Customization, ownership & source fields | `DashboardCustomizationUITests`, `DashboardOwnershipUITests`, `SourceFieldsUITests` | **Passed** on simulator; physical small-group Edit layout & live Homepage parity remain open. |
| Loading, offline/error & recovery | `FlowStateUITests` | **Passed** on simulator (`38.64s`); genuine physical network/wake & 15-min soak remain open. |
| Kitchen Sink | `KitchenSinkUITests` | **Passed** on simulator; physical capture remains open. |
