import Foundation

/// Additional histories whose values are already retained by the Beszel decoder.
/// Section identifiers match persisted metric visibility keys; readings stay optional.
public struct HostMetricChartDescriptor: Identifiable, Sendable {
    public let id: String
    public let sectionID: String
    public let title: String
    public let unit: String
    public let boundedPercentage: Bool
    public let read: @Sendable (MetricPoint) -> Double?
}

public enum HostMetricChartCatalog {
    public static func additionalSeries(history: [MetricPoint], visibleSectionIDs: Set<String>) -> [HostMetricChartDescriptor] {
        var result: [HostMetricChartDescriptor] = []
        func add(_ section: String, _ id: String, _ title: String, _ unit: String,
                 boundedPercentage: Bool = true, _ read: @escaping @Sendable (MetricPoint) -> Double?) {
            guard visibleSectionIDs.contains(section) else { return }
            result.append(.init(id: id, sectionID: section, title: title, unit: unit,
                                boundedPercentage: boundedPercentage, read: read))
        }
        add("cpu", "cpu-user", "CPU user", "%", { $0.metrics?.cpuBreakdown?.userPercent })
        add("cpu", "cpu-system", "CPU system", "%", { $0.metrics?.cpuBreakdown?.systemPercent })
        add("cpu", "cpu-iowait", "CPU I/O wait", "%", { $0.metrics?.cpuBreakdown?.ioWaitPercent })
        add("cpu", "cpu-steal", "CPU steal", "%", { $0.metrics?.cpuBreakdown?.stealPercent })
        add("cpu", "cpu-idle", "CPU idle", "%", { $0.metrics?.cpuBreakdown?.idlePercent })
        add("memory", "memory-cache", "Memory cache / buffers", "GiB", { $0.metrics?.memoryCacheBytes.map { $0 / 1_073_741_824 } })
        add("storage", "disk-used", "Storage used", "GiB", { $0.metrics?.diskUsedBytes.map { $0 / 1_073_741_824 } })
        for (index, minutes) in [(1, 5), (2, 15)] {
            add("load", "load-\(minutes)", "Load average (\(minutes) minutes)", "load", { point in
                guard let load = point.metrics?.loadAverage, load.indices.contains(index) else { return nil }
                return load[index]
            })
        }
        add("diskIO", "disk-utilization", "Disk I/O utilization", "%", { $0.metrics?.diskIO?.utilizationPercent })
        add("diskIO", "disk-read-time", "Disk read time", "%", { $0.metrics?.diskIO?.readTimePercent })
        add("diskIO", "disk-write-time", "Disk write time", "%", { $0.metrics?.diskIO?.writeTimePercent })
        // Weighted queue time can exceed 100%; do not clip it to utilization bounds.
        add("diskIO", "disk-weighted-io", "Weighted disk I/O", "%", boundedPercentage: false, { $0.metrics?.diskIO?.weightedIOPercent })
        let batteryIDs = Set(history.flatMap { $0.metrics?.batteriesPercent.keys.map { $0 } ?? [] })
        for id in batteryIDs.sorted() {
            add("battery", "battery:\(id)", id, "%", { $0.metrics?.batteriesPercent[id] })
        }
        return result
    }
}
