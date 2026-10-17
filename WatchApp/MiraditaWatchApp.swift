import SwiftUI
import Charts

@main
struct MiraditaWatchApp: App {
    var body: some Scene { WindowGroup { WatchDashboard() } }
}

private struct WatchDashboard: View {
    @State private var store = DashboardStore()
    @State private var scenario: DemoScenario = .healthy
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Sample data only").font(.headline)
                    Text("Live account setup is not available on Watch yet.").font(.caption)
                }
                if store.loading { ProgressView("Loading samples") }
                if store.error != nil {
                    Label("Simulated connection error", systemImage: "wifi.exclamationmark")
                    Text("Choose Healthy in Demo scenes to recover.").font(.caption)
                }
                ForEach(store.hosts) { host in
                    NavigationLink {
                        WatchHostDetail(store: store, hostID: host.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(host.name).font(.headline)
                            Text(host.status == "up" ? "Up" : "Down • Last known values")
                            Text("CPU \(MetricFormatting.percent(host.cpu)) • RAM \(MetricFormatting.percent(host.memory))").font(.caption)
                            if host.isStale(at: Date()) { Text("Stale sample").font(.caption) }
                        }
                    }.accessibilityIdentifier("watch-host-\(host.id)")
                }
                if !store.loading && store.hosts.isEmpty && store.error == nil {
                    Text("No hosts in this demo scene")
                }
                Section {
                    Button("Refresh samples", systemImage: "arrow.clockwise") { Task { await reload() } }
                        .disabled(store.loading)
                    NavigationLink("Demo scenes") {
                        List(DemoScenario.allCases) { item in
                            Button {
                                scenario = item
                                Task { await reload() }
                            } label: {
                                HStack {
                                    Text(item.rawValue)
                                    if scenario == item { Image(systemName: "checkmark") }
                                }
                            }
                        }.navigationTitle("Demo scenes")
                    }
                }
            }
            .navigationTitle(AppIdentity.displayName)
            .task(id: scenePhase) { if scenePhase == .active { await reload() } }
        }
    }
    private func reload() async {
        store.use(FixtureProvider(scenario: scenario, now: Date()), demo: true)
        await store.refresh()
    }
}

private struct WatchHostDetail: View {
    let store: DashboardStore
    let hostID: String
    var body: some View {
        List {
            if let host = store.hosts.first(where: { $0.id == hostID }) {
                Section("Sample data") {
                    Text(host.status == "up" ? "Up" : "Down • Last known values")
                    if host.isStale(at: Date()) { Text("Stale sample") }
                    if let date = host.sampledAt {
                        Text(date, format: .dateTime.hour().minute().second())
                            .accessibilityLabel("Sample time \(MetricFormatting.timestamp(date))")
                    }
                }
                Section("Utilization") {
                    LabeledContent("CPU", value: MetricFormatting.value(host.cpu, unit: .percent))
                    LabeledContent("Memory", value: MetricFormatting.value(host.memory, unit: .percent))
                    LabeledContent("Storage", value: MetricFormatting.value(host.disk, unit: .percent))
                    LabeledContent("Network", value: MetricFormatting.network(host.bytesPerSecond))
                }
                Section("CPU history • Sample data") {
                    let points = MetricSeries.oneMinutePoints(from: host.history, value: { $0.cpu })
                    Chart(points) { point in
                        LineMark(x: .value("Time", point.date), y: .value("CPU percent", point.value), series: .value("Segment", point.segment))
                    }
                    .chartYScale(domain: 0...100)
                    .frame(height: 100)
                    .accessibilityLabel("CPU history, \(points.count) reported samples")
                    if let low = points.map(\.value).min(), let high = points.map(\.value).max() {
                        Text("Range \(MetricFormatting.percent(low)) to \(MetricFormatting.percent(high))").font(.caption)
                    }
                }
            } else {
                Text("Host no longer in this demo scene. Go back to choose another host.")
            }
        }.navigationTitle(store.hosts.first(where: { $0.id == hostID })?.name ?? "Host")
    }
}
