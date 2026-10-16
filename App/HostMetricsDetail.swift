import SwiftUI
import Charts

enum HostMetricSection: String, CaseIterable, Identifiable {
    case cpu, memory, swap, storage, network, interfaces, diskIO, load, temperatures, filesystems, gpu, battery, fans, wifi, system
    var id: String { rawValue }
    var title: String { localizedTitle(locale: .autoupdatingCurrent) }
    func localizedTitle(locale: Locale) -> String {
        switch self {
        case .cpu: String(localized: "CPU detail", locale: locale)
        case .interfaces: String(localized: "Network interfaces", locale: locale)
        case .battery: String(localized: "Battery", locale: locale)
        case .fans: String(localized: "Fans", locale: locale)
        case .wifi: String(localized: "Wi-Fi signal", locale: locale)
        case .memory: String(localized: "Memory", locale: locale)
        case .swap: String(localized: "Swap", locale: locale)
        case .storage: String(localized: "Storage", locale: locale)
        case .network: String(localized: "Network", locale: locale)
        case .diskIO: String(localized: "Disk activity", locale: locale)
        case .load: String(localized: "Load average", locale: locale)
        case .temperatures: String(localized: "Temperatures", locale: locale)
        case .filesystems: String(localized: "Filesystems", locale: locale)
        case .gpu: String(localized: "Graphics", locale: locale)
        case .system: String(localized: "System", locale: locale)
        }
    }
}

/// Optional capabilities stay in the drilldown rather than crowding the home cards.
struct HostMetricsDetail: View {
    let host: HostSnapshot
    var visibleMetricIDs: [String]? = nil
    var isDemo: Bool = true
    var interrupted: Bool = false
    var presentationDate: Date? = nil
    @FocusState private var focusedSection: HostMetricSection?
    @State private var selectedSeries = "cpu"
    @State private var showMetricSelection = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    private var sections: [HostMetricSection] {
        HostMetricSection.allCases.filter { visibleMetricIDs?.contains($0.rawValue) ?? true }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(host.name).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(isDemo ? String(localized: "DEMO DETAILS • Sample data", locale: locale) : String(localized: "BESZEL DETAILS • Live source", locale: locale)).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("detail-data-source")
                Text("Only values reported by this agent are available. Missing capabilities are not zero.").foregroundStyle(.secondary)
                TimelineView(.periodic(from: .now, by: 10)) { context in
                    if interrupted || host.status != "up" || host.isStale(at: presentationDate ?? context.date) {
                        Label("Last known measurements", systemImage: "clock.badge.exclamationmark")
                    }
                }
                if let date = host.history.last?.date {
                    Text("Detailed sample: \(MetricFormatting.timestamp(date, includeDate: true, locale: locale))").font(.caption).foregroundStyle(.secondary)
                } else { Text("Detailed sample time unavailable").foregroundStyle(.secondary) }
                history
                if sections.isEmpty { Text("Detailed sections are hidden. Choose visible metrics in Configure dashboard.").foregroundStyle(.secondary) }
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 14) {
                        Text(section.localizedTitle(locale: locale)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        sectionContent(section)
                    }
                    .padding(24).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    #if os(tvOS)
                    .accessibilityElement(children: .combine)
                    .focusable()
                    .focused($focusedSection, equals: section)
                    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(focusedSection == section ? Color.primary : Color.clear, lineWidth: 4) }
                    #endif
                    .accessibilityIdentifier("metric-section-\(section.rawValue)")
                }
            }.padding(pagePadding)
        }.navigationTitle("Detailed metrics")
        #if os(tvOS)
        .sheet(isPresented: $showMetricSelection) { metricSelection }
        #endif
        .onChange(of: series.map(\.id)) { _, ids in
            if !ids.contains(selectedSeries) { selectedSeries = ids.first ?? "cpu" }
        }
    }
    private var pagePadding: CGFloat {
        #if os(tvOS)
        64
        #else
        24
        #endif
    }
    #if os(tvOS)
    private var metricSelection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Choose history metric").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Button("Close") { showMetricSelection = false }
                    .accessibilityIdentifier("metric-selection-close")
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(series) { metric in
                        Button {
                            selectedSeries = metric.id
                            showMetricSelection = false
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 20) {
                                Text(metric.title).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 20)
                                Text(metric.unit).foregroundStyle(.secondary)
                                if selectedSeries == metric.id { Image(systemName: "checkmark").accessibilityHidden(true) }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                        }
                        .accessibilityAddTraits(selectedSeries == metric.id ? .isSelected : [])
                        .accessibilityIdentifier("metric-option-\(metric.id)")
                    }
                }
            }.padding(64).frame(maxWidth: 1200, alignment: .leading).frame(maxWidth: .infinity)
        }
    }
    #endif

    private var history: some View {
        VStack(alignment: .leading, spacing: 16) {
            let metric = series.first { $0.id == selectedSeries } ?? series[0]
            Text(metric.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("detail-selected-metric")
            #if os(tvOS)
            Button("Choose history metric") { showMetricSelection = true }
                .accessibilityValue(metric.title)
                .accessibilityIdentifier("detail-metric-picker")
            #else
            Picker("History metric", selection: $selectedSeries) {
                ForEach(series) { item in Text(item.title).tag(item.id) }
            }.pickerStyle(.menu).accessibilityIdentifier("detail-metric-picker")
            #endif
            let points = chartPoints(metric)
            if points.isEmpty {
                ContentUnavailableView("No reported history", systemImage: "chart.xyaxis.line", description: Text("The agent has not reported \(metric.title) in the loaded samples."))
            } else {
                Chart(points) { point in
                    LineMark(x: .value("Time", point.date), y: .value(metric.unit, point.value), series: .value("Continuous samples", point.segment))
                    PointMark(x: .value("Time", point.date), y: .value(metric.unit, point.value))
                }
                .chartYAxisLabel(metric.unit)
                .chartYScale(domain: chartDomain(metric, points: points))
                .chartLegend(.hidden)
                .frame(height: 280)
                .accessibilityLabel("\(metric.title) history in \(metric.unit), \(points.count) reported samples")
                if let last = points.last {
                    Text("Latest reported: \(number(last.value, unit: metric.unit)) at \(MetricFormatting.timestamp(last.date, includeDate: true, locale: locale))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let minimum = points.map(\.value).min(), let maximum = points.map(\.value).max() {
                    Text("Reported range: \(number(minimum, unit: metric.unit)) to \(number(maximum, unit: metric.unit)), across \(points.count) samples.")
                        .font(.callout).accessibilityIdentifier("detail-chart-summary")
                }
                Text("Gaps mean the value was not reported. History covers the latest loaded one-minute samples.").font(.caption).foregroundStyle(.secondary)
            }
        }
        #if os(tvOS)
        .focusSection()
        #endif
    }
    @ViewBuilder private func sectionContent(_ section: HostMetricSection) -> some View {
        let metrics = host.metrics
        switch section {
        case .cpu:
            valueRow("User", number(metrics?.cpuBreakdown?.userPercent, unit: "%"))
            valueRow("System", number(metrics?.cpuBreakdown?.systemPercent, unit: "%"))
            valueRow("I/O wait", number(metrics?.cpuBreakdown?.ioWaitPercent, unit: "%"))
            valueRow("Steal", number(metrics?.cpuBreakdown?.stealPercent, unit: "%"))
            valueRow("Idle", number(metrics?.cpuBreakdown?.idlePercent, unit: "%"))
            if let cores = metrics?.cpuCoreUsagePercent {
                Text("\(cores.count) CPU cores reported. Choose a core in History metric for its readings.")
            } else { unavailable(String(localized: "Per-core CPU", locale: locale)) }
        case .interfaces:
            let interfaces = metrics?.networkInterfaces ?? []
            if interfaces.isEmpty { unavailable(String(localized: "Network interfaces", locale: locale)) }
            ForEach(interfaces) { interface in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: interface.id).font(.headline)
                    valueRow("Upload", rate(interface.uploadBytesPerSecond))
                    valueRow("Download", rate(interface.downloadBytesPerSecond))
                    valueRow("Total uploaded", bytes(interface.totalUploadBytes))
                    valueRow("Total downloaded", bytes(interface.totalDownloadBytes))
                }
            }
        case .battery:
            valueRow("Charge", number(metrics?.batteryPercent, unit: "%"))
            valueRow("State", batteryState(metrics?.batteryState))
            ForEach((metrics?.batteriesPercent ?? [:]).keys.sorted(), id: \.self) { key in
                valueRow(Text(verbatim: key), number(metrics?.batteriesPercent[key], unit: "%"))
            }
        case .fans:
            let fans = metrics?.fanRPM ?? [:]
            if fans.isEmpty { unavailable(String(localized: "Fans", locale: locale)) }
            ForEach(fans.keys.sorted(), id: \.self) { key in valueRow(Text(verbatim: key), number(fans[key], unit: "RPM")) }
        case .wifi:
            let signals = metrics?.wifiSignalDBm ?? [:]
            if signals.isEmpty { unavailable(String(localized: "Wi-Fi signal", locale: locale)) }
            ForEach(signals.keys.sorted(), id: \.self) { key in valueRow(Text(verbatim: key), number(signals[key], unit: "dBm")) }
        case .memory:
            valueRow("Used", bytes(metrics?.memoryUsedBytes)); valueRow("Total", bytes(metrics?.memoryTotalBytes)); valueRow("Cache / buffers", bytes(metrics?.memoryCacheBytes))
        case .swap:
            valueRow("Used", bytes(metrics?.swapUsedBytes)); valueRow("Total", bytes(metrics?.swapTotalBytes))
        case .storage:
            valueRow("Used", bytes(metrics?.diskUsedBytes)); valueRow("Total", bytes(metrics?.diskTotalBytes)); valueRow("Utilization", number(metrics?.diskPercent, unit: "%"))
        case .network:
            valueRow("Upload", rate(metrics?.networkUploadBytesPerSecond)); valueRow("Download", rate(metrics?.networkDownloadBytesPerSecond))
        case .diskIO:
            valueRow("Read", rate(metrics?.diskReadBytesPerSecond)); valueRow("Write", rate(metrics?.diskWriteBytesPerSecond))
            valueRow("Utilization", number(metrics?.diskIO?.utilizationPercent, unit: "%"))
            valueRow("Read latency", number(metrics?.diskIO?.readAwaitMilliseconds, unit: "ms"))
            valueRow("Write latency", number(metrics?.diskIO?.writeAwaitMilliseconds, unit: "ms"))
            valueRow("Total read", bytes(metrics?.diskTotalReadBytes)); valueRow("Total written", bytes(metrics?.diskTotalWriteBytes))
        case .load:
            let values = metrics?.loadAverage ?? host.loadAverage
            ForEach(Array([LocalizedStringKey("1 minute"), LocalizedStringKey("5 minutes"), LocalizedStringKey("15 minutes")].enumerated()), id: \.offset) { index, label in
                valueRow(label, number(values.flatMap { $0.indices.contains(index) ? $0[index] : nil }))
            }
        case .temperatures:
            let temperatures = metrics?.temperaturesCelsius ?? [:]
            if temperatures.isEmpty { unavailable(String(localized: "Temperature sensors", locale: locale)) }
            ForEach(temperatures.keys.sorted(), id: \.self) { key in valueRow(Text(verbatim: key), number(temperatures[key], unit: "°C")) }
        case .filesystems:
            let filesystems = metrics?.filesystems ?? []
            if filesystems.isEmpty { unavailable(String(localized: "Additional filesystems", locale: locale)) }
            ForEach(filesystems) { filesystem in
                Text(filesystem.id).font(.headline)
                valueRow("Used / total", "\(bytes(filesystem.usedBytes)) / \(bytes(filesystem.totalBytes))")
                valueRow("Read", rate(filesystem.readBytesPerSecond)); valueRow("Write", rate(filesystem.writeBytesPerSecond))
            }
        case .gpu:
            let gpus = metrics?.gpus ?? []
            if gpus.isEmpty { unavailable(String(localized: "Graphics metrics", locale: locale)) }
            ForEach(gpus) { gpu in
                Text(gpu.name).font(.headline)
                valueRow("Utilization", number(gpu.usagePercent, unit: "%"))
                valueRow("Memory used / total", "\(bytes(gpu.memoryUsedBytes)) / \(bytes(gpu.memoryTotalBytes))")
                valueRow("Power", number(gpu.powerWatts, unit: "W"))
            }
        case .system:
            valueRow("Agent version", host.agentVersion ?? String(localized: "Not reported", locale: locale))
            valueRow("Uptime", MetricFormatting.uptime(host.uptimeSeconds, locale: locale))
        }
    }
    private func batteryState(_ state: BatteryChargeState?) -> String {
        switch state {
        case .none: String(localized: "Not reported", locale: locale)
        case .unknown: String(localized: "Unknown", locale: locale)
        case .empty: String(localized: "Empty", locale: locale)
        case .full: String(localized: "Full", locale: locale)
        case .charging: String(localized: "Charging", locale: locale)
        case .discharging: String(localized: "Discharging", locale: locale)
        case .idle: String(localized: "Idle", locale: locale)
        }
    }
    private func valueRow(_ label: LocalizedStringKey, _ value: String) -> some View {
        valueRow(Text(label), value)
    }
    private func valueRow(_ label: Text, _ value: String) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            label.foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
    private func unavailable(_ name: String) -> some View { Text("\(name) not reported by this agent.").foregroundStyle(.secondary) }
    private func bytes(_ value: Double?) -> String { MetricFormatting.value(value, unit: .gibibytes, locale: locale) }
    private func rate(_ value: Double?) -> String { MetricFormatting.value(value, unit: .mebibytesPerSecond, locale: locale) }
    private func number(_ value: Double?, unit: String = "") -> String {
        // Chart series already use GiB/MiB units; do not scale those values a second time.
        switch unit {
        case "%": return MetricFormatting.value(value, unit: .percent, locale: locale)
        case "°C": return MetricFormatting.value(value, unit: .celsius, locale: locale)
        case "W": return MetricFormatting.value(value, unit: .watts, locale: locale)
        case "GiB":
            guard let value, value.isFinite else { return String(localized: "Not reported", locale: locale) }
            let amount = MetricFormatting.value(value, unit: .number, locale: locale)
            return String(localized: "\(amount) GiB", locale: locale)
        case "MiB/s":
            guard let value, value.isFinite else { return String(localized: "Not reported", locale: locale) }
            let amount = MetricFormatting.value(value, unit: .number, locale: locale)
            return String(localized: "\(amount) MiB/s", locale: locale)
        case "ms", "RPM", "dBm":
            guard let value, value.isFinite else { return String(localized: "Not reported", locale: locale) }
            let amount = MetricFormatting.value(value, unit: .number, locale: locale)
            return "\(amount) \(unit)"
        default: return MetricFormatting.value(value, unit: .number, locale: locale)
        }
    }

    private struct Series: Identifiable {
        let id: String
        let title: String
        let unit: String
        var boundedPercentage = true
        let read: (MetricPoint) -> Double?
    }
    private var series: [Series] {
        var result = [Series(id: "cpu", title: String(localized: "CPU", locale: locale), unit: "%", read: { $0.cpu })]
        func add(_ section: HostMetricSection, _ id: String, _ title: String, _ unit: String, _ read: @escaping (MetricPoint) -> Double?) {
            if sections.contains(section) { result.append(Series(id: id, title: title, unit: unit, read: read)) }
        }
        let coreCount = host.history.map { $0.metrics?.cpuCoreUsagePercent?.count ?? 0 }.max() ?? 0
        for index in 0..<coreCount {
            add(.cpu, "core:\(index)", String(localized: "CPU core \(index + 1)", locale: locale), "%", { point in
                guard let cores = point.metrics?.cpuCoreUsagePercent, cores.indices.contains(index) else { return nil }
                return cores[index]
            })
        }
        add(.battery, "battery", String(localized: "Battery charge", locale: locale), "%", { $0.metrics?.batteryPercent })
        add(.diskIO, "disk-latency-read", String(localized: "Read latency", locale: locale), "ms", { $0.metrics?.diskIO?.readAwaitMilliseconds })
        add(.diskIO, "disk-latency-write", String(localized: "Write latency", locale: locale), "ms", { $0.metrics?.diskIO?.writeAwaitMilliseconds })
        let interfaces = Set(host.history.flatMap { $0.metrics?.networkInterfaces.map(\.id) ?? [] })
        for id in interfaces.sorted() {
            add(.interfaces, "interface-upload:\(id)", String(localized: "\(id) upload", locale: locale), "MiB/s", { $0.metrics?.networkInterfaces.first { $0.id == id }?.uploadBytesPerSecond.map { $0 / 1_048_576 } })
            add(.interfaces, "interface-download:\(id)", String(localized: "\(id) download", locale: locale), "MiB/s", { $0.metrics?.networkInterfaces.first { $0.id == id }?.downloadBytesPerSecond.map { $0 / 1_048_576 } })
        }
        for id in Set(host.history.flatMap { $0.metrics?.fanRPM.keys.map { $0 } ?? [] }).sorted() {
            add(.fans, "fan:\(id)", id, "RPM", { $0.metrics?.fanRPM[id] })
        }
        for id in Set(host.history.flatMap { $0.metrics?.wifiSignalDBm.keys.map { $0 } ?? [] }).sorted() {
            add(.wifi, "wifi:\(id)", id, "dBm", { $0.metrics?.wifiSignalDBm[id] })
        }
        add(.memory, "memory", String(localized: "Memory utilization", locale: locale), "%", { $0.memory })
        add(.memory, "memory-used", String(localized: "Memory used", locale: locale), "GiB", { $0.metrics?.memoryUsedBytes.map { $0 / 1_073_741_824 } })
        add(.swap, "swap", String(localized: "Swap used", locale: locale), "GiB", { $0.metrics?.swapUsedBytes.map { $0 / 1_073_741_824 } })
        add(.storage, "disk", String(localized: "Storage utilization", locale: locale), "%", { $0.metrics?.diskPercent })
        add(.network, "upload", String(localized: "Network upload", locale: locale), "MiB/s", { $0.metrics?.networkUploadBytesPerSecond.map { $0 / 1_048_576 } })
        add(.network, "download", String(localized: "Network download", locale: locale), "MiB/s", { $0.metrics?.networkDownloadBytesPerSecond.map { $0 / 1_048_576 } })
        add(.diskIO, "disk-read", String(localized: "Disk read", locale: locale), "MiB/s", { $0.metrics?.diskReadBytesPerSecond.map { $0 / 1_048_576 } })
        add(.diskIO, "disk-write", String(localized: "Disk write", locale: locale), "MiB/s", { $0.metrics?.diskWriteBytesPerSecond.map { $0 / 1_048_576 } })
        add(.load, "load", String(localized: "Load average (1 minute)", locale: locale), "load", { $0.metrics?.loadAverage?.first })
        let sensors = Set(host.history.flatMap { $0.metrics?.temperaturesCelsius.keys.map { $0 } ?? [] })
        for sensor in sensors.sorted() { add(.temperatures, "temperature:\(sensor)", sensor, "°C", { $0.metrics?.temperaturesCelsius[sensor] }) }
        let gpus = Dictionary(host.history.flatMap { $0.metrics?.gpus ?? [] }.map { ($0.id, $0.name) }, uniquingKeysWith: { _, latest in latest })
        for id in gpus.keys.sorted() {
            let name = gpus[id] ?? id
            add(.gpu, "gpu:\(id)", String(localized: "\(name) utilization", locale: locale), "%", { $0.metrics?.gpus.first { $0.id == id }?.usagePercent })
            add(.gpu, "gpu-memory:\(id)", String(localized: "\(name) memory used", locale: locale), "GiB", { $0.metrics?.gpus.first { $0.id == id }?.memoryUsedBytes.map { $0 / 1_073_741_824 } })
            add(.gpu, "gpu-power:\(id)", String(localized: "\(name) power", locale: locale), "W", { $0.metrics?.gpus.first { $0.id == id }?.powerWatts })
        }
        let filesystems = Set(host.history.flatMap { $0.metrics?.filesystems.map(\.id) ?? [] })
        for id in filesystems.sorted() {
            add(.filesystems, "filesystem-used:\(id)", String(localized: "\(id) used", locale: locale), "GiB", { $0.metrics?.filesystems.first { $0.id == id }?.usedBytes.map { $0 / 1_073_741_824 } })
            add(.filesystems, "filesystem-read:\(id)", String(localized: "\(id) read", locale: locale), "MiB/s", { $0.metrics?.filesystems.first { $0.id == id }?.readBytesPerSecond.map { $0 / 1_048_576 } })
            add(.filesystems, "filesystem-write:\(id)", String(localized: "\(id) write", locale: locale), "MiB/s", { $0.metrics?.filesystems.first { $0.id == id }?.writeBytesPerSecond.map { $0 / 1_048_576 } })
        }
        for metric in HostMetricChartCatalog.additionalSeries(history: host.history, visibleSectionIDs: Set(sections.map(\.rawValue))) {
            result.append(Series(id: metric.id,
                title: metric.sectionID == "battery" ? metric.title : String(localized: String.LocalizationValue(metric.title), locale: locale),
                unit: metric.unit, boundedPercentage: metric.boundedPercentage, read: metric.read))
        }
        return result
    }
    private func chartPoints(_ metric: Series) -> [MetricSeriesPoint] {
        MetricSeries.oneMinutePoints(from: host.history, value: metric.read)
    }
    private func chartDomain(_ metric: Series, points: [MetricSeriesPoint]) -> ClosedRange<Double> {
        if metric.unit == "%", metric.boundedPercentage { return 0...100 }
        let minimum = min(0, points.map(\.value).min() ?? 0)
        let maximum = max(1, points.map(\.value).max() ?? 1)
        let padded = maximum + max(abs(minimum), maximum) * 0.1
        return minimum...(padded.isFinite ? padded : maximum)
    }
}
