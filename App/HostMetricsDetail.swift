import SwiftUI
import Charts

enum HostMetricSection: String, CaseIterable, Identifiable {
    case cpu, memory, swap, storage, network, interfaces, diskIO, load, temperatures, filesystems, gpu, battery, fans, wifi, containers, system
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
        case .containers: String(localized: "Containers", locale: locale)
        case .system: String(localized: "System", locale: locale)
        }
    }
    var systemImage: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .swap: "arrow.left.arrow.right.square"
        case .storage: "internaldrive"
        case .network: "network"
        case .interfaces: "cable.connector"
        case .diskIO: "opticaldiscdrive"
        case .load: "gauge.with.dots.needle.67percent"
        case .temperatures: "thermometer.medium"
        case .filesystems: "externaldrive"
        case .gpu: "gpu"
        case .battery: "battery.100percent"
        case .fans: "fan"
        case .wifi: "wifi"
        case .containers: "shippingbox"
        case .system: "info.circle"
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
    @State private var range = HostHistoryRange.hour
    @State private var retries = 0
    @State private var loader = HostHistoryLoader()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    private var sections: [HostMetricSection] {
        HostMetricSection.allCases.filter { visibleMetricIDs?.contains($0.rawValue) ?? true }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                #if os(tvOS)
                Text(host.name).font(.headline)
                #endif
                Text(isDemo ? String(localized: "DEMO DETAILS • Sample data", locale: locale) : String(localized: "BESZEL DETAILS • Live source", locale: locale)).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("detail-data-source")
                Text("Only values reported by this agent are available. Missing capabilities are not zero.").font(.callout).foregroundStyle(.secondary)
                TimelineView(.periodic(from: .now, by: 10)) { context in
                    if interrupted || host.state != .up || host.isStale(at: presentationDate ?? context.date) {
                        Label("Last known measurements", systemImage: "clock.badge.exclamationmark")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                }
                if let date = host.history.last?.date {
                    Text("Detailed sample: \(MetricFormatting.timestamp(date, includeDate: true, locale: locale))").font(.caption).foregroundStyle(.secondary)
                } else { Text("Detailed sample time unavailable").font(.caption).foregroundStyle(.secondary) }
                if host.historyUnavailable, loader.shown == .hour { HistoryUnavailableNotice(hasSamples: !host.history.isEmpty) }
                history
                if sections.isEmpty { Text("Detailed sections are hidden. Choose visible metrics in Settings → Visible computer metrics.").foregroundStyle(.secondary) }
                #if os(tvOS)
                ForEach(sections) { section in
                    metricSectionCard(section)
                }
                #else
                // Two-column reflow on regular-width displays keeps the section
                // hierarchy readable; compact iPhone and Dynamic Type stay one column.
                DashboardReflowCardGrid(spacing: 16) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { pair in
                        metricSectionCard(pair.element)
                            .dashboardReflowColumn(pair.offset % 2)
                    }
                }
                #endif
            }.padding(pagePadding)
        }
        #if !os(tvOS)
        .background(DashboardCanvasBackdrop(appearance: DashboardAppearance()))
        .navigationTitle(host.name)
        #else
        .editorTitle(String(localized: "Detailed metrics", locale: locale))
        #endif
        #if os(tvOS)
        .sheet(isPresented: $showMetricSelection) { metricSelection }
        #endif
        .task(id: RangeRequest(hostID: host.id, range: range, retries: retries)) {
            // Reload when the hub can have a newer sample. The last hour comes with every refresh.
            repeat {
                await loader.load(range, of: host.id, from: host.archive)
                guard range != .hour else { return }
                do { try await Task.sleep(for: .seconds(range.sampleInterval)) } catch { return }
            } while !Task.isCancelled
        }
        .onChange(of: series.map(\.id)) { _, ids in
            if !ids.contains(selectedSeries) { selectedSeries = ids.first ?? "cpu" }
        }
    }
    private func metricSectionCard(_ section: HostMetricSection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(section.localizedTitle(locale: locale), systemImage: section.systemImage)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            sectionContent(section)
        }
        .padding(sectionPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dashboardCardSurface()
        #if os(tvOS)
        .accessibilityElement(children: .combine)
        .focusable()
        .focused($focusedSection, equals: section)
        .overlay { RoundedRectangle(cornerRadius: DashboardDesign.cardCornerRadius).strokeBorder(focusedSection == section ? Color.primary : Color.clear, lineWidth: 4) }
        #endif
        .accessibilityIdentifier("metric-section-\(section.rawValue)")
    }
    private var sectionPadding: CGFloat {
        #if os(tvOS)
        24
        #else
        16
        #endif
    }
    private var pagePadding: CGFloat {
        #if os(tvOS)
        64
        #else
        20
        #endif
    }
    #if os(tvOS)
    private var metricSelection: some View {
        NavigationStack {
            List(series) { metric in
                Button {
                    selectedSeries = metric.id
                    showMetricSelection = false
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 20) {
                        Text(metric.title).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 20)
                        Text(metric.unit).foregroundStyle(.secondary)
                        if selectedSeries == metric.id { Image(systemName: "checkmark").accessibilityHidden(true) }
                    }
                }
                .accessibilityAddTraits(selectedSeries == metric.id ? .isSelected : [])
                .accessibilityIdentifier("metric-option-\(metric.id)")
            }
            .editorTitle(String(localized: "Choose history metric", locale: locale))
            .toolbar {
                // Every row dismisses, so Close stays in the bar instead of after a long lazy list.
                ToolbarItem(placement: .cancellationAction) {
                    Button { showMetricSelection = false } label: { EditorBarLabel("Close") }
                        .editorBarButton(colorScheme)
                        .accessibilityIdentifier("metric-selection-close")
                }
            }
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
            if host.archive != nil { rangePicker }
            rangeStatus
            let points = chartPoints(metric)
            if points.isEmpty {
                ContentUnavailableView("No reported history", systemImage: "chart.xyaxis.line", description: Text("The agent has not reported \(metric.title) in the loaded samples."))
                    .accessibilityIdentifier("detail-chart-empty")
            } else {
                if let peak = MetricSeries.peak(of: points) {
                    Text("Peak \(number(peak.value, unit: metric.unit)) at \(peakTime(peak.date))")
                        .font(.headline).accessibilityIdentifier("detail-chart-peak")
                }
                Chart(points) { point in
                    AreaMark(x: .value("Time", point.date), y: .value(metric.unit, point.value), series: .value("Continuous samples", point.segment))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.24), Color.accentColor.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Time", point.date), y: .value(metric.unit, point.value), series: .value("Continuous samples", point.segment))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(.tint)
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) {
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel(format: showsDates ? .dateTime.month(.abbreviated).day().locale(locale) : .dateTime.hour().minute().locale(locale))
                    }
                }
                .chartYAxisLabel(metric.unit)
                .chartYScale(domain: chartDomain(metric, points: points))
                .chartLegend(.hidden)
                .frame(height: 280)
                .opacity(loader.phase == .loading ? 0.4 : 1)
                .overlay { if loader.phase == .loading { ProgressView() } }
                .accessibilityLabel("\(metric.title) history in \(metric.unit), \(points.count) reported samples")
                if let last = points.last {
                    Text("Latest reported: \(number(last.value, unit: metric.unit)) at \(MetricFormatting.timestamp(last.date, includeDate: true, locale: locale))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let minimum = points.map(\.value).min(), let maximum = points.map(\.value).max() {
                    Text("Reported range: \(number(minimum, unit: metric.unit)) to \(number(maximum, unit: metric.unit)), across \(points.count) samples.")
                        .font(.callout).accessibilityIdentifier("detail-chart-summary")
                }
                Text(!loader.shown.isAveraged ? "Gaps mean the value was not reported. History covers the latest loaded one-minute samples."
                     : "Gaps mean the value was not reported. Each point is an average that Beszel keeps for older samples.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dashboardCardSurface()
        #if os(tvOS)
        .focusSection()
        #endif
    }
    @ViewBuilder private func sectionContent(_ section: HostMetricSection) -> some View {
        let metrics = host.metrics
        let summary = host.infoSummary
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
            valueRow("Charge", number(metrics?.batteryPercent ?? summary?.batteryPercent, unit: "%"))
            valueRow("State", batteryState(metrics?.batteryState ?? summary?.batteryState))
            ForEach((metrics?.batteriesPercent ?? [:]).keys.sorted(), id: \.self) { key in
                valueRow(Text(verbatim: key), number(metrics?.batteriesPercent[key], unit: "%"))
            }
        case .fans:
            let fans = metrics?.fanRPM ?? [:]
            if fans.isEmpty { unavailable(String(localized: "Fans", locale: locale)) }
            ForEach(fans.keys.sorted(), id: \.self) { key in valueRow(Text(verbatim: key), number(fans[key], unit: "RPM")) }
        case .wifi:
            let signals = metrics?.wifiSignalDBm ?? [:]
            let wifi = summary?.wifi ?? [:]
            if signals.isEmpty && wifi.isEmpty { unavailable(String(localized: "Wi-Fi signal", locale: locale)) }
            ForEach(signals.keys.sorted(), id: \.self) { key in
                let signal = number(signals[key], unit: "dBm")
                let ssid = wifi[key]?.ssid
                let detail = ssid.map { "\($0) · \(signal)" } ?? signal
                valueRow(Text(verbatim: key), detail)
            }
            if signals.isEmpty {
                ForEach(wifi.keys.sorted(), id: \.self) { key in
                    let detail = [wifi[key]?.ssid, wifi[key]?.signalDBm.map { number($0, unit: "dBm") }].compactMap { $0 }.joined(separator: " · ")
                    valueRow(Text(verbatim: key), detail)
                }
            }
        case .memory:
            valueRow("Used", bytes(metrics?.memoryUsedBytes)); valueRow("Total", bytes(metrics?.memoryTotalBytes)); valueRow("Cache / buffers", bytes(metrics?.memoryCacheBytes))
            if let arc = metrics?.memoryARCBytes { valueRow("ZFS ARC", bytes(arc)) }
        case .swap:
            valueRow("Used", bytes(metrics?.swapUsedBytes)); valueRow("Total", bytes(metrics?.swapTotalBytes))
        case .storage:
            valueRow("Used", bytes(metrics?.diskUsedBytes)); valueRow("Total", bytes(metrics?.diskTotalBytes)); valueRow("Utilization", number(metrics?.diskPercent, unit: "%"))
            if let root = summary?.rootDiskName { valueRow("Root disk", root) }
            let extra = summary?.extraFilesystemPercent ?? [:]
            ForEach(extra.keys.sorted(), id: \.self) { key in valueRow(Text(verbatim: key), number(extra[key], unit: "%")) }
            let pools = metrics?.zfsPools ?? []
            if !pools.isEmpty {
                Text("Storage pools").font(.headline)
                ForEach(pools) { pool in
                    Text(verbatim: pool.name).font(.subheadline)
                    valueRow("Used / total", "\(bytes(pool.usedBytes)) / \(bytes(pool.totalBytes))")
                    valueRow("Read", rate(pool.readBytesPerSecond)); valueRow("Write", rate(pool.writeBytesPerSecond))
                    if let health = pool.health { valueRow("Health", health) }
                }
            }
        case .network:
            valueRow("Upload", rate(metrics?.networkUploadBytesPerSecond)); valueRow("Download", rate(metrics?.networkDownloadBytesPerSecond))
        case .diskIO:
            valueRow("Read", rate(metrics?.diskReadBytesPerSecond)); valueRow("Write", rate(metrics?.diskWriteBytesPerSecond))
            valueRow("Utilization", number(metrics?.diskIO?.utilizationPercent, unit: "%"))
            valueRow("Read time", number(metrics?.diskIO?.readTimePercent, unit: "%"))
            valueRow("Write time", number(metrics?.diskIO?.writeTimePercent, unit: "%"))
            valueRow("Read latency", number(metrics?.diskIO?.readAwaitMilliseconds, unit: "ms"))
            valueRow("Write latency", number(metrics?.diskIO?.writeAwaitMilliseconds, unit: "ms"))
            if let weighted = metrics?.diskIO?.weightedIOPercent { valueRow("Weighted I/O", number(weighted, unit: "%")) }
            valueRow("Total read", bytes(metrics?.diskTotalReadBytes)); valueRow("Total written", bytes(metrics?.diskTotalWriteBytes))
            if let peak = metrics?.maxDiskIO {
                valueRow("Utilization peak", number(peak.utilizationPercent, unit: "%"))
                valueRow("Read latency peak", number(peak.readAwaitMilliseconds, unit: "ms"))
                valueRow("Write latency peak", number(peak.writeAwaitMilliseconds, unit: "ms"))
                if let weighted = peak.weightedIOPercent { valueRow("Weighted I/O peak", number(weighted, unit: "%")) }
            }
        case .load:
            let values = metrics?.loadAverage ?? host.loadAverage
            ForEach(Self.loadAverageWindows) { window in
                valueRow(window.label, number(values.flatMap { $0.indices.contains(window.id) ? $0[window.id] : nil }))
            }
        case .temperatures:
            let temperatures = metrics?.temperaturesCelsius ?? [:]
            if temperatures.isEmpty {
                if let temperature = summary?.dashboardTemperatureCelsius { valueRow("Dashboard temperature", number(temperature, unit: "°C")) }
                else { unavailable(String(localized: "Temperature sensors", locale: locale)) }
            }
            ForEach(temperatures.keys.sorted(), id: \.self) { key in valueRow(Text(verbatim: key), number(temperatures[key], unit: "°C")) }
        case .filesystems:
            let filesystems = metrics?.filesystems ?? []
            if filesystems.isEmpty { unavailable(String(localized: "Additional filesystems", locale: locale)) }
            ForEach(filesystems) { filesystem in
                Text(filesystem.id).font(.headline)
                valueRow("Used / total", "\(bytes(filesystem.usedBytes)) / \(bytes(filesystem.totalBytes))")
                valueRow("Read", rate(filesystem.readBytesPerSecond)); valueRow("Write", rate(filesystem.writeBytesPerSecond))
                if let totalRead = filesystem.totalReadBytes { valueRow("Total read", bytes(totalRead)) }
                if let totalWrite = filesystem.totalWriteBytes { valueRow("Total written", bytes(totalWrite)) }
                if let io = filesystem.diskIO {
                    valueRow("I/O utilization", number(io.utilizationPercent, unit: "%"))
                    valueRow("Read latency", number(io.readAwaitMilliseconds, unit: "ms"))
                    valueRow("Write latency", number(io.writeAwaitMilliseconds, unit: "ms"))
                }
                if let maxRead = filesystem.maxReadBytesPerSecond { valueRow("Read peak", rate(maxRead)) }
                if let maxWrite = filesystem.maxWriteBytesPerSecond { valueRow("Write peak", rate(maxWrite)) }
                if let maxIO = filesystem.maxDiskIO {
                    valueRow("Utilization peak", number(maxIO.utilizationPercent, unit: "%"))
                    valueRow("Read latency peak", number(maxIO.readAwaitMilliseconds, unit: "ms"))
                    valueRow("Write latency peak", number(maxIO.writeAwaitMilliseconds, unit: "ms"))
                }
            }
        case .gpu:
            let gpus = metrics?.gpus ?? []
            if gpus.isEmpty {
                if let gpuPercent = summary?.gpuPercent { valueRow("Utilization", number(gpuPercent, unit: "%")) }
                else { unavailable(String(localized: "Graphics metrics", locale: locale)) }
            }
            ForEach(gpus) { gpu in
                Text(gpu.name).font(.headline)
                valueRow("Utilization", number(gpu.usagePercent, unit: "%"))
                valueRow("Memory used / total", "\(bytes(gpu.memoryUsedBytes)) / \(bytes(gpu.memoryTotalBytes))")
                valueRow("Power", number(gpu.powerWatts, unit: "W"))
                if let packagePower = gpu.packagePowerWatts { valueRow("Package power", number(packagePower, unit: "W")) }
                ForEach(gpu.engines.keys.sorted(), id: \.self) { engine in
                    valueRow(Text(verbatim: engine), number(gpu.engines[engine], unit: "%"))
                }
            }
        case .containers:
            let containers = metrics?.containers ?? []
            if containers.isEmpty { unavailable(String(localized: "Containers", locale: locale)) }
            ForEach(Array(containers.enumerated()), id: \.offset) { _, container in
                Text(verbatim: container.name).font(.headline)
                valueRow("CPU", number(container.cpuPercent, unit: "%"))
                valueRow("Memory", bytes(container.memoryBytes))
                valueRow("Upload", rate(container.networkUploadBytesPerSecond))
                valueRow("Download", rate(container.networkDownloadBytesPerSecond))
            }
        case .system:
            valueRow("Agent version", host.agentVersion ?? String(localized: "Not reported", locale: locale))
            valueRow("Uptime", MetricFormatting.uptime(host.uptimeSeconds, locale: locale))
            if let total = summary?.serviceTotal {
                if let failed = summary?.serviceFailed {
                    valueRow("Services", String(localized: "\(failed) failing of \(total)", locale: locale))
                } else { valueRow("Services", String(localized: "\(total) services reported", locale: locale)) }
            } else if let failed = summary?.serviceFailed {
                valueRow("Failed services", number(Double(failed)))
            } else { valueRow("Services", String(localized: "Not reported", locale: locale)) }
            if let updates = summary?.packageUpdatesTotal {
                if let security = summary?.packageUpdatesSecurity {
                    valueRow("Package updates", String(localized: "\(updates) total, \(security) security", locale: locale))
                } else { valueRow("Package updates", String(localized: "\(updates) total", locale: locale)) }
            } else { valueRow("Package updates", String(localized: "Not reported", locale: locale)) }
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

    private struct LoadAverageWindow: Identifiable {
        let id: Int
        let label: LocalizedStringKey
    }
    private static let loadAverageWindows: [LoadAverageWindow] = [
        LoadAverageWindow(id: 0, label: "1 minute"),
        LoadAverageWindow(id: 1, label: "5 minutes"),
        LoadAverageWindow(id: 2, label: "15 minutes")
    ]
    private typealias Series = HostMetricChartDescriptor
    private var series: [Series] {
        // Keep the legacy always-visible CPU choice so the detail selection is never empty.
        HostHistoryChartCatalog.series(history: samples,
            visibleSectionIDs: Set(sections.map(\.rawValue)).union(["cpu"]), locale: locale)
    }
    private func chartPoints(_ metric: Series) -> [MetricSeriesPoint] {
        MetricSeries.points(from: samples, interval: loader.shown.sampleInterval, value: metric.read)
    }
    private struct RangeRequest: Equatable { let hostID: String; let range: HostHistoryRange; let retries: Int }
    /// The chart on screen: the last range that loaded, or the last hour from the latest refresh.
    private var samples: [MetricPoint] { loader.shown == .hour ? host.history : loader.samples }
    private var showsDates: Bool { loader.shown == .week || loader.shown == .month }
    private func peakTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: showsDates ? .abbreviated : .omitted, time: .shortened, locale: locale))
    }
    private func rangeTitle(_ range: HostHistoryRange) -> String {
        switch range {
        case .minute: String(localized: "1 minute", locale: locale)
        case .hour: String(localized: "1 hour", locale: locale)
        case .halfDay: String(localized: "12 hours", locale: locale)
        case .day: String(localized: "24 hours", locale: locale)
        case .week: String(localized: "7 days", locale: locale)
        case .month: String(localized: "30 days", locale: locale)
        }
    }
    private func shortRangeTitle(_ range: HostHistoryRange) -> String {
        switch range {
        case .minute: String(localized: "1m", locale: locale)
        case .hour: String(localized: "1h", locale: locale)
        case .halfDay: String(localized: "12h", locale: locale)
        case .day: String(localized: "24h", locale: locale)
        case .week: String(localized: "7d", locale: locale)
        case .month: String(localized: "30d", locale: locale)
        }
    }
    @ViewBuilder private var rangePicker: some View {
        let picker = Picker("History range", selection: $range) {
            ForEach(HostHistoryRange.allCases) { item in
                Text(typeSize.isAccessibilitySize ? rangeTitle(item) : shortRangeTitle(item))
                    .accessibilityLabel(rangeTitle(item)).tag(item)
            }
        }
        #if os(tvOS)
        picker.pickerStyle(.segmented).accessibilityIdentifier("detail-range-picker")
        #else
        // Segments do not grow with the text size, so large text gets a menu.
        if typeSize.isAccessibilitySize { picker.pickerStyle(.menu).accessibilityIdentifier("detail-range-picker") }
        else { picker.pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("detail-range-picker") }
        #endif
    }
    @ViewBuilder private var rangeStatus: some View {
        if case .failed(let message) = loader.phase {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("\(rangeTitle(range)) could not be loaded. Still showing \(rangeTitle(loader.shown)). \(message)")
                } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    .font(.callout)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("detail-range-error")
                Button("Retry") { retries += 1 }.accessibilityIdentifier("detail-range-retry")
            }
        }
    }
    private func chartDomain(_ metric: Series, points: [MetricSeriesPoint]) -> ClosedRange<Double> {
        if metric.unit == "%", metric.boundedPercentage { return 0...100 }
        let minimum = min(0, points.map(\.value).min() ?? 0)
        let maximum = max(1, points.map(\.value).max() ?? 1)
        let padded = maximum + max(abs(minimum), maximum) * 0.1
        return minimum...(padded.isFinite ? padded : maximum)
    }
}

/// Says that this refresh could not load history, so a chart beside current readings may be older.
struct HistoryUnavailableNotice: View {
    let hasSamples: Bool
    var body: some View {
        Label {
            if hasSamples { Text("History could not be updated. The chart shows the last loaded samples.") }
            else { Text("History could not be loaded. Retrying automatically.") }
        } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            .font(.callout)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("history-unavailable")
    }
}
