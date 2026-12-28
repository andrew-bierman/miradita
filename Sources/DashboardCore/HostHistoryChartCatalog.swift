import Foundation

/// Shared choices for loaded host history. IDs remain stable across detail and dashboard.
public enum HostHistoryChartCatalog {
    public static let allSectionIDs: Set<String> = ["cpu", "memory", "swap", "storage", "network", "interfaces", "diskIO", "load", "temperatures", "filesystems", "gpu", "battery", "fans", "wifi", "containers", "system"]
    public static func series(history: [MetricPoint], visibleSectionIDs: Set<String>? = nil, locale: Locale = .current) -> [HostMetricChartDescriptor] {
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        var result = [HostMetricChartDescriptor(id: "cpu", sectionID: "cpu", title: String(localized: "CPU", locale: locale), unit: "%", boundedPercentage: true, read: { $0.cpu })]
        func add(_ section: String, _ id: String, _ title: String, _ unit: String,
                 _ read: @escaping @Sendable (MetricPoint) -> Double?, boundedPercentage: Bool? = nil) {
            guard visibleSectionIDs?.contains(section) ?? true else { return }
            result.append(HostMetricChartDescriptor(id: id, sectionID: section, title: title, unit: unit,
                boundedPercentage: boundedPercentage ?? (unit == "%"), read: read))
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
            add("interfaces", "interface-upload:\(id)", String(localized: "\(id) upload", locale: locale), "MiB/s", { $0.metrics?.networkInterfaces.first { $0.id == id }?.uploadBytesPerSecond.map { $0 / mib } })
            add("interfaces", "interface-download:\(id)", String(localized: "\(id) download", locale: locale), "MiB/s", { $0.metrics?.networkInterfaces.first { $0.id == id }?.downloadBytesPerSecond.map { $0 / mib } })
        }
        for id in Set(history.flatMap { $0.metrics?.fanRPM.keys.map { $0 } ?? [] }).sorted() {
            add("fans", "fan:\(id)", id, "RPM", { $0.metrics?.fanRPM[id] })
        }
        for id in Set(history.flatMap { $0.metrics?.wifiSignalDBm.keys.map { $0 } ?? [] }).sorted() {
            add("wifi", "wifi:\(id)", id, "dBm", { $0.metrics?.wifiSignalDBm[id] })
        }
        add("memory", "memory", String(localized: "Memory utilization", locale: locale), "%", { $0.memory })
        add("memory", "memory-used", String(localized: "Memory used", locale: locale), "GiB", { $0.metrics?.memoryUsedBytes.map { $0 / gib } })
        add("swap", "swap", String(localized: "Swap used", locale: locale), "GiB", { $0.metrics?.swapUsedBytes.map { $0 / gib } })
        add("storage", "disk", String(localized: "Storage utilization", locale: locale), "%", { $0.metrics?.diskPercent })
        add("network", "upload", String(localized: "Network upload", locale: locale), "MiB/s", { $0.metrics?.networkUploadBytesPerSecond.map { $0 / mib } })
        add("network", "download", String(localized: "Network download", locale: locale), "MiB/s", { $0.metrics?.networkDownloadBytesPerSecond.map { $0 / mib } })
        add("diskIO", "disk-read", String(localized: "Disk read", locale: locale), "MiB/s", { $0.metrics?.diskReadBytesPerSecond.map { $0 / mib } })
        add("diskIO", "disk-write", String(localized: "Disk write", locale: locale), "MiB/s", { $0.metrics?.diskWriteBytesPerSecond.map { $0 / mib } })
        add("load", "load", String(localized: "Load average (1 minute)", locale: locale), "load", { $0.metrics?.loadAverage?.first })
        let sensors = Set(history.flatMap { $0.metrics?.temperaturesCelsius.keys.map { $0 } ?? [] })
        for sensor in sensors.sorted() { add("temperatures", "temperature:\(sensor)", sensor, "°C", { $0.metrics?.temperaturesCelsius[sensor] }) }
        let gpus = Dictionary(history.flatMap { $0.metrics?.gpus ?? [] }.map { ($0.id, $0.name) }, uniquingKeysWith: { _, latest in latest })
        for id in gpus.keys.sorted() {
            let name = gpus[id] ?? id
            add("gpu", "gpu:\(id)", String(localized: "\(name) utilization", locale: locale), "%", { $0.metrics?.gpus.first { $0.id == id }?.usagePercent })
            add("gpu", "gpu-memory:\(id)", String(localized: "\(name) memory used", locale: locale), "GiB", { $0.metrics?.gpus.first { $0.id == id }?.memoryUsedBytes.map { $0 / gib } })
            add("gpu", "gpu-power:\(id)", String(localized: "\(name) power", locale: locale), "W", { $0.metrics?.gpus.first { $0.id == id }?.powerWatts })
            if history.contains(where: { point in point.metrics?.gpus.first { $0.id == id }?.packagePowerWatts != nil }) {
                add("gpu", "gpu-package-power:\(id)", String(localized: "\(name) package power", locale: locale), "W", { $0.metrics?.gpus.first { $0.id == id }?.packagePowerWatts })
            }
            let engines = Set(history.flatMap { point in point.metrics?.gpus.first { $0.id == id }?.engines.keys.map { $0 } ?? [] })
            for engine in engines.sorted() {
                add("gpu", "gpu-engine:\(id):\(engine)", String(localized: "\(name) \(engine)", locale: locale), "%", { $0.metrics?.gpus.first { $0.id == id }?.engines[engine] })
            }
        }
        let filesystems = Set(history.flatMap { $0.metrics?.filesystems.map(\.id) ?? [] })
        for id in filesystems.sorted() {
            add("filesystems", "filesystem-used:\(id)", String(localized: "\(id) used", locale: locale), "GiB", { hostFilesystem(id, in: $0)?.usedBytes.map { $0 / gib } })
            add("filesystems", "filesystem-read:\(id)", String(localized: "\(id) read", locale: locale), "MiB/s", { hostFilesystem(id, in: $0)?.readBytesPerSecond.map { $0 / mib } })
            add("filesystems", "filesystem-write:\(id)", String(localized: "\(id) write", locale: locale), "MiB/s", { hostFilesystem(id, in: $0)?.writeBytesPerSecond.map { $0 / mib } })
            if history.contains(where: { hostFilesystem(id, in: $0)?.totalReadBytes != nil }) {
                add("filesystems", "filesystem-total-read:\(id)", String(localized: "\(id) total read", locale: locale), "GiB", { hostFilesystem(id, in: $0)?.totalReadBytes.map { $0 / gib } })
            }
            if history.contains(where: { hostFilesystem(id, in: $0)?.totalWriteBytes != nil }) {
                add("filesystems", "filesystem-total-write:\(id)", String(localized: "\(id) total written", locale: locale), "GiB", { hostFilesystem(id, in: $0)?.totalWriteBytes.map { $0 / gib } })
            }
            if history.contains(where: { hostFilesystem(id, in: $0)?.diskIO != nil }) {
                add("filesystems", "filesystem-utilization:\(id)", String(localized: "\(id) I/O utilization", locale: locale), "%", { hostFilesystem(id, in: $0)?.diskIO?.utilizationPercent })
                add("filesystems", "filesystem-read-time:\(id)", String(localized: "\(id) read time", locale: locale), "%", { hostFilesystem(id, in: $0)?.diskIO?.readTimePercent })
                add("filesystems", "filesystem-write-time:\(id)", String(localized: "\(id) write time", locale: locale), "%", { hostFilesystem(id, in: $0)?.diskIO?.writeTimePercent })
                add("filesystems", "filesystem-latency-read:\(id)", String(localized: "\(id) read latency", locale: locale), "ms", { hostFilesystem(id, in: $0)?.diskIO?.readAwaitMilliseconds })
                add("filesystems", "filesystem-latency-write:\(id)", String(localized: "\(id) write latency", locale: locale), "ms", { hostFilesystem(id, in: $0)?.diskIO?.writeAwaitMilliseconds })
                add("filesystems", "filesystem-weighted-io:\(id)", String(localized: "\(id) weighted I/O", locale: locale), "%", { hostFilesystem(id, in: $0)?.diskIO?.weightedIOPercent }, boundedPercentage: false)
            }
            if history.contains(where: { hostFilesystem(id, in: $0)?.maxReadBytesPerSecond != nil }) {
                add("filesystems", "filesystem-read-max:\(id)", String(localized: "\(id) read peak", locale: locale), "MiB/s", { hostFilesystem(id, in: $0)?.maxReadBytesPerSecond.map { $0 / mib } })
            }
            if history.contains(where: { hostFilesystem(id, in: $0)?.maxWriteBytesPerSecond != nil }) {
                add("filesystems", "filesystem-write-max:\(id)", String(localized: "\(id) write peak", locale: locale), "MiB/s", { hostFilesystem(id, in: $0)?.maxWriteBytesPerSecond.map { $0 / mib } })
            }
            if history.contains(where: { hostFilesystem(id, in: $0)?.maxDiskIO != nil }) {
                add("filesystems", "filesystem-utilization-max:\(id)", String(localized: "\(id) I/O utilization peak", locale: locale), "%", { hostFilesystem(id, in: $0)?.maxDiskIO?.utilizationPercent })
                add("filesystems", "filesystem-read-time-max:\(id)", String(localized: "\(id) read time peak", locale: locale), "%", { hostFilesystem(id, in: $0)?.maxDiskIO?.readTimePercent })
                add("filesystems", "filesystem-write-time-max:\(id)", String(localized: "\(id) write time peak", locale: locale), "%", { hostFilesystem(id, in: $0)?.maxDiskIO?.writeTimePercent })
                add("filesystems", "filesystem-latency-read-max:\(id)", String(localized: "\(id) read latency peak", locale: locale), "ms", { hostFilesystem(id, in: $0)?.maxDiskIO?.readAwaitMilliseconds })
                add("filesystems", "filesystem-latency-write-max:\(id)", String(localized: "\(id) write latency peak", locale: locale), "ms", { hostFilesystem(id, in: $0)?.maxDiskIO?.writeAwaitMilliseconds })
                add("filesystems", "filesystem-weighted-io-max:\(id)", String(localized: "\(id) weighted I/O peak", locale: locale), "%", { hostFilesystem(id, in: $0)?.maxDiskIO?.weightedIOPercent }, boundedPercentage: false)
            }
        }
        // ZFS pools are carried with the root storage metrics. Pools that opted out of usage or I/O charts are omitted.
        var latestPools: [String: ZFSPoolMetrics] = [:]
        for point in history.sorted(by: { $0.date < $1.date }) {
            for pool in point.metrics?.zfsPools ?? [] { latestPools[pool.id] = pool }
        }
        for id in latestPools.keys.sorted() {
            guard let pool = latestPools[id] else { continue }
            let name = pool.name
            if !pool.hideUsage {
                add("storage", "pool-total:\(id)", String(localized: "\(name) total", locale: locale), "GiB", { point in point.metrics?.zfsPools.first { $0.id == id }?.totalBytes.map { $0 / gib } })
                add("storage", "pool-used:\(id)", String(localized: "\(name) used", locale: locale), "GiB", { point in point.metrics?.zfsPools.first { $0.id == id }?.usedBytes.map { $0 / gib } })
            }
            if !pool.hideIO {
                add("storage", "pool-read:\(id)", String(localized: "\(name) read", locale: locale), "MiB/s", { point in point.metrics?.zfsPools.first { $0.id == id }?.readBytesPerSecond.map { $0 / mib } })
                add("storage", "pool-write:\(id)", String(localized: "\(name) write", locale: locale), "MiB/s", { point in point.metrics?.zfsPools.first { $0.id == id }?.writeBytesPerSecond.map { $0 / mib } })
            }
        }
        let containers = Set(history.flatMap { $0.metrics?.containers.map(\.name) ?? [] })
        for name in containers.sorted() {
            add("containers", "container-cpu:\(name)", String(localized: "\(name) CPU", locale: locale), "%", { hostContainer(name, in: $0)?.cpuPercent })
            add("containers", "container-memory:\(name)", String(localized: "\(name) memory used", locale: locale), "GiB", { hostContainer(name, in: $0)?.memoryBytes.map { $0 / gib } })
            add("containers", "container-upload:\(name)", String(localized: "\(name) upload", locale: locale), "MiB/s", { hostContainer(name, in: $0)?.networkUploadBytesPerSecond.map { $0 / mib } })
            add("containers", "container-download:\(name)", String(localized: "\(name) download", locale: locale), "MiB/s", { hostContainer(name, in: $0)?.networkDownloadBytesPerSecond.map { $0 / mib } })
            add("containers", "container-network:\(name)", String(localized: "\(name) network total", locale: locale), "MiB/s", { point in
                guard let item = hostContainer(name, in: point) else { return nil }
                guard let upload = item.networkUploadBytesPerSecond,
                      let download = item.networkDownloadBytesPerSecond else { return nil }
                return (upload + download) / mib
            })
        }
        for metric in HostMetricChartCatalog.additionalSeries(history: history, visibleSectionIDs: visibleSectionIDs ?? allSectionIDs) {
            result.append(HostMetricChartDescriptor(id: metric.id, sectionID: metric.sectionID,
                title: String(localized: "\(metric.title)", locale: locale),
                unit: metric.unit, boundedPercentage: metric.unit == "%" && metric.boundedPercentage, read: metric.read))
        }
        return result
    }
}

private func hostFilesystem(_ id: String, in point: MetricPoint) -> FilesystemMetrics? {
    point.metrics?.filesystems.first { $0.id == id }
}
private func hostContainer(_ name: String, in point: MetricPoint) -> ContainerMetrics? {
    point.metrics?.containers.first { $0.name == name }
}
