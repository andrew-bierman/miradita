import SwiftUI
import Charts

/// Detailed host view for Apple Watch with Smart Stack capacity gauges and single-pass history summary.
struct WatchHostDetailView: View {
    let store: DashboardStore
    let hostID: String

    private var host: HostSnapshot? {
        store.hosts.first(where: { $0.id == hostID })
    }

    var body: some View {
        List {
            if let host {
                let now = Date()
                let summary = WatchSnapshotSummary.project(hosts: [host], now: now, maxSmartStackCards: 1)
                let hostSummary = summary.hostSummary(for: host.id)

                Section("Sample data") {
                    Label(
                        host.state == .up
                            ? host.state.title()
                            : "\(host.state.title()) • \(String(localized: "Last known values"))",
                        systemImage: host.state.systemImage
                    )
                    if host.isStale(at: now) { Text("Stale sample") }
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

                if let hostSummary {
                    Section("Capacity gauges") {
                        gaugeRow(label: "CPU", percent: hostSummary.cpu)
                        gaugeRow(label: "RAM", percent: hostSummary.memory)
                        gaugeRow(label: "Disk", percent: hostSummary.disk)
                    }
                }

                Section("CPU history • Sample data") {
                    let points = MetricSeries.oneMinutePoints(from: host.history, value: { $0.cpu })
                    Chart(points) { point in
                        LineMark(
                            x: .value("Time", point.date),
                            y: .value("CPU percent", point.value),
                            series: .value("Segment", point.segment)
                        )
                    }
                    .chartYScale(domain: 0...100)
                    .frame(height: 100)
                    .accessibilityLabel("CPU history, \(points.count) reported samples")
                    if let seriesSummary = MetricSeries.summary(of: points) {
                        Text("Range \(MetricFormatting.percent(seriesSummary.minimum)) to \(MetricFormatting.percent(seriesSummary.maximum))")
                            .font(.caption)
                        Text("Peak \(MetricFormatting.percent(seriesSummary.peak.value)) • Avg \(MetricFormatting.percent(seriesSummary.average))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                ContentUnavailableView(
                    "Host unavailable",
                    systemImage: "desktopcomputer",
                    description: Text("Go back to choose another host.")
                )
            }
        }
        .navigationTitle(host?.name ?? "Host")
    }

    @ViewBuilder
    private func gaugeRow(label: String, percent: Double?) -> some View {
        let gauge = WatchComplicationGauge.percentage(label: label, percent: percent)
        Gauge(value: gauge.value, in: 0...100) {
            Text(gauge.label)
        } currentValueLabel: {
            Text(gauge.formattedValue).monospacedDigit()
        }
        .gaugeStyle(.accessoryLinearCapacity)
        .tint(toneColor(gauge.tone))
    }

    private func toneColor(_ tone: WatchHealthTone) -> Color {
        switch tone {
        case .healthy: .green
        case .warning: .orange
        case .critical: .red
        case .unknown: .secondary
        }
    }
}
