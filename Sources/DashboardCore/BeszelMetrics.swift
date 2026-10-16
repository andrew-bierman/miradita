import Foundation

/// Values belong to the history sample's timestamp. Capacities use bytes,
/// transfer rates bytes/second, temperature Celsius, utilization percent.
public struct HostMetrics: Sendable {
    public var memoryTotalBytes: Double?
    public var memoryUsedBytes: Double?
    public var memoryCacheBytes: Double?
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
}
public struct FilesystemMetrics: Identifiable, Sendable {
    public let id: String
    public let totalBytes: Double?
    public let usedBytes: Double?
    public let readBytesPerSecond: Double?
    public let writeBytesPerSecond: Double?
}
public struct GPUMetrics: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let usagePercent: Double?
    public let memoryUsedBytes: Double?
    public let memoryTotalBytes: Double?
    public let powerWatts: Double?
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
public enum BatteryChargeState: Int, Sendable {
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

    struct Filesystem: Decodable {
        let d: Double?, du: Double?, r: Double?, w: Double?, rb: Double?, wb: Double?
    }
    struct GPU: Decodable {
        let n: String?, u: Double?, mu: Double?, mt: Double?, p: Double?
    }

    var metrics: HostMetrics {
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        var result = HostMetrics(
            memoryTotalBytes: scaled(m, by: gib), memoryUsedBytes: scaled(mu, by: gib),
            memoryCacheBytes: scaled(mb, by: gib), swapTotalBytes: scaled(s, by: gib),
            swapUsedBytes: scaled(su, by: gib), diskTotalBytes: scaled(d, by: gib),
            diskUsedBytes: scaled(du, by: gib), diskPercent: nonnegative(dp),
            networkUploadBytesPerSecond: pair(b, at: 0) ?? scaled(ns, by: mib),
            networkDownloadBytesPerSecond: pair(b, at: 1) ?? scaled(nr, by: mib),
            diskReadBytesPerSecond: pair(dio, at: 0) ?? scaled(dr, by: mib),
            diskWriteBytesPerSecond: pair(dio, at: 1) ?? scaled(dw, by: mib),
            loadAverage: validLoadAverage(la),
            temperaturesCelsius: (t ?? [:]).filter { $0.value.isFinite },
            filesystems: (efs ?? [:]).sorted { $0.key < $1.key }.map { key, fs in
                FilesystemMetrics(id: key, totalBytes: scaled(fs.d, by: gib), usedBytes: scaled(fs.du, by: gib),
                    readBytesPerSecond: nonnegative(fs.rb) ?? scaled(fs.r, by: mib),
                    writeBytesPerSecond: nonnegative(fs.wb) ?? scaled(fs.w, by: mib))
            },
            gpus: (g ?? [:]).sorted { $0.key < $1.key }.map { key, gpu in
                GPUMetrics(id: key, name: gpu.n ?? key, usagePercent: nonnegative(gpu.u),
                    memoryUsedBytes: scaled(gpu.mu, by: mib), memoryTotalBytes: scaled(gpu.mt, by: mib),
                    powerWatts: nonnegative(gpu.p))
            })
        result.cpuCoreUsagePercent = cpus.map { $0.map { nonnegative($0) } }
        if let cpub, cpub.count == 5 {
            result.cpuBreakdown = CPUBreakdown(userPercent: nonnegative(cpub[0]), systemPercent: nonnegative(cpub[1]),
                ioWaitPercent: nonnegative(cpub[2]), stealPercent: nonnegative(cpub[3]), idlePercent: nonnegative(cpub[4]))
        }
        result.networkInterfaces = (ni ?? [:]).sorted { $0.key < $1.key }.compactMap { key, values in
            guard values.count == 4 else { return nil }
            return NetworkInterfaceMetrics(id: key, uploadBytesPerSecond: nonnegative(values[0]),
                downloadBytesPerSecond: nonnegative(values[1]), totalUploadBytes: nonnegative(values[2]), totalDownloadBytes: nonnegative(values[3]))
        }
        if let dios, dios.count == 6 {
            result.diskIO = DiskIOMetrics(readTimePercent: nonnegative(dios[0]), writeTimePercent: nonnegative(dios[1]),
                utilizationPercent: nonnegative(dios[2]), readAwaitMilliseconds: nonnegative(dios[3]),
                writeAwaitMilliseconds: nonnegative(dios[4]), weightedIOPercent: nonnegative(dios[5]))
        }
        result.diskTotalReadBytes = pair(diot, at: 0)
        result.diskTotalWriteBytes = pair(diot, at: 1)
        result.fanRPM = (f ?? [:]).filter { nonnegative($0.value) != nil }
        result.wifiSignalDBm = (wf ?? [:]).filter { $0.value.isFinite }
        result.batteriesPercent = (bats ?? [:]).filter { nonnegative($0.value) != nil && $0.value <= 100 }
        if let bat, bat.count == 2 {
            if let percent = nonnegative(bat[0]), percent <= 100 { result.batteryPercent = percent }
            if bat[1].isFinite, (0...5).contains(bat[1]), bat[1].rounded() == bat[1] {
                result.batteryState = BatteryChargeState(rawValue: Int(bat[1]))
            }
        }
        return result
    }
}
