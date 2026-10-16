import XCTest
@testable import DashboardCore

final class HostMetricChartCatalogTests: XCTestCase {
    private func sample(_ json: String, at seconds: Double = 0) throws -> MetricPoint {
        let stats = try JSONDecoder().decode(BeszelStats.self, from: Data(json.utf8))
        return MetricPoint(date: Date(timeIntervalSince1970: seconds), cpu: stats.cpu, memory: stats.mp, metrics: stats.metrics)
    }
    func testDecodedValuesMapToCorrectSeriesUnitsWithoutClippingWeightedIO() throws {
        let point = try sample(#"{"cpub":[11,22,3,4,60],"mb":2,"du":45,"la":[1,5,15],"dios":[6,7,8,9,10,140],"bats":{"UPS":0}}"#)
        let series = HostMetricChartCatalog.additionalSeries(history: [point], visibleSectionIDs: ["cpu", "memory", "storage", "load", "diskIO", "battery"])
        let byID = Dictionary(uniqueKeysWithValues: series.map { ($0.id, $0) })
        let expected: [String: Double] = ["cpu-user":11,"cpu-system":22,"cpu-iowait":3,"cpu-steal":4,"cpu-idle":60,
            "memory-cache":2,"disk-used":45,"load-5":5,"load-15":15,"disk-read-time":6,"disk-write-time":7,
            "disk-utilization":8,"disk-weighted-io":140,"battery:UPS":0]
        XCTAssertEqual(Set(byID.keys), Set(expected.keys))
        for (id, value) in expected { XCTAssertEqual(try XCTUnwrap(byID[id]).read(point), value, id) }
        XCTAssertEqual(byID["memory-cache"]?.unit, "GiB")
        XCTAssertEqual(byID["disk-used"]?.unit, "GiB")
        XCTAssertEqual(byID["load-15"]?.unit, "load")
        XCTAssertEqual(byID["disk-weighted-io"]?.boundedPercentage, false)
        XCTAssertEqual(byID["disk-utilization"]?.boundedPercentage, true)
    }
    func testVisibilityAndMissingReadingsDoNotInventValuesOrBridgeGaps() throws {
        let present = try sample(#"{"mb":1}"#)
        let missing = try sample("{}", at: 60)
        let later = try sample(#"{"mb":0}"#, at: 120)
        let history = [present, missing, later]
        let series = HostMetricChartCatalog.additionalSeries(history: history, visibleSectionIDs: ["memory"])
        XCTAssertEqual(series.map(\.id), ["memory-cache"])
        let metric = try XCTUnwrap(series.first)
        XCTAssertNil(metric.read(missing))
        let points = MetricSeries.oneMinutePoints(from: history, value: metric.read)
        XCTAssertEqual(points.map(\.value), [1, 0])
        XCTAssertNotEqual(points[0].segment, points[1].segment)
        XCTAssertTrue(HostMetricChartCatalog.additionalSeries(history: history, visibleSectionIDs: []).isEmpty)
    }
    func testNamedBatteriesUseUnionOfHistoryAndStableIDs() throws {
        let first = try sample(#"{"bats":{"Z":20}}"#)
        let last = try sample(#"{"bats":{"A":30}}"#, at: 60)
        let series = HostMetricChartCatalog.additionalSeries(history: [first,last], visibleSectionIDs: ["battery"])
        XCTAssertEqual(series.map(\.id), ["battery:A", "battery:Z"])
        XCTAssertNil(series[0].read(first))
        XCTAssertEqual(series[1].read(first), 20)
        XCTAssertNil(series[1].read(last))
    }
}
