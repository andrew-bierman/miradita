import XCTest
@testable import DashboardCore

final class DashboardHostChartTests: XCTestCase {
    private func sample(_ json: String, at seconds: Double = 0) throws -> MetricPoint {
        let stats = try JSONDecoder().decode(BeszelStats.self, from: Data(json.utf8))
        return MetricPoint(date: Date(timeIntervalSince1970: seconds), cpu: stats.cpu, memory: stats.mp, metrics: stats.metrics)
    }
    func testLegacyAndUnknownSelectionsRoundTripWithoutSourceFallback() throws {
        let legacy = try DashboardConfiguration.decode(DashboardConfiguration.standard.encoded())
        XCTAssertNil(legacy.cards[0].chart)
        let card = DashboardConfiguration.Card(id: "future-chart", type: "hostChart",
            binding: .init(source: "future-provider", hostId: "stable-host"),
            chart: .init(seriesID: "future-series:device"))
        let config = DashboardConfiguration(title: "Personal", cards: [card])
        let restored = try DashboardConfiguration.decode(config.encoded())
        XCTAssertEqual(restored, config)
        XCTAssertEqual(restored.cards[0].binding.source, "future-provider")
        let history = [try sample(#"{"cpu":25}"#)]
        guard case .unavailable = HostHistoryChartProjection.resolve(selection: try XCTUnwrap(card.chart), history: history) else {
            return XCTFail("Unknown selections must not become CPU charts")
        }
    }
    func testChartStylesPersistAndUnknownStylesFailExplicitly() throws {
        let old = try JSONDecoder().decode(HostChartSelection.self, from: Data(#"{"seriesID":"cpu"}"#.utf8))
        XCTAssertEqual(old.style, .line)
        for style in HostChartSelection.Style.allCases {
            let selection = HostChartSelection(seriesID: "cpu", style: style)
            XCTAssertEqual(try JSONDecoder().decode(HostChartSelection.self, from: JSONEncoder().encode(selection)), selection)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(HostChartSelection.self, from: Data(#"{"seriesID":"cpu","style":"unknown"}"#.utf8)))
    }
    func testMalformedChartConfigurationIsRejectedAtomically() throws {
        var card = DashboardConfiguration.Card(id: "chart", type: "hostChart", binding: .init(source: "beszel"))
        XCTAssertThrowsError(try DashboardConfiguration(title: "Test", cards: [card]).validated())
        card.chart = .init(seriesID: "cpu")
        XCTAssertThrowsError(try DashboardConfiguration(title: "Test", cards: [card]).validated())
        card.binding.hostId = "host"
        card.chart = .init(seriesID: "  ")
        XCTAssertThrowsError(try DashboardConfiguration(title: "Test", cards: [card]).validated())
        card.chart = .init(seriesID: "cpu")
        XCTAssertNoThrow(try DashboardConfiguration(title: "Test", cards: [card]).validated())
    }
    func testCatalogRetainsEveryFixedChoiceAndHistoricalDimensions() throws {
        let first = try sample(#"{"cpus":[1,2],"ni":{"eth0":[1,2,3,4]},"t":{"cold":-5},"g":{"gpu0":{"n":"GPU","u":10,"mu":256,"p":20}},"efs":{"data":{"du":1,"rb":2,"wb":3}},"bats":{"UPS":20},"f":{"fan0":1000},"wf":{"en0":-55}}"#)
        let last = try sample("{}", at: 60)
        let ids = HostHistoryChartCatalog.series(history: [first,last]).map(\.id)
        let fixed: Set<String> = ["cpu", "battery", "disk-latency-read", "disk-latency-write", "memory", "memory-used", "swap", "disk", "upload", "download", "disk-read", "disk-write", "load", "cpu-user", "cpu-system", "cpu-iowait", "cpu-steal", "cpu-idle", "memory-cache", "disk-used", "load-5", "load-15", "disk-utilization", "disk-read-time", "disk-write-time", "disk-weighted-io"]
        let dynamic: Set<String> = ["core:0", "core:1", "interface-upload:eth0", "interface-download:eth0", "temperature:cold", "gpu:gpu0", "gpu-memory:gpu0", "gpu-power:gpu0", "filesystem-used:data", "filesystem-read:data", "filesystem-write:data", "battery:UPS", "fan:fan0", "wifi:en0"]
        XCTAssertEqual(Set(ids), fixed.union(dynamic))
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertTrue(HostHistoryChartCatalog.series(history: [first], visibleSectionIDs: []).isEmpty)
    }
    func testPoolsContainersGpuAndFilesystemExtrasResolveAsNativeSeries() throws {
        var point = try sample(#"""
        {
          "efs":{"data":{"d":10,"du":2,"rb":0,"wb":0,"tr":1073741824,"tw":2147483648,
            "rm":50,"wm":60,"rbm":2097152,"wbm":3145728,
            "dios":[1,2,3,4,5,600],"diosm":[6,7,8,9,10,700]}},
          "g":{"gpu0":{"n":"GPU","u":10,"p":20,"pp":25,"e":{"Render":30,"Compute":0}}},
          "z":{"tank":{"n":"tank","d":100,"du":25,"rb":1048576,"wb":2097152,"h":"ONLINE"},
               "hidden":{"n":"hidden","hu":true,"hi":true,"d":10,"du":1,"rb":1,"wb":1}}
        }
        """#)
        let containerJSON = #"{"created":"1970-01-01 00:00:00.000Z","stats":[{"n":"web","c":12.5,"m":256,"b":[1048576,2097152]}]}"#
        let record = try JSONDecoder().decode(ContainerStatsRecord.self, from: Data(containerJSON.utf8))
        var metrics = try XCTUnwrap(point.metrics)
        metrics.containers = containerMetrics(from: try XCTUnwrap(record.stats))
        point.metrics = metrics

        let containerIDs = HostHistoryChartCatalog.series(history: [point], visibleSectionIDs: ["containers"]).map(\.id)
        XCTAssertEqual(Set(containerIDs), ["container-cpu:web", "container-memory:web", "container-upload:web", "container-download:web", "container-network:web"])
        let allIDs = Set(HostHistoryChartCatalog.series(history: [point]).map(\.id))
        XCTAssertFalse(allIDs.contains { $0.contains("hidden") }, "Pools that opted out of usage and I/O charts stay hidden")
        let readings: [(String, Double)] = [
            ("container-cpu:web", 12.5), ("container-memory:web", 0.25), ("container-upload:web", 1),
            ("container-download:web", 2), ("container-network:web", 3),
            ("gpu-package-power:gpu0", 25), ("gpu-engine:gpu0:Render", 30), ("gpu-engine:gpu0:Compute", 0),
            ("filesystem-total-read:data", 1), ("filesystem-total-write:data", 2),
            ("filesystem-read-max:data", 2), ("filesystem-write-max:data", 3),
            ("filesystem-utilization:data", 3), ("filesystem-latency-read:data", 4),
            ("filesystem-weighted-io:data", 600), ("filesystem-utilization-max:data", 8),
            ("pool-total:tank", 100), ("pool-used:tank", 25), ("pool-read:tank", 1), ("pool-write:tank", 2)
        ]
        for (id, expected) in readings {
            guard case .available(let chart) = HostHistoryChartProjection.resolve(selection: .init(seriesID: id), history: [point]) else {
                return XCTFail("Expected available chart for \(id)")
            }
            XCTAssertEqual(chart.points.first?.value, expected, id)
        }
        guard case .available(let weighted) = HostHistoryChartProjection.resolve(selection: .init(seriesID: "filesystem-weighted-io:data"), history: [point]) else {
            return XCTFail("Expected filesystem weighted I/O")
        }
        XCTAssertFalse(weighted.boundedPercentage)
        for id in ["pool-used:hidden", "container-cpu:missing"] {
            guard case .unavailable = HostHistoryChartProjection.resolve(selection: .init(seriesID: id), history: [point]) else {
                return XCTFail("Expected unavailable chart for \(id)")
            }
        }
    }
    func testProjectionPreservesAllPointsZeroGapsAndLatestMeasurementTime() throws {
        var history = (0..<80).map { MetricPoint(date: Date(timeIntervalSince1970: Double($0 * 60)), cpu: Double($0), memory: nil) }
        history[1] = MetricPoint(date: history[1].date, cpu: nil, memory: nil)
        history[79] = MetricPoint(date: history[79].date, cpu: nil, memory: nil)
        guard case .available(let chart) = HostHistoryChartProjection.resolve(selection: .init(seriesID: "cpu"), history: Array(history.reversed())) else {
            return XCTFail("Reported series should resolve")
        }
        XCTAssertEqual(chart.loadedSampleCount, 80)
        XCTAssertEqual(chart.points.count, 78)
        XCTAssertEqual(chart.points.first?.value, 0)
        XCTAssertNotEqual(chart.points[0].segment, chart.points[1].segment)
        XCTAssertEqual(chart.sampledAt, history[78].date)
        XCTAssertEqual(chart.unit, "%")
    }
    func testMissingAndAbsentMetricsStayUnavailableAndNumericSemanticsSurvive() throws {
        let point = try sample(#"{"dios":[1,2,3,4,5,140],"wf":{"en0":-55},"t":{"cold":-5}}"#)
        for id in ["memory", "future"] {
            guard case .unavailable = HostHistoryChartProjection.resolve(selection: .init(seriesID: id), history: [point]) else {
                return XCTFail("Missing values must not become zero")
            }
        }
        for (id, expected) in [("disk-weighted-io",140.0),("wifi:en0",-55.0),("temperature:cold",-5.0)] {
            guard case .available(let chart) = HostHistoryChartProjection.resolve(selection: .init(seriesID: id), history: [point]) else { return XCTFail(id) }
            XCTAssertEqual(chart.points.first?.value, expected)
            if id == "disk-weighted-io" { XCTAssertFalse(chart.boundedPercentage) }
        }
        guard case .unavailable = HostHistoryChartProjection.resolve(selection: .init(seriesID: "cpu"), history: []) else { return XCTFail("Empty history") }
    }
}
