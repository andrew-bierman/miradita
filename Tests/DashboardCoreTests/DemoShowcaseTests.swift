import XCTest
@testable import DashboardCore

final class DemoShowcaseTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_792_065_600)
    private var cards: [WidgetSnapshot] { DemoShowcase.sections(now: now).flatMap(\.cards) }

    func testShowcaseCoversEverySupportedFamilyWithoutErrorScenarios() {
        let sections = DemoShowcase.sections(now: now)
        XCTAssertEqual(sections.map(\.id), ["computers", "host-history", "work", "services", "library"])
        XCTAssertEqual(sections.map { $0.cards.count + $0.hostCharts.count }, [2, 3, 4, 4, 3])
        XCTAssertEqual(cards.count, 13)
        XCTAssertEqual(Set(cards.map(\.id)).count, 13)
        let hostCharts = sections.flatMap(\.hostCharts)
        XCTAssertEqual(hostCharts.count, 3)
        XCTAssertEqual(Set(hostCharts.map(\.id)).count, 3)
        XCTAssertTrue(Set(["demo-queue", "demo-workers", "demo-activity", "demo-series", "demo-health", "demo-capacity", "demo-maintenance"]).isSubset(of: Set(cards.map(\.id))))
        XCTAssertEqual(Set(cards.map { $0.config.family.rawValue }), ["metrics", "statistics", "list", "health", "gauges", "timeSeries"])
        for card in cards {
            XCTAssertEqual(card.config.provenance, .fixture)
            XCTAssertEqual(card.config.source, "Sample data")
            XCTAssertEqual(card.sampledAt, now)
            XCTAssertNil(card.issue)
            XCTAssertFalse(card.isStale(at: now))
        }
    }

    func testHostChartsDensitiesAndCoverageInventoryAreComplete() throws {
        let sections = DemoShowcase.sections(now: now)
        let hostsByID = Dictionary(uniqueKeysWithValues: cards.compactMap { card -> (String, HostSnapshot)? in
            guard case .metrics(let hosts) = card.value, let host = hosts.first else { return nil }
            return (host.id, host)
        })
        let hostCharts = sections.flatMap(\.hostCharts)
        XCTAssertEqual(Set(hostCharts.map(\.selection.style)), Set(HostChartSelection.Style.allCases))
        for chart in hostCharts {
            let host = try XCTUnwrap(hostsByID[chart.hostID])
            let resolution = HostHistoryChartProjection.resolve(selection: chart.selection, history: host.history)
            guard case .available(let resolved) = resolution else {
                return XCTFail("Expected available resolution for \(chart.id)")
            }
            XCTAssertFalse(resolved.points.isEmpty)
        }

        let allDensities = Set(sections.flatMap { $0.cardDensities.values } + hostCharts.map(\.density))
        XCTAssertEqual(allDensities, Set(DashboardConfiguration.Density.allCases))

        guard case .statistics(let maintenanceRows) = try card("demo-maintenance").value else { return XCTFail() }
        XCTAssertTrue(maintenanceRows.contains { if case .text = $0.value { return true }; return false })
        XCTAssertTrue(maintenanceRows.contains { if case .boolean = $0.value { return true }; return false })
        XCTAssertTrue(maintenanceRows.contains { if case .number = $0.value { return true }; return false })

        let inventory = DemoShowcase.coverageInventory()
        XCTAssertFalse(inventory.contains { $0.status == .missing })
        let detailIDs = Set(inventory.filter { $0.category == .hostDetailSection }.map { String($0.id.dropFirst("hostDetail:".count)) })
        XCTAssertEqual(detailIDs, HostHistoryChartCatalog.allSectionIDs)
        XCTAssertEqual(inventory.first { $0.id == "family:unsupported" }?.status, .separateHealthyBoundary)
        XCTAssertEqual(inventory.first { $0.id == "domain:error-stale-auth" }?.status, .separateHealthyBoundary)
    }

    func testHostCurrentValuesHistoryAndCapacitiesAgree() throws {
        for card in cards where card.config.family == .metrics {
            guard case .metrics(let hosts) = card.value else { return XCTFail() }
            XCTAssertEqual(hosts.count, 1)
            let host = try XCTUnwrap(hosts.first)
            XCTAssertEqual(host.status, "up")
            XCTAssertEqual(host.history.count, 30)
            XCTAssertEqual(host.history.last?.date, now)
            XCTAssertEqual(host.cpu, host.history.last?.cpu)
            XCTAssertEqual(host.memory, host.history.last?.memory)
            XCTAssertGreaterThan(Set(host.history.compactMap(\.cpu)).count, 20)
            XCTAssertNotNil(host.uptimeSeconds)
            XCTAssertNotNil(host.agentVersion)
            for (index, point) in host.history.enumerated() {
                let m = try XCTUnwrap(point.metrics)
                let cpu = try XCTUnwrap(point.cpu)
                let memory = try XCTUnwrap(point.memory)
                XCTAssertEqual(memory, try XCTUnwrap(m.memoryUsedBytes) / XCTUnwrap(m.memoryTotalBytes) * 100, accuracy: 0.00001)
                XCTAssertEqual(try XCTUnwrap(m.diskPercent), try XCTUnwrap(m.diskUsedBytes) / XCTUnwrap(m.diskTotalBytes) * 100, accuracy: 0.00001)
                let cores = try XCTUnwrap(m.cpuCoreUsagePercent).compactMap { $0 }
                XCTAssertEqual(cores.reduce(0, +) / Double(cores.count), cpu, accuracy: 0.00001)
                let split = try XCTUnwrap(m.cpuBreakdown)
                let busy = try XCTUnwrap(split.userPercent) + XCTUnwrap(split.systemPercent) + XCTUnwrap(split.ioWaitPercent) + XCTUnwrap(split.stealPercent)
                XCTAssertEqual(busy, cpu, accuracy: 0.00001)
                XCTAssertEqual(busy + (split.idlePercent ?? 0), 100, accuracy: 0.00001)
                XCTAssertNotNil(m.memoryCacheBytes)
                XCTAssertNotNil(m.swapUsedBytes)
                XCTAssertNotNil(m.swapTotalBytes)
                XCTAssertEqual(m.networkInterfaces.first?.uploadBytesPerSecond, m.networkUploadBytesPerSecond)
                XCTAssertEqual(m.networkInterfaces.first?.downloadBytesPerSecond, m.networkDownloadBytesPerSecond)
                XCTAssertNotNil(m.diskIO?.utilizationPercent)
                XCTAssertNotNil(m.diskReadBytesPerSecond)
                XCTAssertNotNil(m.diskWriteBytesPerSecond)
                XCTAssertNotNil(m.memoryARCBytes)
                XCTAssertNotNil(m.filesystems.first?.totalReadBytes)
                XCTAssertNotNil(m.filesystems.first?.diskIO)
                XCTAssertNotNil(m.gpus.first?.packagePowerWatts)
                XCTAssertFalse(try XCTUnwrap(m.gpus.first).engines.isEmpty)
                XCTAssertFalse(m.zfsPools.isEmpty)
                XCTAssertFalse(m.containers.isEmpty)
                XCTAssertEqual(m.loadAverage?.count, 3)
                XCTAssertFalse(m.temperaturesCelsius.isEmpty)
                XCTAssertFalse(m.filesystems.isEmpty)
                XCTAssertFalse(m.gpus.isEmpty)
                XCTAssertFalse(m.fanRPM.isEmpty)
                XCTAssertFalse(m.wifiSignalDBm.isEmpty)
                XCTAssertFalse(m.batteriesPercent.isEmpty)
                XCTAssertNotNil(m.batteryPercent)
                XCTAssertNotNil(m.batteryState)
                if index > 0 {
                    let previous = try XCTUnwrap(host.history[index - 1].metrics)
                    XCTAssertEqual(point.date.timeIntervalSince(host.history[index - 1].date), 60)
                    let delta = try XCTUnwrap(m.networkInterfaces.first?.totalDownloadBytes) - XCTUnwrap(previous.networkInterfaces.first?.totalDownloadBytes)
                    XCTAssertEqual(delta, try XCTUnwrap(m.networkDownloadBytesPerSecond) * 60, accuracy: 0.0001)
                }
            }
            let m = try XCTUnwrap(host.metrics)
            XCTAssertEqual(host.disk, m.diskPercent)
            let summary = try XCTUnwrap(host.infoSummary)
            XCTAssertEqual(summary.rootDiskName, host.id == "demo-server" ? "/dev/root" : "disk0s2")
            XCTAssertFalse(summary.isEmpty)
            XCTAssertEqual(summary.serviceTotal, 148)
            XCTAssertEqual(summary.packageUpdatesSecurity, 1)
            XCTAssertEqual(summary.wifi["Wi-Fi standby"]?.ssid, "Studio")
            XCTAssertEqual(try XCTUnwrap(host.bytesPerSecond), try XCTUnwrap(m.networkUploadBytesPerSecond) + XCTUnwrap(m.networkDownloadBytesPerSecond))
        }
    }

    func testQueueCountsMatchWorkersAndThroughputWindow() throws {
        guard case .statistics(let rows) = try card("demo-queue").value,
              case .list(let workers) = try card("demo-workers").value,
              case .timeSeries(let series) = try card("demo-series").value else { return XCTFail() }
        let values = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.value) })
        XCTAssertEqual(values["pending"], .number(12))
        XCTAssertEqual(values["running"], .number(Double(workers.filter { $0.state == "Processing" }.count)))
        XCTAssertEqual(values["total"], .number(12 + 2 + 248))
        let points = try XCTUnwrap(series.first).points
        XCTAssertEqual(points.count, 12)
        XCTAssertEqual(points.compactMap(\.value).reduce(0, +), 102)
        XCTAssertLessThan(points.compactMap(\.value).reduce(0, +), 248)
    }

    func testCrossCardResourcesAgreeAndLibraryUsesSupportedFields() throws {
        guard case .metrics(let hosts) = try card("demo-server").value,
              case .gauges(let gauges) = try card("demo-capacity").value,
              case .timeSeries(let series) = try card("demo-network").value,
              case .statistics(let books) = try card("demo-books").value,
              case .statistics(let media) = try card("demo-media").value else { return XCTFail() }
        let host = try XCTUnwrap(hosts.first)
        XCTAssertEqual(gauges.map(\.value), [host.disk, host.memory, host.cpu])
        XCTAssertTrue(gauges.allSatisfy { (0...1).contains($0.fraction ?? -1) })
        XCTAssertEqual(series.count, 2)
        XCTAssertTrue(series.allSatisfy { $0.points.count == 30 })
        XCTAssertEqual(try XCTUnwrap(series[0].points.last?.value), try XCTUnwrap(host.metrics?.networkDownloadBytesPerSecond) / 1_048_576)
        XCTAssertEqual(Set(books.map(\.id)), ["libraryCount", "totalAudiobooks", "totalPodcasts", "totalListeningTimeSeconds", "activeSessions"])
        XCTAssertEqual(media.map(\.id), ["sessions"])
        XCTAssertEqual(media.first?.value, .number(3))
        let repeated = DemoShowcase.sections(now: now).flatMap(\.cards)
        guard case .timeSeries(let repeatedSeries) = repeated.first(where: { $0.id == "demo-network" })?.value else { return XCTFail() }
        XCTAssertEqual(series[0].points.map(\.value), repeatedSeries[0].points.map(\.value))
        XCTAssertEqual(series[0].points.map(\.date), repeatedSeries[0].points.map(\.date))
    }

    private func card(_ id: String) throws -> WidgetSnapshot {
        try XCTUnwrap(cards.first { $0.id == id })
    }
}
