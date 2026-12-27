import SwiftUI
#if os(tvOS)
import UIKit
#endif

/// Ephemeral interaction state: each launch starts in .view.
enum DashboardViewMode: Equatable {
    case view
    case edit
}

extension View {
    /// Apply to the dashboard root content inside its NavigationStack, never to
    /// the entire stack or to Settings/detail destinations.
    @ViewBuilder
    func dashboardViewMode(_ mode: Binding<DashboardViewMode>, needsSetup: Bool, openLayout: @escaping () -> Void,
                           refresh: @escaping () -> Void = {},
                           openSettings: @escaping () -> Void) -> some View {
        #if os(tvOS)
        modifier(NativeDashboardMode(mode: mode, needsSetup: needsSetup,
                                     openSettings: openSettings, openLayout: openLayout))
        #else
        modifier(StandardDashboardMode(mode: mode, openLayout: openLayout, refresh: refresh, openSettings: openSettings))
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
    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content.focusable()
                .accessibilityLabel("Dashboard")
                .accessibilityValue(pageStatus ?? "")
                .accessibilityIdentifier("dashboard-passive-surface")
                .accessibilityHint("Press Menu to edit widgets and open Settings")
                .onMoveCommand { direction in if move?(direction) != true { activate() } }
                .onTapGesture(perform: activate)
        } else {
            content
        }
    }
}
private struct NativeDashboardMode: ViewModifier {
    @Binding var mode: DashboardViewMode
    let needsSetup: Bool
    let openSettings: () -> Void
    let openLayout: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    private var showsToolbar: Bool { mode == .edit || needsSetup || voiceOverEnabled }

    func body(content: Content) -> some View {
        content
            .toolbar(showsToolbar ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                if mode == .edit {
                    ToolbarItem(placement: .principal) {
                        Text("Edit mode").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("dashboard-edit-mode")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Arrange", action: openLayout)
                            .accessibilityIdentifier("dashboard-arrange-open")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button(action: openSettings) {
                            Image(systemName: "gearshape")
                        }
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
/// A native discoverable baseline for touch and pointer platforms. Direct Settings
/// and Refresh actions sit cleanly in the toolbar, with Edit unlocking layout controls.
private struct StandardDashboardMode: ViewModifier {
    @Binding var mode: DashboardViewMode
    let openLayout: () -> Void
    let refresh: () -> Void
    let openSettings: () -> Void
    func body(content: Content) -> some View {
        content
            #if os(iOS) && compiler(>=6.4)
            .modifier(VerticalBarToolbarCompressionModifier())
            #endif
            .toolbar {
                if mode == .view {
                    #if os(iOS) && compiler(>=6.4)
                    if #available(iOS 27, *) {
                        ToolbarItemGroup(placement: .primaryAction) {
                            Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                                .accessibilityIdentifier("dashboard-refresh")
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
                        Button("Arrange", systemImage: "rectangle.grid.2x2", action: openLayout)
                            .accessibilityIdentifier("dashboard-arrange-open")
                        Button("Settings", systemImage: "gearshape", action: openSettings)
                            .accessibilityIdentifier("dashboard-settings-open")
                    }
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

    @ToolbarContentBuilder private var viewModeStandardItems: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                .accessibilityIdentifier("dashboard-refresh")
            Button("Edit", systemImage: "slider.horizontal.3") { mode = .edit }
                .accessibilityIdentifier("dashboard-edit-open")
            Button("Settings", systemImage: "gearshape", action: openSettings)
                .accessibilityIdentifier("dashboard-settings-open")
        }
    }

    private var editDoneButton: some View {
        Button { mode = .view } label: { EditorBarLabel("Done", systemImage: "checkmark") }
            .bold()
            .accessibilityIdentifier("dashboard-edit-done")
    }
}

#if os(iOS) && compiler(>=6.4)
/// Keeps Dashboard's Refresh, Edit, and Settings actions visible longer before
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
