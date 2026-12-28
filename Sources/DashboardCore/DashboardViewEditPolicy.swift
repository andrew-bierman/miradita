import Foundation

/// Ephemeral dashboard interaction mode: each launch starts in `.view`.
public enum DashboardViewMode: String, CaseIterable, Equatable, Sendable {
    case view
    case edit
}

/// Administration controls owned by Settings or connection recovery. None of
/// these belong in the dashboard's View or Edit chrome.
public enum DashboardSettingsOwnedControl: String, CaseIterable, Equatable, Hashable, Sendable {
    case manualRefresh
    case disconnectOrForget
    case privacyPolicy
    case setupInstructions
    case sourceInventory
    case sourcesConfiguredCopy

    public var title: String {
        switch self {
        case .manualRefresh: return "Refresh"
        case .disconnectOrForget: return "Disconnect"
        case .privacyPolicy: return "Privacy policy"
        case .setupInstructions: return "Setup instructions"
        case .sourceInventory: return "Sources"
        case .sourcesConfiguredCopy: return "Sources configured"
        }
    }
}

/// The only View-mode toolbar entry used while setup or VoiceOver needs focusable chrome.
public enum DashboardEditEntry: String, Equatable, Sendable {
    case edit
    case setUp
}

/// Pure policy for the dashboard View/Edit boundary. SwiftUI chrome, idle-timer
/// ownership, focus mode and configuration notices all derive from this value so
/// mode transitions cannot disagree about what is visible or interactive.
public struct DashboardViewEditPolicy: Equatable, Sendable {
    public let mode: DashboardViewMode
    public let needsSetup: Bool
    public let voiceOverEnabled: Bool
    public let dashboardVisible: Bool
    public let sceneActive: Bool
    public let modalPresented: Bool
    public let restoringSession: Bool

    public init(
        mode: DashboardViewMode = .view,
        needsSetup: Bool = false,
        voiceOverEnabled: Bool = false,
        dashboardVisible: Bool = true,
        sceneActive: Bool = true,
        modalPresented: Bool = false,
        restoringSession: Bool = false
    ) {
        self.mode = mode
        self.needsSetup = needsSetup
        self.voiceOverEnabled = voiceOverEnabled
        self.dashboardVisible = dashboardVisible
        self.sceneActive = sceneActive
        self.modalPresented = modalPresented
        self.restoringSession = restoringSession
    }

    /// True only for the healthy, configured, unobstructed all-day View.
    public var isConfiguredIdleView: Bool {
        mode == .view && !needsSetup && !voiceOverEnabled && !modalPresented && !restoringSession
    }

    /// tvOS navigation bar stays hidden in configured passive View and returns
    /// whenever Edit or the setup/accessibility entry needs focusable chrome.
    public var showsNavigationToolbar: Bool {
        mode == .edit || editEntry != nil
    }

    /// Setup or VoiceOver keeps a focusable View-mode entry in the toolbar.
    public var editEntry: DashboardEditEntry? {
        guard mode == .view, needsSetup || voiceOverEnabled else { return nil }
        return needsSetup ? .setUp : .edit
    }

    /// Passive View is the only focus target while idle; Edit uses native card links.
    public var showsPassiveSurface: Bool {
        mode == .view && !needsSetup && !voiceOverEnabled
    }

    /// Idle-sleep prevention is scoped to the active, visible passive View.
    public var preventsIdleSleep: Bool {
        isConfiguredIdleView && dashboardVisible && sceneActive
    }

    /// Cards become native focus targets in Edit or when VoiceOver needs navigation.
    public var cardsInteractive: Bool {
        mode == .edit || voiceOverEnabled
    }

    /// Toolbar entries exposed when platform chrome is visible. Standard touch and
    /// pointer platforms show Edit and Settings in View; tvOS hides the bar in idle View.
    public var exposesEditAction: Bool { mode == .view }
    public var exposesLayoutControls: Bool { mode == .edit }
    public var exposesSettingsAction: Bool { true }
    public var exposesDoneAction: Bool { mode == .edit }

    /// Configuration diagnostics are edit-time guidance, never idle View copy.
    public var showsConfigurationNotices: Bool { mode == .edit }

    /// Root Menu/Back toggles only while the dashboard root is unobstructed.
    public var handlesRootExitCommand: Bool { dashboardVisible && !modalPresented }

    public var toggledOnExit: DashboardViewMode { mode == .view ? .edit : .view }
    public var modeAfterDone: DashboardViewMode { .view }

    /// Settings owns manual refresh, disconnect/forget, privacy, setup and source
    /// inventory copy. Exposing any of them on the dashboard is a regression.
    public var settingsOwnedControlsExposedInDashboard: [DashboardSettingsOwnedControl] { [] }

    public func exposes(_ control: DashboardSettingsOwnedControl) -> Bool {
        settingsOwnedControlsExposedInDashboard.contains(control)
    }
}
