import SwiftUI

enum DashboardSettingsRoute: String, Hashable {
    case connection, layout, layouts, sources, fields, metrics, syncHistory, advanced, demo, about
    #if DEBUG
    case developer
    #endif
}

/// Navigation only. The dashboard retains ownership of configuration, sessions and editors.
struct DashboardSettingsView<Destination: View>: View {
    typealias Route = DashboardSettingsRoute

    let policy: CapabilityPolicy
    let connectionSummary: String
    let canForgetSession: Bool
    let connectionBusy: Bool
    let isRefreshing: Bool
    let lastHostRefresh: Date?
    let refresh: () -> Void
    let disconnect: () -> Void
    let selectScenario: ((DemoScenario) -> Void)?
    @ViewBuilder let destination: (Route) -> Destination
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var confirmDisconnect = false
    #if os(macOS)
    @AppStorage(MiraditaMenuBar.preferenceKey) private var showsMenuBarExtra = true
    #endif
    @State private var selectedRoute: Route?

    var body: some View {
        #if os(iOS)
        // Regular width (iPhone Duo inner display, iPad) uses a split view so
        // settings stay beside the detail column; compact iPhone uses a stack
        // so native back/dismiss pops destinations cleanly without dismissing
        // the sheet or leaving the detail placeholder on top.
        if horizontalSizeClass == .regular {
            NavigationSplitView {
                settingsList
                    .navigationSplitViewColumnWidth(min: 260, ideal: 300)
            } detail: {
                if let selectedRoute {
                    destination(selectedRoute)
                        .environment(\.settingsDetailDismiss) {
                            self.selectedRoute = nil
                        }
                } else {
                    ContentUnavailableView(
                        "Settings",
                        systemImage: "gearshape",
                        description: Text("Choose a setting to configure the dashboard.")
                    )
                    .navigationTitle("Settings")
                }
            }
        } else {
            NavigationStack(path: compactPath) {
                settingsList
                    .navigationDestination(for: Route.self) {
                        destination($0)
                            .environment(\.settingsDetailDismiss, nil)
                    }
            }
        }
        #else
        NavigationStack {
            settingsList
                .navigationDestination(for: Route.self) { destination($0) }
        }
        #endif
    }

    private var compactPath: Binding<[Route]> {
        Binding(
            get: { selectedRoute.map { [$0] } ?? [] },
            set: { selectedRoute = $0.last }
        )
    }

    /// On regular-width iOS the split view turns list rows into sidebar
    /// selection; compact iPhone and other platforms keep stack navigation.
    private var splitSelection: Binding<Route?>? {
        #if os(iOS)
        return horizontalSizeClass == .regular ? $selectedRoute : nil
        #else
        return nil
        #endif
    }

    private var settingsList: some View {
        List(selection: splitSelection) {
            Section("Dashboard") {
                Button("Refresh now", systemImage: "arrow.clockwise") {
                    if !isRefreshing { refresh() }
                }
                .accessibilityValue(isRefreshing ? "Refreshing" : "Ready")
                .accessibilityIdentifier("settings-refresh")
                if let lastHostRefresh {
                    Text("Computers last refreshed: \(lastHostRefresh.formatted(date: .omitted, time: .standard))")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityValue(String(lastHostRefresh.timeIntervalSince1970))
                        .accessibilityIdentifier("settings-host-refresh-completed")
                }
            }
            Section("Connections") {
                if policy.allows(.beszel) {
                    entry("Beszel sign-in", detail: connectionSummary,
                          icon: "desktopcomputer", route: .connection)
                    if canForgetSession {
                        Button("Disconnect and forget", role: .destructive) {
                            if !connectionBusy { confirmDisconnect = true }
                        }
                        .accessibilityValue(connectionBusy ? "Working" : "Ready")
                        .accessibilityIdentifier("settings-disconnect")
                    }
                }
                if policy.allows(.homepage) {
                    entry("Homepage sources", detail: "Endpoints and source connections",
                          icon: "network", route: .sources)
                    entry("Source & card fields", detail: "Inspect available values and choose card fields",
                          icon: "list.bullet.rectangle", route: .fields)
                }
            }
            Section("Appearance & layout") {
                if policy.allows(.beszel) {
                    entry("Visible computer metrics", detail: "Choose computer detail groups and card density",
                          icon: "chart.bar", route: .metrics)
                }
                entry("Saved layouts", detail: "Switch, duplicate and manage dashboards",
                      icon: "rectangle.stack", route: .layouts)
                entry("Edit current layout", detail: "Move, resize and customize widgets",
                      icon: "rectangle.grid.2x2", route: .layout)
            }
            if policy.allows(.healthyDemo) {
                Section("Explore") {
                    entry("Try the demo", detail: "Synthetic data; your live dashboard stays saved",
                          icon: "play.rectangle", route: .demo)
                }
            }
            if policy.allows(.iCloudSync) {
                Section("iCloud") {
                    entry("Version History & Sync", detail: "Share dashboards between your devices and restore earlier versions",
                          icon: "icloud.and.arrow.up", route: .syncHistory)
                }
            }
            #if os(macOS)
            Section("Menu bar") {
                Toggle("Show in menu bar", isOn: $showsMenuBarExtra)
                    .accessibilityIdentifier("settings-menubar")
            }
            #endif
            Section("Advanced") {
                entry("Import & configuration", detail: "Preview a board before replacing your layout",
                      icon: "square.and.arrow.down", route: .advanced)
                entry("About & privacy", detail: "How your data and connections are handled",
                      icon: "info.circle", route: .about)
            }
            #if DEBUG
            if policy.allows(.scenarioGallery) {
                Section("Developer testing") {
                    #if os(iOS) && targetEnvironment(simulator)
                    if let selectScenario {
                        NavigationLink("Demo scene") {
                            List(DemoScenario.allCases) { scene in
                                Button(scene.rawValue) { selectScenario(scene) }
                            }
                            .navigationTitle("Demo scene")
                        }
                        .accessibilityIdentifier("settings-demo-scene")
                    }
                    #endif
                    entry("Scenarios & widget patterns", detail: "Isolated synthetic states",
                          icon: "hammer", route: .developer)
                }
            }
            #endif
        }
        .accessibilityIdentifier("dashboard-settings")
        #if os(tvOS)
        .frame(maxWidth: 1200)
        .frame(maxWidth: .infinity)
        #endif
        .foregroundStyle(.primary)
        .editorTitle(String(localized: "Settings"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button { dismiss() } label: { EditorBarLabel("Done", systemImage: "checkmark") }
                    .editorBarButton(colorScheme)
                    .accessibilityIdentifier("settings-close")
            }
        }
        .alert("Disconnect and forget Beszel?", isPresented: $confirmDisconnect) {
            Button("Disconnect and forget", role: .destructive) {
                if !connectionBusy { disconnect() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Remove the saved sign-in from this device. Your dashboard layout and Homepage sources stay saved.")
        }
    }

    private func entry(_ title: LocalizedStringKey, detail: String,
                       icon: String, route: Route) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 14) {
                #if os(tvOS)
                Image(systemName: icon).frame(width: 34)
                #else
                SettingsIconBadge(systemImage: icon, tint: routeTint(route))
                #endif
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 6)
        }.accessibilityIdentifier("settings-\(route.rawValue)")
    }

    #if !os(tvOS)
    private func routeTint(_ route: Route) -> Color {
        switch route {
        case .connection: .blue
        case .sources: .teal
        case .fields: .cyan
        case .metrics: .green
        case .layouts: .indigo
        case .layout: .purple
        case .syncHistory: .blue
        case .demo: .orange
        case .advanced: .gray
        case .about: .secondary
        #if DEBUG
        case .developer: .pink
        #endif
        }
    }
    #endif
}


/// Label for bar and editor buttons. tvOS keeps titles only so full words fit the bar and
/// retain the foreground set by `editorBarButton`. iOS includes an SF Symbol so actions remain
/// eligible for adaptive vertical bars (iOS 27.1+) while keeping titles for accessibility and
/// overflow; macOS keeps concise text buttons in sheets.
struct EditorBarLabel: View {
    let title: LocalizedStringKey
    let systemImage: String?
    init(_ title: LocalizedStringKey, systemImage: String? = nil) {
        self.title = title
        self.systemImage = systemImage
    }
    var body: some View {
        #if os(tvOS)
        Label(title, systemImage: systemImage ?? "circle").labelStyle(.titleOnly)
        #elseif os(iOS)
        if let systemImage {
            Label(title, systemImage: systemImage)
        } else {
            Text(title)
        }
        #else
        Text(title)
        #endif
    }
}

/// TV editors need a full screen for remote navigation. Touch/pointer platforms
/// retain their native sheet adaptation; stores and navigation remain caller-owned.
extension View {
    /// Native navigation title for editors. tvOS renders its navigation title without an
    /// explicit foreground over opaque editors, so the same bar's principal item supplies it.
    @ViewBuilder func editorTitle(_ title: String) -> some View {
        #if os(tvOS)
        // The tvOS bar is transparent, so scrolled content must stop at its lower edge.
        clipShape(BelowNavigationBar())
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).font(.title2.weight(.semibold)).foregroundStyle(.primary)
                        .lineLimit(1).accessibilityAddTraits(.isHeader)
                }
            }
        #else
        navigationTitle(title)
        #endif
    }
    /// tvOS bar buttons keep light text over an opaque light editor, which makes them unreadable.
    /// Pass the editor's own color scheme: the bar's environment does not follow it.
    @ViewBuilder func editorBarButton(_ colorScheme: ColorScheme) -> some View {
        #if os(tvOS)
        // Full words fit the bar only without their icons.
        if colorScheme == .light {
            labelStyle(.titleOnly).fixedSize().foregroundStyle(.black)
        } else {
            labelStyle(.titleOnly).fixedSize()
        }
        #else
        self
        #endif
    }
    @ViewBuilder func editorPresentation<Editor: View>(isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Editor) -> some View {
        #if os(tvOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) {
            content()
                .environment(\.settingsDetailDismiss, nil)
                .modifier(TVEditorBackground())
        }
        #elseif os(macOS)
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            content()
                .environment(\.settingsDetailDismiss, nil)
                // The one width for every Mac sheet, within the 720pt minimum window. Screens pushed
                // inside must not ask for more: a wider child is clipped on both sides.
                .frame(minWidth: 640, idealWidth: 660, minHeight: 540, idealHeight: 640)
        }
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            content()
                .environment(\.settingsDetailDismiss, nil)
        }
        #endif
    }
}

private struct SettingsDetailDismissKey: EnvironmentKey {
    static let defaultValue: (@MainActor @Sendable () -> Void)? = nil
}

extension EnvironmentValues {
    /// Clears the active Settings detail selection inside `NavigationSplitView`,
    /// leaving standalone sheet presentations on their own `dismiss` action.
    var settingsDetailDismiss: (@MainActor @Sendable () -> Void)? {
        get { self[SettingsDetailDismissKey.self] }
        set { self[SettingsDetailDismissKey.self] = newValue }
    }
}

#if os(tvOS)
/// Clips only the top edge, leaving room for focus effects at the sides and bottom.
private struct BelowNavigationBar: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX - 200, y: rect.minY, width: rect.width + 400, height: rect.height + 200))
    }
}

/// tvOS List/navigation surfaces are transparent even in a full-screen cover.
private struct TVEditorBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background { Rectangle().fill(.background).ignoresSafeArea() }
            #if DEBUG
            .preferredColorScheme(MiraditaApp.screenshotAppearance)
            #endif

    }
}
#endif
