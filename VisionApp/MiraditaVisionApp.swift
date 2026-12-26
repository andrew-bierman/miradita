import SwiftUI

@main
struct MiraditaVisionApp: App {
    var body: some Scene {
        WindowGroup {
            VisionDashboard().frame(minWidth: 600, minHeight: 450)
        }
        .defaultSize(width: 1_000, height: 700)
        .windowResizability(.contentMinSize)
    }
}

private struct VisionDashboard: View {
    @State private var store = DashboardStore()
    @State private var scenario: DemoScenario = .healthy
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Sample computers").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text("Demo data • Live account setup is not available in this visionOS preview.")
                        .foregroundStyle(.secondary)
                    if store.loading { ProgressView("Loading samples") }
                    if store.error != nil {
                        ContentUnavailableView("Simulated connection error", systemImage: "wifi.exclamationmark", description: Text("Choose Healthy in Demo scenes to recover."))
                    } else if store.hosts.isEmpty && !store.loading {
                        ContentUnavailableView("No sample hosts", systemImage: "desktopcomputer", description: Text("Choose another demo scene to view host metrics."))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 520 : 280), alignment: .top)], spacing: 20) {
                        ForEach(store.hosts) { host in
                            NavigationLink {
                                VisionHostDetail(store: store, hostID: host.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 12) {
                                    Label(host.name, systemImage: "desktopcomputer").font(.title2.bold())
                                    Label(host.state == .up ? host.state.title() : "\(host.state.title()) • \(String(localized: "Last known values"))", systemImage: host.state.systemImage)
                                    if host.isStale(at: Date()) { Text("Stale sample") }
                                    LabeledContent("CPU", value: MetricFormatting.value(host.cpu, unit: .percent))
                                    LabeledContent("Memory", value: MetricFormatting.value(host.memory, unit: .percent))
                                    LabeledContent("Storage", value: MetricFormatting.value(host.disk, unit: .percent))
                                    LabeledContent("Network", value: MetricFormatting.network(host.bytesPerSecond))
                                    if let date = host.sampledAt {
                                        Text("Sampled \(MetricFormatting.timestamp(date))").font(.caption)
                                    }
                                    Label("View metrics and history", systemImage: "chevron.right").font(.callout)
                                }
                                .padding(24).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("vision-host-\(host.id)")
                        }
                    }
                }.padding(32)
            }
            .navigationTitle(AppIdentity.displayName)
            .toolbar {
                ToolbarItem {
                    Menu("Demo scenes", systemImage: "slider.horizontal.3") {
                        Picker("Scene", selection: $scenario) {
                            ForEach(DemoScenario.allCases) { item in Text(item.rawValue).tag(item) }
                        }
                    }
                }
                ToolbarItem {
                    Button("Refresh samples", systemImage: "arrow.clockwise") { Task { await reload() } }.disabled(store.loading)
                }
            }
            .task(id: scenePhase) { if scenePhase == .active { await reload() } }
            .task(id: scenario) { await reload() }
        }
    }
    private func reload() async {
        store.use(FixtureProvider(scenario: scenario, now: Date()), demo: true)
        await store.refresh()
    }
}

private struct VisionHostDetail: View {
    let store: DashboardStore
    let hostID: String
    var body: some View {
        if let host = store.hosts.first(where: { $0.id == hostID }) {
            HostMetricsDetail(host: host, isDemo: true, interrupted: store.error != nil)
        } else {
            ContentUnavailableView("Host unavailable", systemImage: "desktopcomputer", description: Text("Return to the dashboard and choose another sample host."))
        }
    }
}
