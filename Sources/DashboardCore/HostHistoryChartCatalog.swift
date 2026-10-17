import Foundation

/// Shared choices for loaded one-minute host history. IDs remain stable across detail and dashboard.
public enum HostHistoryChartCatalog {
    public static let allSectionIDs: Set<String> = ["cpu", "memory", "swap", "storage", "network", "interfaces", "diskIO", "load", "temperatures", "filesystems", "gpu", "battery", "fans", "wifi", "system"]
    public static func series(history: [MetricPoint], visibleSectionIDs: Set<String>? = nil, locale: Locale = .current) -> [HostMetricChartDescriptor] {
        var result = [HostMetricChartDescriptor(id: "cpu", sectionID: "cpu", title: String(localized: "CPU", locale: locale), unit: "%", boundedPercentage: true, read: { $0.cpu })]
        func add(_ section: String, _ id: String, _ title: String, _ unit: String, _ read: @escaping @Sendable (MetricPoint) -> Double?) {
            if visibleSectionIDs?.contains(section) ?? true { result.append(HostMetricChartDescriptor(id: id, sectionID: section, title: title, unit: unit, boundedPercentage: unit == "%", read: read)) }
        }
        if let visibleSectionIDs, !visibleSectionIDs.contains("cpu") { result.removeAll() }
        let coreCount = history.map { $0.metrics?.cpuCoreUsagePercent?.count ?? 0 }.max() ?? 0
        for index in 0..<coreCount {
            add("cpu", "core:\(index)", String(localized: "CPU core \(index + 1)", locale: locale), "%", { point in
                guard let cores = point.metrics?.cpuCoreUsagePercent, cores.indices.contains(index) else { return nil }
                return cores[index]
            })
        }
        add("battery", "battery", String(localized: "Battery charge", locale: locale), "%", { $0.metrics?.batteryPercent })
        add("diskIO", "disk-latency-read", String(localized: "Read latency", locale: locale), "ms", { $0.metrics?.diskIO?.readAwaitMilliseconds })
        add("diskIO", "disk-latency-write", String(localized: "Write latency", locale: locale), "ms", { $0.metrics?.diskIO?.writeAwaitMilliseconds })
        let interfaces = Set(history.flatMap { $0.metrics?.networkInterfaces.map(\.id) ?? [] })
        for id in interfaces.sorted() {
            add("interfaces", "interface-upload:\(id)", String(localized: "\(id) upload", locale: locale), "MiB/s", { $0.metrics?.networkInterfaces.first { $0.id == id }?.uploadBytesPerSecond.map { $0 / 1_048_576 } })
            add("interfaces", "interface-download:\(id)", String(localized: "\(id) download", locale: locale), "MiB/s", { $0.metrics?.networkInterfaces.first { $0.id == id }?.downloadBytesPerSecond.map { $0 / 1_048_576 } })
        }
        for id in Set(history.flatMap { $0.metrics?.fanRPM.keys.map { $0 } ?? [] }).sorted() {
            add("fans", "fan:\(id)", id, "RPM", { $0.metrics?.fanRPM[id] })
        }
        for id in Set(history.flatMap { $0.metrics?.wifiSignalDBm.keys.map { $0 } ?? [] }).sorted() {
            add("wifi", "wifi:\(id)", id, "dBm", { $0.metrics?.wifiSignalDBm[id] })
        }
        add("memory", "memory", String(localized: "Memory utilization", locale: locale), "%", { $0.memory })
        add("memory", "memory-used", String(localized: "Memory used", locale: locale), "GiB", { $0.metrics?.memoryUsedBytes.map { $0 / 1_073_741_824 } })
        add("swap", "swap", String(localized: "Swap used", locale: locale), "GiB", { $0.metrics?.swapUsedBytes.map { $0 / 1_073_741_824 } })
        add("storage", "disk", String(localized: "Storage utilization", locale: locale), "%", { $0.metrics?.diskPercent })
        add("network", "upload", String(localized: "Network upload", locale: locale), "MiB/s", { $0.metrics?.networkUploadBytesPerSecond.map { $0 / 1_048_576 } })
        add("network", "download", String(localized: "Network download", locale: locale), "MiB/s", { $0.metrics?.networkDownloadBytesPerSecond.map { $0 / 1_048_576 } })
        add("diskIO", "disk-read", String(localized: "Disk read", locale: locale), "MiB/s", { $0.metrics?.diskReadBytesPerSecond.map { $0 / 1_048_576 } })
        add("diskIO", "disk-write", String(localized: "Disk write", locale: locale), "MiB/s", { $0.metrics?.diskWriteBytesPerSecond.map { $0 / 1_048_576 } })
        add("load", "load", String(localized: "Load average (1 minute)", locale: locale), "load", { $0.metrics?.loadAverage?.first })
        let sensors = Set(history.flatMap { $0.metrics?.temperaturesCelsius.keys.map { $0 } ?? [] })
        for sensor in sensors.sorted() { add("temperatures", "temperature:\(sensor)", sensor, "°C", { $0.metrics?.temperaturesCelsius[sensor] }) }
        let gpus = Dictionary(history.flatMap { $0.metrics?.gpus ?? [] }.map { ($0.id, $0.name) }, uniquingKeysWith: { _, latest in latest })
        for id in gpus.keys.sorted() {
            let name = gpus[id] ?? id
            add("gpu", "gpu:\(id)", String(localized: "\(name) utilization", locale: locale), "%", { $0.metrics?.gpus.first { $0.id == id }?.usagePercent })
            add("gpu", "gpu-memory:\(id)", String(localized: "\(name) memory used", locale: locale), "GiB", { $0.metrics?.gpus.first { $0.id == id }?.memoryUsedBytes.map { $0 / 1_073_741_824 } })
            add("gpu", "gpu-power:\(id)", String(localized: "\(name) power", locale: locale), "W", { $0.metrics?.gpus.first { $0.id == id }?.powerWatts })
        }
        let filesystems = Set(history.flatMap { $0.metrics?.filesystems.map(\.id) ?? [] })
        for id in filesystems.sorted() {
            add("filesystems", "filesystem-used:\(id)", String(localized: "\(id) used", locale: locale), "GiB", { $0.metrics?.filesystems.first { $0.id == id }?.usedBytes.map { $0 / 1_073_741_824 } })
            add("filesystems", "filesystem-read:\(id)", String(localized: "\(id) read", locale: locale), "MiB/s", { $0.metrics?.filesystems.first { $0.id == id }?.readBytesPerSecond.map { $0 / 1_048_576 } })
            add("filesystems", "filesystem-write:\(id)", String(localized: "\(id) write", locale: locale), "MiB/s", { $0.metrics?.filesystems.first { $0.id == id }?.writeBytesPerSecond.map { $0 / 1_048_576 } })
        }
        for metric in HostMetricChartCatalog.additionalSeries(history: history, visibleSectionIDs: visibleSectionIDs ?? allSectionIDs) {
            result.append(HostMetricChartDescriptor(id: metric.id, sectionID: metric.sectionID,
                title: metric.sectionID == "battery" ? metric.title : String(localized: String.LocalizationValue(metric.title), locale: locale),
                unit: metric.unit, boundedPercentage: metric.unit == "%" && metric.boundedPercentage, read: metric.read))
        }
        return result
    }
}
