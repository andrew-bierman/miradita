import SwiftUI
#if os(tvOS)
import UIKit
#endif

extension View {
    /// Apply to the dashboard root content inside its NavigationStack, never to
    /// the entire stack or to Settings/detail destinations.
    @ViewBuilder
    func dashboardViewMode(_ mode: Binding<DashboardViewMode>, policy: DashboardViewEditPolicy,
                           openLayout: @escaping () -> Void,
                           openSettings: @escaping () -> Void) -> some View {
        #if os(tvOS)
        modifier(NativeDashboardMode(mode: mode, policy: policy,
                                     openSettings: openSettings, openLayout: openLayout))
        #else
        modifier(StandardDashboardMode(mode: mode, policy: policy, openLayout: openLayout, openSettings: openSettings))
        #endif
    }
}

#if os(tvOS)
/// Prevents system idle interruption only while the configured passive View is active.
/// Restores the app's prior value; never changes Apple TV system preferences.
struct DashboardIdlePolicy: ViewModifier {
    let enabled: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var lease = DashboardIdleTimerLease(
        read: { UIApplication.shared.isIdleTimerDisabled },
        write: { UIApplication.shared.isIdleTimerDisabled = $0 }
    )

    private var active: Bool { enabled && scenePhase == .active }

    func body(content: Content) -> some View {
        content
            .onAppear { lease.update(active: active) }
            .onChange(of: active) { _, value in lease.update(active: value) }
            .onDisappear { lease.update(active: false) }
    }
}

/// Only the passive dashboard is a focus target. Returning unmodified content
/// in Edit keeps native card links in the focus system.
struct PassiveDashboardInteraction: ViewModifier {
    let enabled: Bool
    var move: ((MoveCommandDirection) -> Bool)? = nil
    var pageStatus: String? = nil
    let activate: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .focusable()
                .accessibilityLabel("Dashboard")
                .accessibilityValue(pageStatus ?? "")
                .accessibilityIdentifier("dashboard-passive-surface")
                .accessibilityHint("Press Menu to edit widgets and open Settings")
                .onMoveCommand { direction in
                    if move?(direction) != true { activate() }
                }
                .onTapGesture(perform: activate)
        } else {
            content
        }
    }
}

private struct NativeDashboardMode: ViewModifier {
    @Binding var mode: DashboardViewMode
    let policy: DashboardViewEditPolicy
    let openSettings: () -> Void
    let openLayout: () -> Void

    func body(content: Content) -> some View {
        content
            .toolbar(policy.showsNavigationToolbar ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                if policy.mode == .edit {
                    ToolbarItem(placement: .principal) {
                        Text("Edit mode").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("dashboard-edit-mode")
                    }
                    if policy.exposesLayoutControls {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Arrange", systemImage: "rectangle.grid.2x2", action: openLayout)
                                .accessibilityIdentifier("dashboard-arrange-open")
                                .labelStyle(.iconOnly)
                        }
                    }
                    if policy.exposesSettingsAction {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Settings", systemImage: "gearshape", action: openSettings)
                                .accessibilityIdentifier("dashboard-settings-open")
                                .labelStyle(.iconOnly)
                        }
                    }
                    if policy.exposesDoneAction {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done", systemImage: "checkmark") { mode = policy.modeAfterDone }
                                .accessibilityIdentifier("dashboard-edit-done")
                                // The tvOS navigation bar clips a title beside an icon.
                                .labelStyle(.iconOnly)
                        }
                    }
                } else if let entry = policy.editEntry {
                    ToolbarItem(placement: .primaryAction) {
                        switch entry {
                        case .setUp:
                            Button("Set up", systemImage: "gearshape") {
                                mode = .edit
                                openSettings()
                            }
                            .accessibilityIdentifier("dashboard-edit-open")
                            .accessibilityHint("Show Settings for connections and dashboard layout")
                        case .edit:
                            Button("Edit", systemImage: "slider.horizontal.3") {
                                mode = .edit
                            }
                            .accessibilityIdentifier("dashboard-edit-open")
                            .accessibilityHint("Show dashboard layout and card controls")
                        }
                    }
                }
            }
            .accessibilityAction(named: Text("Edit dashboard")) { mode = .edit }
    }
}
#endif

#if !os(tvOS)
/// Native discoverable baseline for touch and pointer platforms. Settings stays
/// reachable while Edit owns layout and card controls; manual refresh lives in
/// Settings (or the platform pull gesture), never as a View toolbar button.
private struct StandardDashboardMode: ViewModifier {
    @Binding var mode: DashboardViewMode
    let policy: DashboardViewEditPolicy
    let openLayout: () -> Void
    let openSettings: () -> Void

    func body(content: Content) -> some View {
        content
            #if os(iOS) && compiler(>=6.4)
            .modifier(VerticalBarToolbarCompressionModifier())
            #endif
            .toolbar {
                if policy.exposesEditAction {
                    #if os(iOS) && compiler(>=6.4)
                    if #available(iOS 27, *) {
                        ToolbarItemGroup(placement: .primaryAction) {
                            Button("Edit", systemImage: "slider.horizontal.3") { mode = .edit }
                                .accessibilityIdentifier("dashboard-edit-open")
                        }
                        .visibilityPriority(.high)
                        ToolbarItem(placement: .topBarPinnedTrailing) {
                            Button("Settings", systemImage: "gearshape", action: openSettings)
                                .accessibilityIdentifier("dashboard-settings-open")
                        }
                    } else {
                        viewModeStandardItems
                    }
                    #else
                    viewModeStandardItems
                    #endif
                } else {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if policy.exposesLayoutControls {
                            Button("Arrange", systemImage: "rectangle.grid.2x2", action: openLayout)
                                .accessibilityIdentifier("dashboard-arrange-open")
                        }
                        if policy.exposesSettingsAction {
                            Button("Settings", systemImage: "gearshape", action: openSettings)
                                .accessibilityIdentifier("dashboard-settings-open")
                        }
                    }
                    if policy.exposesDoneAction {
                        #if os(iOS) && compiler(>=6.4)
                        if #available(iOS 27, *) {
                            ToolbarItem(placement: .confirmationAction) {
                                editDoneButton
                            }
                            .visibilityPriority(.high)
                        } else {
                            ToolbarItem(placement: .confirmationAction) {
                                editDoneButton
                            }
                        }
                        #else
                        ToolbarItem(placement: .confirmationAction) {
                            editDoneButton
                        }
                        #endif
                    }
                }
            }
    }

    @ToolbarContentBuilder private var viewModeStandardItems: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Edit", systemImage: "slider.horizontal.3") { mode = .edit }
                .accessibilityIdentifier("dashboard-edit-open")
            Button("Settings", systemImage: "gearshape", action: openSettings)
                .accessibilityIdentifier("dashboard-settings-open")
        }
    }

    private var editDoneButton: some View {
        Button("Done", systemImage: "checkmark") { mode = policy.modeAfterDone }
            .bold()
            .accessibilityIdentifier("dashboard-edit-done")
    }
}

#if os(iOS) && compiler(>=6.4)
/// Keeps Dashboard's Edit and Settings actions visible longer before
/// compressing into overflow when sharing a vertical bar with the tab bar.
private struct VerticalBarToolbarCompressionModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.toolbarVerticalCompressionBehavior(.prefersToolbarItems)
        } else {
            content
        }
    }
}
#endif
#endif
