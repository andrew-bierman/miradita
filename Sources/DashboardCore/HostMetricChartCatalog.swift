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

        let needCPU = visibleSectionIDs.contains("cpu")
        let needMemory = visibleSectionIDs.contains("memory")
        let needNetwork = visibleSectionIDs.contains("network")
        let needDiskIO = visibleSectionIDs.contains("diskIO")
        let needBattery = visibleSectionIDs.contains("battery")

        var hasMaxCPU = false
        var hasMemoryARC = false
        var hasMaxMemoryUsed = false
        var hasMaxNetworkUpload = false
        var hasMaxNetworkDownload = false
        var hasMaxDiskRead = false
        var hasMaxDiskWrite = false
        var hasMaxDiskIO = false
        var batteryIDs = Set<String>()

        if needCPU || needMemory || needNetwork || needDiskIO || needBattery {
            for point in history {
                guard let metrics = point.metrics else { continue }
                if needCPU, !hasMaxCPU, metrics.maxCPUPercent != nil { hasMaxCPU = true }
                if needMemory {
                    if !hasMemoryARC, metrics.memoryARCBytes != nil { hasMemoryARC = true }
                    if !hasMaxMemoryUsed, metrics.maxMemoryUsedBytes != nil { hasMaxMemoryUsed = true }
                }
                if needNetwork {
                    if !hasMaxNetworkUpload, metrics.maxNetworkUploadBytesPerSecond != nil { hasMaxNetworkUpload = true }
                    if !hasMaxNetworkDownload, metrics.maxNetworkDownloadBytesPerSecond != nil { hasMaxNetworkDownload = true }
                }
                if needDiskIO {
                    if !hasMaxDiskRead, metrics.maxDiskReadBytesPerSecond != nil { hasMaxDiskRead = true }
                    if !hasMaxDiskWrite, metrics.maxDiskWriteBytesPerSecond != nil { hasMaxDiskWrite = true }
                    if !hasMaxDiskIO, metrics.maxDiskIO != nil { hasMaxDiskIO = true }
                }
                if needBattery {
                    for id in metrics.batteriesPercent.keys { batteryIDs.insert(id) }
                } else if (!needCPU || hasMaxCPU)
                    && (!needMemory || (hasMemoryARC && hasMaxMemoryUsed))
                    && (!needNetwork || (hasMaxNetworkUpload && hasMaxNetworkDownload))
                    && (!needDiskIO || (hasMaxDiskRead && hasMaxDiskWrite && hasMaxDiskIO)) {
                    break
                }
            }
        }

        add("cpu", "cpu-user", "CPU user", "%", { $0.metrics?.cpuBreakdown?.userPercent })
        add("cpu", "cpu-system", "CPU system", "%", { $0.metrics?.cpuBreakdown?.systemPercent })
        add("cpu", "cpu-iowait", "CPU I/O wait", "%", { $0.metrics?.cpuBreakdown?.ioWaitPercent })
        add("cpu", "cpu-steal", "CPU steal", "%", { $0.metrics?.cpuBreakdown?.stealPercent })
        add("cpu", "cpu-idle", "CPU idle", "%", { $0.metrics?.cpuBreakdown?.idlePercent })
        if hasMaxCPU {
            add("cpu", "cpu-max", "CPU peak", "%", { $0.metrics?.maxCPUPercent })
        }
        add("memory", "memory-cache", "Memory cache / buffers", "GiB", { $0.metrics?.memoryCacheBytes.map { $0 / 1_073_741_824 } })
        if hasMemoryARC {
            add("memory", "memory-zfs-arc", "Memory ZFS ARC", "GiB", { $0.metrics?.memoryARCBytes.map { $0 / 1_073_741_824 } })
        }
        if hasMaxMemoryUsed {
            add("memory", "memory-used-max", "Memory used peak", "GiB", { $0.metrics?.maxMemoryUsedBytes.map { $0 / 1_073_741_824 } })
        }
        add("storage", "disk-used", "Storage used", "GiB", { $0.metrics?.diskUsedBytes.map { $0 / 1_073_741_824 } })
        if hasMaxNetworkUpload {
            add("network", "upload-max", "Network upload peak", "MiB/s", { $0.metrics?.maxNetworkUploadBytesPerSecond.map { $0 / 1_048_576 } })
        }
        if hasMaxNetworkDownload {
            add("network", "download-max", "Network download peak", "MiB/s", { $0.metrics?.maxNetworkDownloadBytesPerSecond.map { $0 / 1_048_576 } })
        }
        if hasMaxDiskRead {
            add("diskIO", "disk-read-max", "Disk read peak", "MiB/s", { $0.metrics?.maxDiskReadBytesPerSecond.map { $0 / 1_048_576 } })
        }
        if hasMaxDiskWrite {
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
        if hasMaxDiskIO {
            add("diskIO", "disk-utilization-max", "Disk I/O utilization peak", "%", { $0.metrics?.maxDiskIO?.utilizationPercent })
            add("diskIO", "disk-read-time-max", "Disk read time peak", "%", { $0.metrics?.maxDiskIO?.readTimePercent })
            add("diskIO", "disk-write-time-max", "Disk write time peak", "%", { $0.metrics?.maxDiskIO?.writeTimePercent })
            add("diskIO", "disk-latency-read-max", "Read latency peak", "ms", { $0.metrics?.maxDiskIO?.readAwaitMilliseconds })
            add("diskIO", "disk-latency-write-max", "Write latency peak", "ms", { $0.metrics?.maxDiskIO?.writeAwaitMilliseconds })
            add("diskIO", "disk-weighted-io-max", "Weighted disk I/O peak", "%", boundedPercentage: false, { $0.metrics?.maxDiskIO?.weightedIOPercent })
        }
        for id in batteryIDs.sorted() {
            add("battery", "battery:\(id)", id, "%", { $0.metrics?.batteriesPercent[id] })
        }
        return result
    }
}
