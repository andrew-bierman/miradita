import SwiftUI

/// Ephemeral interaction state: each launch starts in .view.
enum DashboardViewMode: Equatable {
    case view
    case edit
}

extension View {
    /// Apply to the dashboard root content inside its NavigationStack, never to
    /// the entire stack or to Settings/detail destinations.
    @ViewBuilder
    func dashboardViewMode(_ mode: Binding<DashboardViewMode>, needsSetup: Bool,
                           openSettings: @escaping () -> Void) -> some View {
        #if os(tvOS)
        modifier(NativeDashboardMode(mode: mode, needsSetup: needsSetup,
                                     openSettings: openSettings))
        #else
        modifier(StandardDashboardMode(mode: mode, openSettings: openSettings))
        #endif
    }
}

#if os(tvOS)
private struct NativeDashboardMode: ViewModifier {
    @Binding var mode: DashboardViewMode
    let needsSetup: Bool
    let openSettings: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    private var showsToolbar: Bool { mode == .edit || needsSetup || voiceOverEnabled }

    func body(content: Content) -> some View {
        content
            .toolbar(showsToolbar ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                if mode == .edit {
                    ToolbarItem(placement: .principal) {
                        Text("Edit mode").accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("dashboard-edit-mode")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: openSettings) { Image(systemName: "gearshape") }
                            .accessibilityLabel("Settings")
                            .accessibilityIdentifier("dashboard-settings-open")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { mode = .view }
                            .accessibilityIdentifier("dashboard-edit-done")
                    }
                } else if needsSetup || voiceOverEnabled {
                    ToolbarItem(placement: .primaryAction) {
                        Button(needsSetup ? "Set up" : "Edit") {
                            mode = .edit
                            if needsSetup { openSettings() }
                        }
                        .accessibilityLabel(needsSetup ? "Set up dashboard" : "Edit")
                        .accessibilityIdentifier("dashboard-edit-open")
                        .accessibilityHint("Show Settings for connections and dashboard layout")
                    }
                }
            }
            .accessibilityAction(named: Text("Edit dashboard")) { mode = .edit }
    }
}
#endif

#if !os(tvOS)
/// A native discoverable baseline for touch and pointer platforms. Dedicated
/// adaptive presentations can refine it without changing dashboard persistence.
private struct StandardDashboardMode: ViewModifier {
    @Binding var mode: DashboardViewMode
    let openSettings: () -> Void
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .primaryAction) {
                if mode == .view {
                    Button("Edit") { mode = .edit }
                        .accessibilityIdentifier("dashboard-edit-open")
                } else {
                    Button("Settings", systemImage: "gearshape", action: openSettings)
                        .accessibilityIdentifier("dashboard-settings-open")
                }
            }
            if mode == .edit {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { mode = .view }
                        .accessibilityIdentifier("dashboard-edit-done")
                }
            }
        }
    }
}
#endif
