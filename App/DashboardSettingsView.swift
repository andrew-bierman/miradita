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
    @State private var confirmDisconnect = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                #if os(tvOS)
                HStack {
                    Text("Settings").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }.accessibilityIdentifier("settings-close")
                }
                .padding(.horizontal, 80).padding(.vertical, 24)
                .background(.background)
                #endif
                List {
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
                    Section("iCloud") {
                        entry("Version History & Sync", detail: "iCloud snapshots, restore, and Keychain sync",
                              icon: "icloud.and.arrow.up", route: .syncHistory)
                    }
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
            }
            #if os(tvOS)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
            #endif
            .foregroundStyle(.primary)
            #if os(tvOS)
            .navigationTitle("Settings")
            .toolbar(.hidden, for: .navigationBar)
            #else
            .editorTitle(String(localized: "Settings"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("settings-close")
                }
            }
            #endif
            .navigationDestination(for: Route.self) { destination($0) }
            .alert("Disconnect and forget Beszel?", isPresented: $confirmDisconnect) {
                Button("Disconnect and forget", role: .destructive) {
                    if !connectionBusy { disconnect() }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Remove the saved sign-in from this device. Your dashboard layout and Homepage sources stay saved.")
            }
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


/// TV editors need a full screen for remote navigation. Touch/pointer platforms
/// retain their native sheet adaptation; stores and navigation remain caller-owned.
extension View {
    /// Native TV navigation titles need an explicit semantic foreground over opaque editors.
    @ViewBuilder func editorTitle(_ title: String) -> some View {
        #if os(tvOS)
        navigationTitle(title)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                Text(title).font(.title2.weight(.semibold)).foregroundStyle(.primary)
                    .lineLimit(1).accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                    .background(.background)
            }
        #else
        navigationTitle(title)
        #endif
    }
    @ViewBuilder func editorPresentation<Editor: View>(isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Editor) -> some View {
        #if os(tvOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) {
            content().modifier(TVEditorBackground())
        }
        #elseif os(macOS)
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            content().frame(minWidth: 520, idealWidth: 580, minHeight: 540, idealHeight: 640)
        }
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #endif
    }
}

#if os(tvOS)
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
