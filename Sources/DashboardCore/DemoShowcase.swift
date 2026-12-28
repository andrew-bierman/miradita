import Foundation

public struct DemoHostChart: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let hostID: String
    public let selection: HostChartSelection
    public let size: WidgetSize?
    public let density: DashboardConfiguration.Density

    public init(id: String, title: String, hostID: String, selection: HostChartSelection,
                size: WidgetSize? = nil, density: DashboardConfiguration.Density = .standard) {
        self.id = id
        self.title = title
        self.hostID = hostID
        self.selection = selection
        self.size = size
        self.density = density
    }
}

public struct DemoShowcaseSection: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let cards: [WidgetSnapshot]
    public let hostCharts: [DemoHostChart]
    public let cardDensities: [String: DashboardConfiguration.Density]

    public init(id: String, title: String, subtitle: String, cards: [WidgetSnapshot],
                hostCharts: [DemoHostChart] = [],
                cardDensities: [String: DashboardConfiguration.Density] = [:]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.cards = cards
        self.hostCharts = hostCharts
        self.cardDensities = cardDensities
    }
}

public enum DemoCoverageStatus: String, Sendable, Equatable {
    case demonstrated
    case missing
    case separateHealthyBoundary
    case unimplemented
}

public struct DemoCoverageEntry: Identifiable, Sendable, Equatable {
    public enum Category: String, Sendable, Equatable {
        case cardFamily, domainExample, hostDetailSection, chartStyle, density
    }

    public let id: String
    public let category: Category
    public let title: String
    public let status: DemoCoverageStatus
    public let note: String

    public init(id: String, category: Category, title: String, status: DemoCoverageStatus, note: String) {
        self.id = id
        self.category = category
        self.title = title
        self.status = status
        self.note = note
    }
}

/// A self-contained, invented home lab. No network access or saved configuration is involved.
public enum DemoShowcase {
    public static func coverageInventory() -> [DemoCoverageEntry] {
        var entries: [DemoCoverageEntry] = [
            .init(id: "family:hosts", category: .cardFamily, title: "Hosts (metrics)", status: .demonstrated, note: "Home server and Studio workstation with 30-minute history"),
            .init(id: "family:hostChart", category: .cardFamily, title: "Host history chart", status: .demonstrated, note: "Dedicated line, area, and bar host metric charts"),
            .init(id: "family:statistics", category: .cardFamily, title: "Statistics", status: .demonstrated, note: "Job queue, backup status, audiobook library, and media playback"),
            .init(id: "family:list", category: .cardFamily, title: "Status list", status: .demonstrated, note: "Workers, agent activity, and library transfers"),
            .init(id: "family:health", category: .cardFamily, title: "Service health", status: .demonstrated, note: "Four healthy sample service checks"),
            .init(id: "family:gauges", category: .cardFamily, title: "Gauges", status: .demonstrated, note: "Server storage, memory, and CPU capacity gauges"),
            .init(id: "family:timeSeries", category: .cardFamily, title: "Time series", status: .demonstrated, note: "Queue throughput and dual-series server network traffic"),
            .init(id: "family:unsupported", category: .cardFamily, title: "Unsupported / error", status: .separateHealthyBoundary, note: "Kept in Widget patterns and DemoScene, separate from healthy default"),

            .init(id: "domain:beszel", category: .domainExample, title: "Beszel hosts & details", status: .demonstrated, note: "Synthetic two-host home lab with all 15 detail sections"),
            .init(id: "domain:queues-workers", category: .domainExample, title: "Queues & workers", status: .demonstrated, note: "Consistent pending/running/completed counts and throughput"),
            .init(id: "domain:agent-activity", category: .domainExample, title: "Agent activity", status: .demonstrated, note: "Synthetic curator, backup steward, and health observer"),
            .init(id: "domain:services-capacity", category: .domainExample, title: "Services & capacity", status: .demonstrated, note: "Healthy service checks, capacity gauges, network, and maintenance"),
            .init(id: "domain:audiobookshelf", category: .domainExample, title: "Audiobookshelf", status: .demonstrated, note: "Supported statistics fields for libraries, books, podcasts, listening time"),
            .init(id: "domain:jellyfin", category: .domainExample, title: "Jellyfin", status: .demonstrated, note: "Supported playback sessions statistic"),
            .init(id: "domain:error-stale-auth", category: .domainExample, title: "Error, stale, and auth states", status: .separateHealthyBoundary, note: "Isolated in WidgetGallery and DemoScenario"),

            .init(id: "chartStyle:line", category: .chartStyle, title: "Line host chart", status: .demonstrated, note: "Server CPU temperature line chart"),
            .init(id: "chartStyle:area", category: .chartStyle, title: "Area host chart", status: .demonstrated, note: "Server CPU area chart"),
            .init(id: "chartStyle:bar", category: .chartStyle, title: "Bar host chart", status: .demonstrated, note: "Workstation GPU utilization bar chart"),

            .init(id: "density:compact", category: .density, title: "Compact card density", status: .demonstrated, note: "Applied to activity, maintenance, media, and temperature chart"),
            .init(id: "density:standard", category: .density, title: "Standard card density", status: .demonstrated, note: "Default density for workstation, queue, services, and CPU chart"),
            .init(id: "density:detailed", category: .density, title: "Detailed card density", status: .demonstrated, note: "Applied to Home server, audiobook library, and GPU chart")
        ]
        for sectionID in HostHistoryChartCatalog.allSectionIDs.sorted() {
            entries.append(.init(
                id: "hostDetail:\(sectionID)",
                category: .hostDetailSection,
                title: "Host detail section: \(sectionID)",
                status: .demonstrated,
                note: "Populated across 30 one-minute synthetic samples"
            ))
        }
        return entries
    }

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
            ], cardDensities: [
                "demo-server": .detailed,
                "demo-workstation": .standard
            ]),
            .init(id: "host-history", title: "Detailed host history", subtitle: "Line, area, and bar charts from sample host metrics", cards: [], hostCharts: [
                .init(id: "demo-chart-cpu", title: "Server CPU trend", hostID: server.id,
                      selection: .init(seriesID: "cpu", style: .area), size: .medium, density: .standard),
                .init(id: "demo-chart-temp", title: "Server CPU temperature", hostID: server.id,
                      selection: .init(seriesID: "temperature:CPU", style: .line), size: .small, density: .compact),
                .init(id: "demo-chart-gpu", title: "Workstation GPU load", hostID: workstation.id,
                      selection: .init(seriesID: "gpu:integrated", style: .bar), size: .small, density: .detailed)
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
            ], cardDensities: [
                "demo-queue": .standard,
                "demo-workers": .standard,
                "demo-activity": .compact,
                "demo-series": .standard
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
                card("demo-network", "Server traffic", .timeSeries(network)),
                card("demo-maintenance", "Backup & maintenance", .statistics([
                    .init(id: "lastBackup", label: "Last snapshot", value: .text("02:00 UTC"), unit: ""),
                    .init(id: "verified", label: "Integrity verified", value: .boolean(true), unit: ""),
                    stat("retentionDays", "Retention window", 30, "days")
                ]))
            ], cardDensities: [
                "demo-health": .standard,
                "demo-capacity": .standard,
                "demo-network": .standard,
                "demo-maintenance": .compact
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
            ], cardDensities: [
                "demo-books": .detailed,
                "demo-media": .compact,
                "demo-downloads": .standard
            ])
        ]
    }

    /// Sample history for every range, continuing the showcase computers' own readings.
    private struct Archive: HostHistoryArchive {
        let index: Int
        let now: Date
        func history(of hostID: String, range: HostHistoryRange) async throws -> [MetricPoint] {
            samples(index: index, now: now, count: Int(range.span / range.sampleInterval), interval: range.sampleInterval)
        }
    }
    private static func samples(index: Int, now: Date, count: Int, interval: TimeInterval) -> [MetricPoint] {
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        var uploaded = 2 * gib, downloaded = 8 * gib
        var read = 32 * gib, written = 12 * gib
        return (0..<count).map { tick in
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
                uploaded += upload * interval; downloaded += download * interval
                read += wave * 8 * mib * interval; written += wave * 3 * mib * interval
            }
            var metrics = HostMetrics(memoryTotalBytes: ram, memoryUsedBytes: ram * memoryPercent / 100,
                memoryCacheBytes: ram * 0.12, swapTotalBytes: 4 * gib, swapUsedBytes: 0.15 * gib,
                diskTotalBytes: disk, diskUsedBytes: disk * diskPercent / 100, diskPercent: diskPercent,
                networkUploadBytesPerSecond: upload, networkDownloadBytesPerSecond: download,
                diskReadBytesPerSecond: wave * 8 * mib, diskWriteBytesPerSecond: wave * 3 * mib,
                loadAverage: [cpu / 25, 0.9 + Double(index) * 0.2, 0.75 + Double(index) * 0.2],
                temperaturesCelsius: ["CPU": 38 + cpu * 0.35, "SSD": 34 + wave * 2],
                filesystems: [.init(id: "Media volume", totalBytes: 2_048 * gib, usedBytes: 768 * gib,
                    readBytesPerSecond: wave * 2 * mib, writeBytesPerSecond: wave * mib,
                    totalReadBytes: read, totalWriteBytes: written,
                    diskIO: .init(readTimePercent: wave * 1.5, writeTimePercent: wave * 1,
                        utilizationPercent: wave * 2.5, readAwaitMilliseconds: wave * 0.4,
                        writeAwaitMilliseconds: wave * 0.8, weightedIOPercent: wave * 3))],
                gpus: [.init(id: "integrated", name: "Integrated graphics", usagePercent: wave * 16,
                    memoryUsedBytes: wave * 512 * mib, memoryTotalBytes: 4 * gib, powerWatts: wave * 9,
                    packagePowerWatts: wave * 11, engines: ["Render": wave * 12, "Video": wave * 6])])
            metrics.cpuCoreUsagePercent = [-6.0, -2, 2, 6].map { cpu + $0 }
            metrics.cpuBreakdown = .init(userPercent: cpu * 0.7, systemPercent: cpu * 0.25,
                ioWaitPercent: cpu * 0.05, stealPercent: 0, idlePercent: 100 - cpu)
            metrics.networkInterfaces = [.init(id: "Ethernet", uploadBytesPerSecond: upload,
                downloadBytesPerSecond: download, totalUploadBytes: uploaded,
                totalDownloadBytes: downloaded)]
            metrics.diskIO = .init(readTimePercent: wave * 3, writeTimePercent: wave * 2,
                utilizationPercent: wave * 5, readAwaitMilliseconds: wave * 0.6,
                writeAwaitMilliseconds: wave * 1.1, weightedIOPercent: wave * 6)
            metrics.memoryARCBytes = ram * 0.08
            metrics.diskTotalReadBytes = read
            metrics.diskTotalWriteBytes = written
            metrics.fanRPM = ["System fan": 1_100 + cpu * 10]
            metrics.wifiSignalDBm = ["Wi-Fi standby": -49 - cos(phase / 6) * 2]
            metrics.batteryPercent = 96
            metrics.batteryState = .idle
            metrics.batteriesPercent = [index == 0 ? "UPS battery" : "Backup battery": 96]
            metrics.zfsPools = [.init(id: "tank", name: "tank", totalBytes: 4_096 * gib, usedBytes: 1_024 * gib,
                readBytesPerSecond: wave * 3 * mib, writeBytesPerSecond: wave * 2 * mib, health: "ONLINE",
                hideUsage: false, hideIO: false, rawCapacity: false)]
            metrics.containers = [.init(name: index == 0 ? "homeassistant" : "render-worker",
                cpuPercent: 4 + wave * 2, memoryBytes: 256 * mib,
                networkUploadBytesPerSecond: wave * 0.2 * mib,
                networkDownloadBytesPerSecond: wave * 0.4 * mib)]
            return MetricPoint(date: now.addingTimeInterval(Double(tick - count + 1) * interval), cpu: cpu,
                memory: memoryPercent, metrics: metrics)
        }
    }

    private static func host(index: Int, now: Date) -> HostSnapshot {
        let history = samples(index: index, now: now, count: 30, interval: 60)
        let latest = history[29]
        let metrics = latest.metrics!
        return HostSnapshot(id: index == 0 ? "demo-server" : "demo-workstation",
            name: index == 0 ? "Home server" : "Studio workstation", status: "up", sampledAt: now,
            cpu: latest.cpu, memory: latest.memory, disk: metrics.diskPercent,
            bytesPerSecond: metrics.networkUploadBytesPerSecond! + metrics.networkDownloadBytesPerSecond!,
            history: history, metrics: metrics, uptimeSeconds: Double(index == 0 ? 1_209_600 : 345_600),
            agentVersion: "0.21.0", loadAverage: metrics.loadAverage, archive: Archive(index: index, now: now),
            infoSummary: .init(gpuPercent: metrics.gpus.first?.usagePercent,
                dashboardTemperatureCelsius: metrics.temperaturesCelsius["CPU"],
                rootDiskName: index == 0 ? "/dev/root" : "disk0s2",
                extraFilesystemPercent: ["Media volume": 37.5],
                serviceTotal: 148, serviceFailed: 2, packageUpdatesTotal: 6, packageUpdatesSecurity: 1,
                batteryPercent: 96, batteryState: .idle,
                wifi: ["Wi-Fi standby": .init(ssid: "Studio", signalDBm: -51)]))
    }
}
