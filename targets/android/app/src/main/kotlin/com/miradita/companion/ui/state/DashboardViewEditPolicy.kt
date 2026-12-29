package com.miradita.companion.ui.state

/** Shown on every dashboard while the app has no live data source. */
const val SAMPLE_DATA_NOTICE = "Synthetic example data. Not connected to any server."

enum class DashboardViewMode {
    VIEW,
    EDIT,
}

enum class DashboardSettingsOwnedControl(val title: String) {
    MANUAL_REFRESH("Refresh"),
    DISCONNECT_OR_FORGET("Disconnect"),
    PRIVACY_POLICY("Privacy policy"),
    SETUP_INSTRUCTIONS("Setup instructions"),
    SOURCE_INVENTORY("Sources"),
    SOURCES_CONFIGURED_COPY("Sources configured"),
}

enum class DashboardEditEntry {
    EDIT,
    SET_UP,
}

/**
 * Pure policy for the dashboard View/Edit boundary, matching Miradita's Swift
 * `DashboardViewEditPolicy`. Compose chrome, focus mode, idle-sleep prevention,
 * and configuration notices derive from this single value.
 */
data class DashboardViewEditPolicy(
    val mode: DashboardViewMode = DashboardViewMode.VIEW,
    val needsSetup: Boolean = false,
    val accessibilityEnabled: Boolean = false,
    val dashboardVisible: Boolean = true,
    val sceneActive: Boolean = true,
    val modalPresented: Boolean = false,
    val restoringSession: Boolean = false,
) {
    val isConfiguredIdleView: Boolean
        get() = mode == DashboardViewMode.VIEW &&
            !needsSetup &&
            !accessibilityEnabled &&
            !modalPresented &&
            !restoringSession

    val editEntry: DashboardEditEntry?
        get() {
            if (mode != DashboardViewMode.VIEW || (!needsSetup && !accessibilityEnabled)) {
                return null
            }
            return if (needsSetup) DashboardEditEntry.SET_UP else DashboardEditEntry.EDIT
        }

    val showsNavigationToolbar: Boolean
        get() = mode == DashboardViewMode.EDIT || editEntry != null

    val showsPassiveSurface: Boolean
        get() = mode == DashboardViewMode.VIEW && !needsSetup && !accessibilityEnabled

    val preventsIdleSleep: Boolean
        get() = isConfiguredIdleView && dashboardVisible && sceneActive

    val cardsInteractive: Boolean
        get() = mode == DashboardViewMode.EDIT || accessibilityEnabled

    val exposesEditAction: Boolean
        get() = mode == DashboardViewMode.VIEW

    val exposesLayoutControls: Boolean
        get() = mode == DashboardViewMode.EDIT

    val exposesSettingsAction: Boolean
        get() = true

    val exposesDoneAction: Boolean
        get() = mode == DashboardViewMode.EDIT

    val showsConfigurationNotices: Boolean
        get() = mode == DashboardViewMode.EDIT

    val handlesRootExitCommand: Boolean
        get() = dashboardVisible && !modalPresented

    val toggledOnExit: DashboardViewMode
        get() = if (mode == DashboardViewMode.VIEW) DashboardViewMode.EDIT else DashboardViewMode.VIEW

    val modeAfterDone: DashboardViewMode
        get() = DashboardViewMode.VIEW

    val settingsOwnedControlsExposedInDashboard: List<DashboardSettingsOwnedControl>
        get() = emptyList()

    fun exposes(control: DashboardSettingsOwnedControl): Boolean =
        settingsOwnedControlsExposedInDashboard.contains(control)
}
