import Foundation

public struct DemoShowcaseSection: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let cards: [WidgetSnapshot]
}

/// A self-contained, invented home lab. No network access or saved configuration is involved.
public enum DemoShowcase {
    public static func sections(now: Date) -> [DemoShowcaseSection] {
        let server = host(index: 0, now: now)
        let workstation = host(index: 1, now: now)
        func card(_ id: String, _ title: String, _ value: WidgetValue) -> WidgetSnapshot {
            WidgetSnapshot(config: .init(id: id, title: title, family: value.family,
                source: "Sample data", provenance: .fixture), value: value, sampledAt: now)
        }
        func stat(_ id: String, _ title: String, _ value: Double, _ unit: String) -> Statistic {
            .init(id: id, label: title, value: .number(value), unit: unit)
        }
        let completions: [Double] = [5, 7, 6, 8, 9, 7, 10, 12, 11, 9, 8, 10]
        let throughput = TimeSeriesItem(id: "throughput", title: "Completed jobs · last 12 minutes", unit: "jobs/min",
            points: completions.enumerated().map { index, value in
                .init(date: now.addingTimeInterval(Double(index - 11) * 60), value: value)
            })
        let network: [TimeSeriesItem] = [
            .init(id: "download", title: "Server download", unit: "MiB/s", points: server.history.map {
                .init(date: $0.date, value: ($0.metrics?.networkDownloadBytesPerSecond ?? 0) / 1_048_576)
            }),
            .init(id: "upload", title: "Server upload", unit: "MiB/s", points: server.history.map {
                .init(date: $0.date, value: ($0.metrics?.networkUploadBytesPerSecond ?? 0) / 1_048_576)
            })
        ]
        return [
            .init(id: "computers", title: "Computers", subtitle: "Two sample hosts · 30 minutes of history", cards: [
                card("demo-server", "Home server", .metrics([server])),
                card("demo-workstation", "Studio workstation", .metrics([workstation]))
            ]),
            .init(id: "work", title: "Work & automation", subtitle: "262 jobs today · two workers processing", cards: [
                card("demo-queue", "Job queue", .statistics([
                    stat("pending", "Pending", 12, "jobs"), stat("running", "Running", 2, "jobs"),
                    stat("completed", "Completed today", 248, "jobs"), stat("total", "Total today", 262, "jobs")
                ])),
                card("demo-workers", "Workers", .list([
                    .init(id: "worker-a", title: "Indexer", detail: "Organizing audiobook chapters · job 249", state: "Processing"),
                    .init(id: "worker-b", title: "Preview builder", detail: "Rendering library artwork · job 250", state: "Processing"),
                    .init(id: "worker-c", title: "Verifier", detail: "Last integrity check passed", state: "Ready")
                ])),
                card("demo-activity", "Agent activity", .list([
                    .init(id: "agent-a", title: "Library curator", detail: "Coordinating the indexer and preview builder", state: "Active"),
                    .init(id: "agent-b", title: "Backup steward", detail: "Nightly verification complete · next run tonight", state: "Ready"),
                    .init(id: "agent-c", title: "Health observer", detail: "All four service checks passed", state: "Monitoring")
                ])),
                card("demo-series", "Queue throughput", .timeSeries([throughput]))
            ]),
            .init(id: "services", title: "Services & capacity", subtitle: "Healthy sample services · server resource trends", cards: [
                card("demo-health", "Service health", .health([
                    .init(id: "gateway", title: "Gateway", detail: "Responding · 18 ms", state: .healthy),
                    .init(id: "library", title: "Library", detail: "Catalog up to date · 24 ms", state: .healthy),
                    .init(id: "queue", title: "Queue", detail: "Two workers processing · 8 ms", state: .healthy),
                    .init(id: "backup", title: "Backups", detail: "Last verification passed", state: .healthy)
                ])),
                card("demo-capacity", "Server capacity", .gauges([
                    .init(id: "disk", title: "Storage used", value: server.disk, unit: "%", minimum: 0, maximum: 100),
                    .init(id: "memory", title: "Memory used", value: server.memory, unit: "%", minimum: 0, maximum: 100),
                    .init(id: "cpu", title: "CPU busy", value: server.cpu, unit: "%", minimum: 0, maximum: 100)
                ])),
                card("demo-network", "Server traffic", .timeSeries(network))
            ]),
            .init(id: "library", title: "Library & media", subtitle: "Invented catalog · supported statistics fields", cards: [
                card("demo-books", "Audiobook library", .statistics([
                    stat("libraryCount", "Libraries", 2, "count"), stat("totalAudiobooks", "Audiobooks", 128, "count"),
                    stat("totalPodcasts", "Podcasts", 4, "count"), stat("totalListeningTimeSeconds", "Listening time", 126_000, "seconds"),
                    stat("activeSessions", "Active listeners", 1, "count")
                ])),
                card("demo-media", "Media playback", .statistics([
                    stat("sessions", "Playback sessions", 3, "count")
                ])),
                card("demo-downloads", "Library transfers", .list([
                    .init(id: "download-book", title: "The Garden Almanac", detail: "Audiobook archive · 720 of 960 MiB", state: "75%"),
                    .init(id: "download-podcast", title: "Small Worlds · episode 18", detail: "Podcast · 42 of 84 MiB", state: "50%"),
                    .init(id: "download-media", title: "Night Sky Field Notes", detail: "Library video · 1.2 GiB verified", state: "Complete")
                ]))
            ])
        ]
    }

    private static func host(index: Int, now: Date) -> HostSnapshot {
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        var uploaded = 2 * gib, downloaded = 8 * gib
        var read = 32 * gib, written = 12 * gib
        let history: [MetricPoint] = (0..<30).map { tick in
            let phase = Double(tick)
            let cpu = 27 + Double(index) * 11 + sin(phase / 3) * 9
            let memoryPercent = 48 + Double(index) * 9 + cos(phase / 5) * 3
            let ram = Double(index == 0 ? 32 : 64) * gib
            let disk = Double(index == 0 ? 1_024 : 512) * gib
            let diskPercent = 42 + Double(index) * 12 + phase * 0.002
            let wave = 1 + sin(phase / 4) * 0.25
            let upload = (0.8 + Double(index) * 0.4) * wave * mib
            let download = (3.2 + Double(index)) * wave * mib
            if tick > 0 {
                uploaded += upload * 60; downloaded += download * 60
                read += wave * 8 * mib * 60; written += wave * 3 * mib * 60
            }
            var metrics = HostMetrics(memoryTotalBytes: ram, memoryUsedBytes: ram * memoryPercent / 100,
                memoryCacheBytes: ram * 0.12, swapTotalBytes: 4 * gib, swapUsedBytes: 0.15 * gib,
                diskTotalBytes: disk, diskUsedBytes: disk * diskPercent / 100, diskPercent: diskPercent,
                networkUploadBytesPerSecond: upload, networkDownloadBytesPerSecond: download,
                diskReadBytesPerSecond: wave * 8 * mib, diskWriteBytesPerSecond: wave * 3 * mib,
                loadAverage: [cpu / 25, 0.9 + Double(index) * 0.2, 0.75 + Double(index) * 0.2],
                temperaturesCelsius: ["CPU": 38 + cpu * 0.35, "SSD": 34 + wave * 2],
                filesystems: [.init(id: "Media volume", totalBytes: 2_048 * gib, usedBytes: 768 * gib,
                    readBytesPerSecond: wave * 2 * mib, writeBytesPerSecond: wave * mib)],
                gpus: [.init(id: "integrated", name: "Integrated graphics", usagePercent: wave * 16,
                    memoryUsedBytes: wave * 512 * mib, memoryTotalBytes: 4 * gib, powerWatts: wave * 9)])
            metrics.cpuCoreUsagePercent = [-6.0, -2, 2, 6].map { cpu + $0 }
            metrics.cpuBreakdown = .init(userPercent: cpu * 0.7, systemPercent: cpu * 0.25,
                ioWaitPercent: cpu * 0.05, stealPercent: 0, idlePercent: 100 - cpu)
            metrics.networkInterfaces = [.init(id: "Ethernet", uploadBytesPerSecond: upload,
                downloadBytesPerSecond: download, totalUploadBytes: uploaded,
                totalDownloadBytes: downloaded)]
            metrics.diskIO = .init(readTimePercent: wave * 3, writeTimePercent: wave * 2,
                utilizationPercent: wave * 5, readAwaitMilliseconds: wave * 0.6,
                writeAwaitMilliseconds: wave * 1.1, weightedIOPercent: wave * 6)
            metrics.diskTotalReadBytes = read
            metrics.diskTotalWriteBytes = written
            metrics.fanRPM = ["System fan": 1_100 + cpu * 10]
            metrics.wifiSignalDBm = ["Wi-Fi standby": -49 - cos(phase / 6) * 2]
            metrics.batteryPercent = 96
            metrics.batteryState = .idle
            metrics.batteriesPercent = [index == 0 ? "UPS battery" : "Backup battery": 96]
            return MetricPoint(date: now.addingTimeInterval(Double(tick - 29) * 60), cpu: cpu,
                memory: memoryPercent, metrics: metrics)
        }
        let latest = history[29]
        let metrics = latest.metrics!
        return HostSnapshot(id: index == 0 ? "demo-server" : "demo-workstation",
            name: index == 0 ? "Home server" : "Studio workstation", status: "up", sampledAt: now,
            cpu: latest.cpu, memory: latest.memory, disk: metrics.diskPercent,
            bytesPerSecond: metrics.networkUploadBytesPerSecond! + metrics.networkDownloadBytesPerSecond!,
            history: history, metrics: metrics, uptimeSeconds: Double(index == 0 ? 1_209_600 : 345_600),
            agentVersion: "0.21.0", loadAverage: metrics.loadAverage)
    }
}
