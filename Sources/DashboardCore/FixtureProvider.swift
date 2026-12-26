import Foundation
public enum DemoScenario: String, CaseIterable, Identifiable, Sendable {
    case healthy = "Healthy", down = "Host down", stale = "Stale", error = "Connection error", empty = "No hosts"
    public var id: String { rawValue }
}
public struct FixtureProvider: DashboardProvider {
    public let scenario: DemoScenario
    public let now: Date
    public init(scenario: DemoScenario = .healthy, now: Date = Date(timeIntervalSince1970: 1_792_065_600)) {
        self.scenario = scenario
        self.now = now
    }
    public func fetch() async throws -> [HostSnapshot] {
        if scenario == .error { throw DashboardError.unavailable }
        if scenario == .empty { return [] }
        return ["Server", "Workstation"].enumerated().map { index, name in
            let sample = now.addingTimeInterval(scenario == .stale ? -600 : 0)
            let history = (0..<30).map { tick in
                MetricPoint(date: sample.addingTimeInterval(Double(tick - 29) * 60), cpu: 23 + Double(index * 10) + sin(Double(tick) / 3) * 12, memory: 42 + Double(index * 14) + cos(Double(tick) / 5) * 4, metrics: Self.metrics(index: index, tick: tick))
            }
            return HostSnapshot(id: "fixture-\(index)", name: name, status: scenario == .down && index == 1 ? "down" : "up", sampledAt: sample, cpu: 23 + Double(index * 10), memory: 42 + Double(index * 14), disk: 38 + Double(index * 20), bytesPerSecond: Double(2 + index) * 1_048_576, history: history, metrics: history.last?.metrics, uptimeSeconds: 172_800, agentVersion: "0.21.0", loadAverage: [0.8, 0.6, 0.4],
                                archive: FixtureArchive(index: index, latest: sample))
        }
    }
    public func alerts() async throws -> [HubAlert] {
        guard scenario == .down else { return [] }
        return [HubAlert(id: "sample-status", hostID: "fixture-1", name: "Status", value: nil, startedAt: now.addingTimeInterval(-600), isActive: true),
                HubAlert(id: "sample-cpu", hostID: "fixture-0", name: "CPU", value: 88, startedAt: now.addingTimeInterval(-18_000),
                         endedAt: now.addingTimeInterval(-16_200), isActive: false)]
    }
    static func metrics(index: Int, tick: Int) -> HostMetrics {
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        let wave = 1 + sin(Double(tick) / 3) * 0.3
        var metrics = HostMetrics(memoryTotalBytes: 16 * gib, memoryUsedBytes: Double(7 + index) * gib,
            memoryCacheBytes: 2 * gib, swapTotalBytes: 2 * gib, swapUsedBytes: 0,
            diskTotalBytes: 512 * gib, diskUsedBytes: Double(194 + index * 100) * gib,
            diskPercent: Double(38 + index * 20), networkUploadBytesPerSecond: wave * mib,
            networkDownloadBytesPerSecond: wave * 2 * mib, diskReadBytesPerSecond: wave * 4 * mib,
            diskWriteBytesPerSecond: wave * mib, loadAverage: [wave, 0.6, 0.4],
            temperaturesCelsius: ["CPU": 42 + wave * 4],
            filesystems: [FilesystemMetrics(id: "demo-external", totalBytes: 1_024 * gib, usedBytes: 300 * gib,
                readBytesPerSecond: wave * mib, writeBytesPerSecond: 0)],
            gpus: [GPUMetrics(id: "demo-gpu", name: "Demo GPU", usagePercent: wave * 12,
                memoryUsedBytes: 512 * mib, memoryTotalBytes: 2_048 * mib, powerWatts: wave * 8)])
        metrics.cpuCoreUsagePercent = [wave * 20, wave * 10, 0, wave * 15]
        metrics.cpuBreakdown = CPUBreakdown(userPercent: 12, systemPercent: 8, ioWaitPercent: 0, stealPercent: 0, idlePercent: 80)
        metrics.networkInterfaces = [NetworkInterfaceMetrics(id: "demo-ethernet", uploadBytesPerSecond: wave * mib,
            downloadBytesPerSecond: wave * 2 * mib, totalUploadBytes: 2 * gib, totalDownloadBytes: 8 * gib)]
        metrics.diskIO = DiskIOMetrics(readTimePercent: 2, writeTimePercent: 1, utilizationPercent: 3,
            readAwaitMilliseconds: 0.5, writeAwaitMilliseconds: 1.2, weightedIOPercent: 4)
        metrics.diskTotalReadBytes = 32 * gib
        metrics.diskTotalWriteBytes = 8 * gib
        metrics.fanRPM = ["Demo fan": 1_200 * wave]
        metrics.wifiSignalDBm = ["demo-wifi": -52]
        metrics.batteryPercent = 85
        metrics.batteryState = .charging
        metrics.batteriesPercent = ["Demo battery": 85]
        return metrics
    }
}
/// Sample history for every range, in the same shape a hub returns.
struct FixtureArchive: HostHistoryArchive {
    let index: Int
    let latest: Date
    func history(of hostID: String, range: HostHistoryRange) async throws -> [MetricPoint] {
        let count = Int(range.span / range.sampleInterval)
        return (0..<count).map { tick in
            MetricPoint(date: latest.addingTimeInterval(Double(tick - count + 1) * range.sampleInterval),
                        cpu: 23 + Double(index * 10) + sin(Double(tick) / 6) * 14, memory: 42 + Double(index * 14) + cos(Double(tick) / 9) * 6,
                        metrics: FixtureProvider.metrics(index: index, tick: tick))
        }
    }
}
