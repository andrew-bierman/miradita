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
                 boundedPercentage: Bool? = nil, _ read: @escaping @Sendable (MetricPoint) -> Double?) {
            guard visibleSectionIDs.contains(section) else { return }
            result.append(.init(id: id, sectionID: section, title: title, unit: unit,
                                boundedPercentage: boundedPercentage ?? (unit == "%"), read: read))
        }
        add("cpu", "cpu-user", "CPU user", "%", { $0.metrics?.cpuBreakdown?.userPercent })
        add("cpu", "cpu-system", "CPU system", "%", { $0.metrics?.cpuBreakdown?.systemPercent })
        add("cpu", "cpu-iowait", "CPU I/O wait", "%", { $0.metrics?.cpuBreakdown?.ioWaitPercent })
        add("cpu", "cpu-steal", "CPU steal", "%", { $0.metrics?.cpuBreakdown?.stealPercent })
        add("cpu", "cpu-idle", "CPU idle", "%", { $0.metrics?.cpuBreakdown?.idlePercent })
        if history.contains(where: { $0.metrics?.maxCPUPercent != nil }) {
            add("cpu", "cpu-max", "CPU peak", "%", { $0.metrics?.maxCPUPercent })
        }
        add("memory", "memory-cache", "Memory cache / buffers", "GiB", { $0.metrics?.memoryCacheBytes.map { $0 / 1_073_741_824 } })
        if history.contains(where: { $0.metrics?.memoryARCBytes != nil }) {
            add("memory", "memory-zfs-arc", "Memory ZFS ARC", "GiB", { $0.metrics?.memoryARCBytes.map { $0 / 1_073_741_824 } })
        }
        if history.contains(where: { $0.metrics?.maxMemoryUsedBytes != nil }) {
            add("memory", "memory-used-max", "Memory used peak", "GiB", { $0.metrics?.maxMemoryUsedBytes.map { $0 / 1_073_741_824 } })
        }
        add("storage", "disk-used", "Storage used", "GiB", { $0.metrics?.diskUsedBytes.map { $0 / 1_073_741_824 } })
        if history.contains(where: { $0.metrics?.maxNetworkUploadBytesPerSecond != nil }) {
            add("network", "upload-max", "Network upload peak", "MiB/s", { $0.metrics?.maxNetworkUploadBytesPerSecond.map { $0 / 1_048_576 } })
        }
        if history.contains(where: { $0.metrics?.maxNetworkDownloadBytesPerSecond != nil }) {
            add("network", "download-max", "Network download peak", "MiB/s", { $0.metrics?.maxNetworkDownloadBytesPerSecond.map { $0 / 1_048_576 } })
        }
        if history.contains(where: { $0.metrics?.maxDiskReadBytesPerSecond != nil }) {
            add("diskIO", "disk-read-max", "Disk read peak", "MiB/s", { $0.metrics?.maxDiskReadBytesPerSecond.map { $0 / 1_048_576 } })
        }
        if history.contains(where: { $0.metrics?.maxDiskWriteBytesPerSecond != nil }) {
            add("diskIO", "disk-write-max", "Disk write peak", "MiB/s", { $0.metrics?.maxDiskWriteBytesPerSecond.map { $0 / 1_048_576 } })
        }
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
        if history.contains(where: { $0.metrics?.maxDiskIO != nil }) {
            add("diskIO", "disk-utilization-max", "Disk I/O utilization peak", "%", { $0.metrics?.maxDiskIO?.utilizationPercent })
            add("diskIO", "disk-read-time-max", "Disk read time peak", "%", { $0.metrics?.maxDiskIO?.readTimePercent })
            add("diskIO", "disk-write-time-max", "Disk write time peak", "%", { $0.metrics?.maxDiskIO?.writeTimePercent })
            add("diskIO", "disk-latency-read-max", "Read latency peak", "ms", { $0.metrics?.maxDiskIO?.readAwaitMilliseconds })
            add("diskIO", "disk-latency-write-max", "Write latency peak", "ms", { $0.metrics?.maxDiskIO?.writeAwaitMilliseconds })
            add("diskIO", "disk-weighted-io-max", "Weighted disk I/O peak", "%", boundedPercentage: false, { $0.metrics?.maxDiskIO?.weightedIOPercent })
        }
        let batteryIDs = Set(history.flatMap { $0.metrics?.batteriesPercent.keys.map { $0 } ?? [] })
        for id in batteryIDs.sorted() {
            add("battery", "battery:\(id)", id, "%", { $0.metrics?.batteriesPercent[id] })
        }
        return result
    }
}
