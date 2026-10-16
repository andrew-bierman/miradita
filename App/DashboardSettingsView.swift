import SwiftUI

enum DashboardSettingsRoute: String, Hashable {
    case connection, layout, sources, fields, advanced, demo, about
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
    @ViewBuilder let destination: (Route) -> Destination
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDisconnect = false

    var body: some View {
        NavigationStack {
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
                    entry("Cards & metrics", detail: "Density and visible measurements",
                          icon: "rectangle.grid.2x2", route: .layout)
                }
                if policy.allows(.healthyDemo) {
                    Section("Explore") {
                        entry("Try the demo", detail: "Synthetic data; your live dashboard stays saved",
                              icon: "play.rectangle", route: .demo)
                    }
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
                        entry("Scenarios & widget patterns", detail: "Isolated synthetic states",
                              icon: "hammer", route: .developer)
                    }
                }
                #endif
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("settings-close")
                }
            }
            .navigationDestination(for: Route.self) { destination($0) }
            .accessibilityIdentifier("dashboard-settings")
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
            HStack(spacing: 16) {
                Image(systemName: icon).frame(width: 34)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 8)
        }.accessibilityIdentifier("settings-\(route.rawValue)")
    }
}


/// TV editors need a full screen for remote navigation. Touch/pointer platforms
/// retain their native sheet adaptation; stores and navigation remain caller-owned.
extension View {
    @ViewBuilder func editorPresentation<Editor: View>(isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> Editor) -> some View {
        #if os(tvOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) {
            content().modifier(TVEditorBackground())
        }
        #else
        sheet(isPresented: isPresented, onDismiss: onDismiss, content: content)
        #endif
    }
}

#if os(tvOS)
/// tvOS List/navigation surfaces are transparent even in a full-screen cover.
private struct TVEditorBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    func body(content: Content) -> some View {
        content.background {
            (colorScheme == .dark ? Color.black : Color.white).ignoresSafeArea()
        }
    }
}
#endif
