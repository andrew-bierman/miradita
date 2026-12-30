import SwiftUI

struct DashboardChartEditor: View {
    let hosts: [HostSnapshot]
    let existing: DashboardConfiguration.Card?
    let save: (DashboardConfiguration.Card) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var hostID = ""
    @State private var seriesID = "cpu"
    @State private var style = HostChartSelection.Style.line
    @State private var size: WidgetSize? = .medium
    @State private var initialized = false
    private var selectedHost: HostSnapshot? { hosts.first { $0.id == hostID } }
    private var choices: [HostMetricChartDescriptor] {
        HostHistoryChartCatalog.series(history: selectedHost?.history ?? [])
    }
    private var canSave: Bool {
        selectedHost != nil && (existing == nil || existing?.binding.source == "beszel")
    }
    var body: some View {
        Form {
            Section("Source") {
                Text("Direct Beszel • loaded one-minute history").font(.caption)
                if hosts.isEmpty { Text("Connect a host before adding a chart.") }
                Picker("Computer", selection: $hostID) {
                    if !hosts.contains(where: { $0.id == hostID }) { Text("Select a computer").tag(hostID) }
                    ForEach(hosts) { Text($0.name).tag($0.id) }
                }
                #if os(tvOS)
                .pickerStyle(.navigationLink)
                #endif
                .accessibilityIdentifier("chart-host")
            }
            Section("Chart") {
                Picker("Metric", selection: $seriesID) {
                    if !choices.contains(where: { $0.id == seriesID }) { Text("Saved metric unavailable").tag(seriesID) }
                    ForEach(choices) { metric in
                        Text(metric.title + " (" + metric.unit + ")").tag(metric.id)
                    }
                }
                #if os(tvOS)
                .pickerStyle(.navigationLink)
                #endif
                .accessibilityIdentifier("chart-metric")
                Picker("Style", selection: $style) {
                    Label("Line", systemImage: "chart.xyaxis.line").tag(HostChartSelection.Style.line)
                    Label("Area", systemImage: "chart.line.uptrend.xyaxis").tag(HostChartSelection.Style.area)
                    Label("Bars", systemImage: "chart.bar.fill").tag(HostChartSelection.Style.bar)
                }
                #if os(tvOS)
                .pickerStyle(.navigationLink)
                #endif
                .accessibilityIdentifier("chart-style")
                Picker("Size", selection: $size) {
                    Text("Original layout").tag(Optional<WidgetSize>.none)
                    Text("Small square").tag(Optional(WidgetSize.small))
                    Text("Medium wide").tag(Optional(WidgetSize.medium))
                    Text("Large square").tag(Optional(WidgetSize.large))
                }
                #if os(tvOS)
                .pickerStyle(.navigationLink)
                #endif
                .accessibilityIdentifier("chart-size")
                if let selectedHost, let descriptor = choices.first(where: { $0.id == seriesID }) {
                    let points = MetricSeries.oneMinutePoints(from: selectedHost.history, value: descriptor.read)
                    if let summary = MetricSeries.summary(of: points) {
                        LabeledContent("Loaded samples") {
                            Text("\(summary.count) · latest \(summary.latest.value.formatted(.number.precision(.fractionLength(0...1)))) \(descriptor.unit)")
                                .monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    } else {
                        Label("No samples reported yet for \(descriptor.title)", systemImage: "chart.xyaxis.line")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("Choices include optional agent metrics. Missing values stay unavailable; no replacement metric is substituted. Longer history ranges are not supported yet.").font(.caption).foregroundStyle(.secondary)
            }
            #if os(tvOS)
            Button(existing == nil ? "Add chart to draft" : "Update chart in draft", action: finish)
                .disabled(!canSave).accessibilityIdentifier("chart-save")
            Button("Cancel") { dismiss() }.accessibilityIdentifier("chart-cancel")
            #endif
        }
        .foregroundStyle(.primary)
        .editorTitle(existing == nil ? String(localized: "Add chart") : String(localized: "Edit chart"))
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) { dismiss() } label: {
                    EditorBarLabel("Cancel", systemImage: "xmark")
                }
                .accessibilityIdentifier("chart-cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: finish) {
                    if existing == nil {
                        EditorBarLabel("Add to draft", systemImage: "checkmark")
                    } else {
                        EditorBarLabel("Update draft", systemImage: "checkmark")
                    }
                }
                    .disabled(!canSave).accessibilityIdentifier("chart-save")
            }
        }
        #endif
        .onAppear {
            guard !initialized else { return }; initialized = true
            size = existing == nil ? .medium : existing?.size
            hostID = existing?.binding.hostId ?? hosts.first?.id ?? ""
            seriesID = existing?.chart?.seriesID ?? "cpu"; style = existing?.chart?.style ?? .line
        }
    }
    private func finish() {
        var card = existing ?? DashboardConfiguration.Card(id: UUID().uuidString, type: "hostChart", binding: .init(source: "beszel"), size: .medium)
        if let oldSelection = card.chart,
           let oldHost = hosts.first(where: { $0.id == card.binding.hostId }),
           card.title == HostHistoryChartCatalog.series(history: oldHost.history).first(where: { $0.id == oldSelection.seriesID })?.title {
            card.title = nil
        }
        card.size = size
        card.binding.hostId = hostID
        card.chart = .init(seriesID: seriesID, style: style)
        save(card); dismiss()
    }
}
