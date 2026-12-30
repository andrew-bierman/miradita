import SwiftUI

@main
struct MiraditaWatchApp: App {
    var body: some Scene { WindowGroup { WatchDashboard() } }
}

private struct WatchDashboard: View {
    @State private var store = DashboardStore()
    @State private var scenario: DemoScenario = .healthy
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let now = Date()
        let fleetSummary = WatchSnapshotSummary.project(hosts: store.hosts, now: now)
        let summariesByID = Dictionary(fleetSummary.prioritizedHosts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        NavigationStack {
            List {
                Section {
                    Text("Sample data only").font(.headline)
                    Text("Live account setup is not available on Watch yet.").font(.caption)
                    if !store.hosts.isEmpty {
                        HStack {
                            Label(fleetSummary.headline, systemImage: fleetSummary.overallTone.systemImage)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(toneColor(fleetSummary.overallTone))
                            Spacer(minLength: 4)
                            Text(fleetSummary.availabilityGauge.formattedValue)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("watch-fleet-summary")
                    }
                }
                if store.loading { ProgressView("Loading samples") }
                if store.error != nil {
                    Label("Simulated connection error", systemImage: "wifi.exclamationmark")
                    Text("Choose Healthy in Demo scenes to recover.").font(.caption)
                }
                ForEach(store.hosts) { host in
                    let hostSummary = summariesByID[host.id]
                    NavigationLink {
                        WatchHostDetailView(store: store, hostID: host.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(host.name).font(.headline)
                                Spacer(minLength: 4)
                                if let gauge = hostSummary?.complicationGauge {
                                    Text(gauge.formattedValue)
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(toneColor(gauge.tone))
                                }
                            }
                            Label(
                                host.state == .up
                                    ? host.state.title()
                                    : "\(host.state.title()) • \(String(localized: "Last known values"))",
                                systemImage: host.state.systemImage
                            )
                            Text("CPU \(MetricFormatting.percent(host.cpu)) • RAM \(MetricFormatting.percent(host.memory))")
                                .font(.caption)
                            if host.isStale(at: now) { Text("Stale sample").font(.caption) }
                        }
                    }
                    .accessibilityIdentifier("watch-host-\(host.id)")
                }
                if !store.loading && store.hosts.isEmpty && store.error == nil {
                    Text("No hosts in this demo scene")
                }
                Section {
                    Button("Refresh samples", systemImage: "arrow.clockwise") { Task { await reload() } }
                        .disabled(store.loading)
                    Picker("Demo scenes", selection: $scenario) {
                        ForEach(DemoScenario.allCases) { item in Text(item.rawValue).tag(item) }
                    }
                    .pickerStyle(.navigationLink)
                    .accessibilityIdentifier("Demo scenes")
                }
            }
            .navigationTitle(AppIdentity.displayName)
            .task(id: scenePhase) { if scenePhase == .active { await reload() } }
            .task(id: scenario) { await reload() }
        }
    }

    private func toneColor(_ tone: WatchHealthTone) -> Color {
        switch tone {
        case .healthy: .green
        case .warning: .orange
        case .critical: .red
        case .unknown: .secondary
        }
    }

    private func reload() async {
        store.use(FixtureProvider(scenario: scenario, now: Date()), demo: true)
        await store.refresh()
    }
}
