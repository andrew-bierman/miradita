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
