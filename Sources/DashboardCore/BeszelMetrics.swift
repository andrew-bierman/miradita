import Foundation

/// Values belong to the history sample's timestamp. Capacities use bytes,
/// transfer rates bytes/second, temperature Celsius, utilization percent.
public struct HostMetrics: Sendable {
    public var memoryTotalBytes: Double?
    public var memoryUsedBytes: Double?
    public var memoryCacheBytes: Double?
    public var memoryARCBytes: Double?
    public var swapTotalBytes: Double?
    public var swapUsedBytes: Double?
    public var diskTotalBytes: Double?
    public var diskUsedBytes: Double?
    public var diskPercent: Double?
    public var networkUploadBytesPerSecond: Double?
    public var networkDownloadBytesPerSecond: Double?
    public var diskReadBytesPerSecond: Double?
    public var diskWriteBytesPerSecond: Double?
    public var loadAverage: [Double]?
    public var temperaturesCelsius: [String: Double] = [:]
    public var filesystems: [FilesystemMetrics] = []
    public var gpus: [GPUMetrics] = []
    public var cpuCoreUsagePercent: [Double?]?
    public var cpuBreakdown: CPUBreakdown?
    public var networkInterfaces: [NetworkInterfaceMetrics] = []
    public var diskIO: DiskIOMetrics?
    public var diskTotalReadBytes: Double?
    public var diskTotalWriteBytes: Double?
    public var fanRPM: [String: Double] = [:]
    public var wifiSignalDBm: [String: Double] = [:]
    public var batteryPercent: Double?
    public var batteryState: BatteryChargeState?
    public var batteriesPercent: [String: Double] = [:]
    /// Peak values Beszel computes while averaging longer records. Absent from live one-minute samples.
    public var maxCPUPercent: Double?
    public var maxMemoryUsedBytes: Double?
    public var maxNetworkUploadBytesPerSecond: Double?
    public var maxNetworkDownloadBytesPerSecond: Double?
    public var maxDiskReadBytesPerSecond: Double?
    public var maxDiskWriteBytesPerSecond: Double?
    public var maxDiskIO: DiskIOMetrics?
    public var zfsPools: [ZFSPoolMetrics] = []
    /// From Beszel's separate container_stats collection; empty when the agent reports no containers.
    public var containers: [ContainerMetrics] = []
}
public struct FilesystemMetrics: Identifiable, Sendable {
    public let id: String
    public let totalBytes: Double?
    public let usedBytes: Double?
    public let readBytesPerSecond: Double?
    public let writeBytesPerSecond: Double?
    public var totalReadBytes: Double? = nil
    public var totalWriteBytes: Double? = nil
    public var diskIO: DiskIOMetrics? = nil
    public var maxReadBytesPerSecond: Double? = nil
    public var maxWriteBytesPerSecond: Double? = nil
    public var maxDiskIO: DiskIOMetrics? = nil
}
public struct GPUMetrics: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let usagePercent: Double?
    public let memoryUsedBytes: Double?
    public let memoryTotalBytes: Double?
    public let powerWatts: Double?
    public var packagePowerWatts: Double? = nil
    public var engines: [String: Double] = [:]
}
public struct ZFSPoolMetrics: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let totalBytes: Double?
    public let usedBytes: Double?
    public let readBytesPerSecond: Double?
    public let writeBytesPerSecond: Double?
    public let health: String?
    public let hideUsage: Bool
    public let hideIO: Bool
    public let rawCapacity: Bool
}
public struct ContainerMetrics: Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let cpuPercent: Double?
    public let memoryBytes: Double?
    public let networkUploadBytesPerSecond: Double?
    public let networkDownloadBytesPerSecond: Double?
}

public struct CPUBreakdown: Sendable {
    public let userPercent: Double?
    public let systemPercent: Double?
    public let ioWaitPercent: Double?
    public let stealPercent: Double?
    public let idlePercent: Double?
}
public struct NetworkInterfaceMetrics: Identifiable, Sendable {
    public let id: String
    public let uploadBytesPerSecond: Double?
    public let downloadBytesPerSecond: Double?
    public let totalUploadBytes: Double?
    public let totalDownloadBytes: Double?
}
public struct DiskIOMetrics: Sendable {
    public let readTimePercent: Double?
    public let writeTimePercent: Double?
    public let utilizationPercent: Double?
    public let readAwaitMilliseconds: Double?
    public let writeAwaitMilliseconds: Double?
    public let weightedIOPercent: Double?
}
public enum BatteryChargeState: Int, Sendable, Equatable, Hashable {
    case unknown = 0, empty, full, charging, discharging, idle
}

func nonnegative(_ value: Double?) -> Double? {
    guard let value, value.isFinite, value >= 0 else { return nil }
    return value
}
func validLoadAverage(_ values: [Double]?) -> [Double]? {
    guard let values, values.count == 3, values.allSatisfy({ nonnegative($0) != nil }) else { return nil }
    return values
}
private func scaled(_ value: Double?, by factor: Double) -> Double? {
    nonnegative(value).flatMap { nonnegative($0 * factor) }
}
private func pair(_ values: [Double]?, at index: Int) -> Double? {
    guard let values, values.count == 2 else { return nil }
    return nonnegative(values[index])
}
func diskIOMetrics(_ values: [Double]?) -> DiskIOMetrics? {
    guard let values, values.count == 6 else { return nil }
    return DiskIOMetrics(readTimePercent: nonnegative(values[0]), writeTimePercent: nonnegative(values[1]),
        utilizationPercent: nonnegative(values[2]), readAwaitMilliseconds: nonnegative(values[3]),
        writeAwaitMilliseconds: nonnegative(values[4]), weightedIOPercent: nonnegative(values[5]))
}

private func filterDictionary<Value>(
    _ dictionary: [String: Value]?,
    where predicate: (Value) -> Bool
) -> [String: Value] {
    guard let dictionary, !dictionary.isEmpty else { return [:] }
    if dictionary.values.allSatisfy(predicate) { return dictionary }
    return dictionary.filter { predicate($0.value) }
}

private func trimmedNonEmpty(_ string: String?) -> String? {
    guard let string, !string.isEmpty else { return nil }
    let utf8 = string.utf8
    if let first = utf8.first, let last = utf8.last,
       first >= 0x21 && first <= 0x7E && last >= 0x21 && last <= 0x7E {
        return string
    }
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

private func sortedEntries<Value>(_ dictionary: [String: Value]) -> [(key: String, value: Value)] {
    if dictionary.count == 1, let only = dictionary.first {
        return [(only.key, only.value)]
    }
    return dictionary.sorted { $0.key < $1.key }
}

/// Wire keys from Beszel v0.21.0 system.Stats. Legacy rates are MiB/s;
/// native b and dio pairs take precedence, including an explicit zero.
struct BeszelStats: Decodable {
    let cpu: Double?, mp: Double?
    let m: Double?, mu: Double?, mb: Double?, s: Double?, su: Double?
    let d: Double?, du: Double?, dp: Double?
    let ns: Double?, nr: Double?, dr: Double?, dw: Double?
    let b: [Double]?, dio: [Double]?, la: [Double]?
    let t: [String: Double]?
    let efs: [String: Filesystem]?
    let g: [String: GPU]?
    let cpus: [Double]?, cpub: [Double]?, dios: [Double]?, diot: [Double]?, bat: [Double]?
    let ni: [String: [Double]]?
    let f: [String: Double]?, wf: [String: Double]?, bats: [String: Double]?
    let mz: Double?, cpum: Double?, mm: Double?, drm: Double?, dwm: Double?, nsm: Double?, nrm: Double?
    let bm: [Double]?, diom: [Double]?, diosm: [Double]?, z: [String: ZFSPool]?

    struct Filesystem: Decodable {
        let d: Double?, du: Double?, r: Double?, w: Double?, rb: Double?, wb: Double?
        let tr: Double?, tw: Double?, rm: Double?, wm: Double?, rbm: Double?, wbm: Double?
        let dios: [Double]?, diosm: [Double]?
    }
    struct GPU: Decodable {
        let n: String?, u: Double?, mu: Double?, mt: Double?, p: Double?
        let e: [String: Double]?, pp: Double?
    }
    struct ZFSPool: Decodable {
        let n: String?, hu: Bool?, hi: Bool?, raw: Bool?
        let d: Double?, du: Double?, rb: Double?, wb: Double?, h: String?
    }

    var metrics: HostMetrics {
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        var result = HostMetrics(
            memoryTotalBytes: scaled(m, by: gib), memoryUsedBytes: scaled(mu, by: gib),
            memoryCacheBytes: scaled(mb, by: gib), memoryARCBytes: scaled(mz, by: gib),
            swapTotalBytes: scaled(s, by: gib),
            swapUsedBytes: scaled(su, by: gib), diskTotalBytes: scaled(d, by: gib),
            diskUsedBytes: scaled(du, by: gib), diskPercent: nonnegative(dp),
            networkUploadBytesPerSecond: pair(b, at: 0) ?? scaled(ns, by: mib),
            networkDownloadBytesPerSecond: pair(b, at: 1) ?? scaled(nr, by: mib),
            diskReadBytesPerSecond: pair(dio, at: 0) ?? scaled(dr, by: mib),
            diskWriteBytesPerSecond: pair(dio, at: 1) ?? scaled(dw, by: mib),
            loadAverage: validLoadAverage(la),
            temperaturesCelsius: filterDictionary(t) { $0.isFinite })
        if let efs, !efs.isEmpty {
            result.filesystems = sortedEntries(efs).map { key, fs in
                var item = FilesystemMetrics(id: key, totalBytes: scaled(fs.d, by: gib), usedBytes: scaled(fs.du, by: gib),
                    readBytesPerSecond: nonnegative(fs.rb) ?? scaled(fs.r, by: mib),
                    writeBytesPerSecond: nonnegative(fs.wb) ?? scaled(fs.w, by: mib))
                item.totalReadBytes = nonnegative(fs.tr)
                item.totalWriteBytes = nonnegative(fs.tw)
                item.diskIO = diskIOMetrics(fs.dios)
                item.maxReadBytesPerSecond = nonnegative(fs.rbm) ?? scaled(fs.rm, by: mib)
                item.maxWriteBytesPerSecond = nonnegative(fs.wbm) ?? scaled(fs.wm, by: mib)
                item.maxDiskIO = diskIOMetrics(fs.diosm)
                return item
            }
        }
        if let g, !g.isEmpty {
            result.gpus = sortedEntries(g).map { key, gpu in
                var item = GPUMetrics(id: key, name: gpu.n ?? key, usagePercent: nonnegative(gpu.u),
                    memoryUsedBytes: scaled(gpu.mu, by: mib), memoryTotalBytes: scaled(gpu.mt, by: mib),
                    powerWatts: nonnegative(gpu.p))
                item.packagePowerWatts = nonnegative(gpu.pp)
                item.engines = filterDictionary(gpu.e) { nonnegative($0) != nil }
                return item
            }
        }
        result.cpuCoreUsagePercent = cpus.map { $0.map { nonnegative($0) } }
        if let cpub, cpub.count == 5 {
            result.cpuBreakdown = CPUBreakdown(userPercent: nonnegative(cpub[0]), systemPercent: nonnegative(cpub[1]),
                ioWaitPercent: nonnegative(cpub[2]), stealPercent: nonnegative(cpub[3]), idlePercent: nonnegative(cpub[4]))
        }
        if let ni, !ni.isEmpty {
            result.networkInterfaces = sortedEntries(ni).compactMap { key, values in
                guard values.count == 4 else { return nil }
                return NetworkInterfaceMetrics(id: key, uploadBytesPerSecond: nonnegative(values[0]),
                    downloadBytesPerSecond: nonnegative(values[1]), totalUploadBytes: nonnegative(values[2]), totalDownloadBytes: nonnegative(values[3]))
            }
        }
        result.diskIO = diskIOMetrics(dios)
        result.maxDiskIO = diskIOMetrics(diosm)
        result.maxCPUPercent = nonnegative(cpum)
        result.maxMemoryUsedBytes = scaled(mm, by: gib)
        result.maxNetworkUploadBytesPerSecond = pair(bm, at: 0) ?? scaled(nsm, by: mib)
        result.maxNetworkDownloadBytesPerSecond = pair(bm, at: 1) ?? scaled(nrm, by: mib)
        result.maxDiskReadBytesPerSecond = pair(diom, at: 0) ?? scaled(drm, by: mib)
        result.maxDiskWriteBytesPerSecond = pair(diom, at: 1) ?? scaled(dwm, by: mib)
        if let z, !z.isEmpty {
            result.zfsPools = sortedEntries(z).map { key, pool in
                ZFSPoolMetrics(id: key, name: trimmedNonEmpty(pool.n) ?? key,
                    totalBytes: scaled(pool.d, by: gib), usedBytes: scaled(pool.du, by: gib),
                    readBytesPerSecond: nonnegative(pool.rb), writeBytesPerSecond: nonnegative(pool.wb),
                    health: trimmedNonEmpty(pool.h), hideUsage: pool.hu ?? false, hideIO: pool.hi ?? false,
                    rawCapacity: pool.raw ?? false)
            }
        }
        result.diskTotalReadBytes = pair(diot, at: 0)
        result.diskTotalWriteBytes = pair(diot, at: 1)
        result.fanRPM = filterDictionary(f) { nonnegative($0) != nil }
        result.wifiSignalDBm = filterDictionary(wf) { $0.isFinite }
        result.batteriesPercent = filterDictionary(bats) { nonnegative($0) != nil && $0 <= 100 }
        if let bat, bat.count == 2 {
            if let percent = nonnegative(bat[0]), percent <= 100 { result.batteryPercent = percent }
            if bat[1].isFinite, (0...5).contains(bat[1]), bat[1].rounded() == bat[1] {
                result.batteryState = BatteryChargeState(rawValue: Int(bat[1]))
            }
        }
        return result
    }
}
struct ContainerStatsRecord: Decodable {
    let created: String?
    let stats: [BeszelContainerStats]?
}
struct BeszelContainerStats: Decodable {
    let n: String?, c: Double?, m: Double?, ns: Double?, nr: Double?, b: [Double]?
    var metrics: ContainerMetrics? {
        guard let name = trimmedNonEmpty(n) else { return nil }
        let mib = 1_048_576.0
        return ContainerMetrics(name: name, cpuPercent: nonnegative(c),
            memoryBytes: scaled(m, by: mib),
            networkUploadBytesPerSecond: pair(b, at: 0) ?? scaled(ns, by: mib),
            networkDownloadBytesPerSecond: pair(b, at: 1) ?? scaled(nr, by: mib))
    }
}
func containerMetrics(from records: [BeszelContainerStats]) -> [ContainerMetrics] {
    guard !records.isEmpty else { return [] }
    var result: [ContainerMetrics] = []
    result.reserveCapacity(records.count)
    for record in records {
        if let metric = record.metrics {
            result.append(metric)
        }
    }
    if result.count > 1 {
        result.sort { $0.name < $1.name }
    }
    return result
}
