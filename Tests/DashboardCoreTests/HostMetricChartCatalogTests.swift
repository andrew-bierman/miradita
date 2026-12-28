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
    func testPeakAndArcSeriesAppearOnlyWhenSourceReadingsExist() throws {
        let averaged = try sample(#"{"cpum":88,"mm":12,"mz":2,"bm":[1048576,2097152],"nsm":9,"nrm":9,"diom":[1048576,2097152],"diosm":[1,2,3,4,5,600],"dios":[0,0,0,0,0,0]}"#)
        let series = HostMetricChartCatalog.additionalSeries(history: [averaged], visibleSectionIDs: ["cpu", "memory", "network", "diskIO"])
        let byID = Dictionary(uniqueKeysWithValues: series.map { ($0.id, $0) })
        XCTAssertEqual(try XCTUnwrap(byID["cpu-max"]).read(averaged), 88)
        XCTAssertEqual(try XCTUnwrap(byID["cpu-max"]).unit, "%")
        XCTAssertEqual(try XCTUnwrap(byID["memory-used-max"]).read(averaged), 12)
        XCTAssertEqual(try XCTUnwrap(byID["memory-used-max"]).unit, "GiB")
        XCTAssertEqual(try XCTUnwrap(byID["memory-zfs-arc"]).read(averaged), 2)
        XCTAssertEqual(try XCTUnwrap(byID["memory-zfs-arc"]).unit, "GiB")
        XCTAssertEqual(try XCTUnwrap(byID["upload-max"]).read(averaged), 1)
        XCTAssertEqual(try XCTUnwrap(byID["download-max"]).read(averaged), 2)
        XCTAssertEqual(try XCTUnwrap(byID["disk-read-max"]).read(averaged), 1)
        XCTAssertEqual(try XCTUnwrap(byID["disk-write-max"]).read(averaged), 2)
        XCTAssertEqual(try XCTUnwrap(byID["disk-utilization-max"]).read(averaged), 3)
        XCTAssertEqual(try XCTUnwrap(byID["disk-weighted-io-max"]).read(averaged), 600)
        XCTAssertEqual(byID["disk-weighted-io-max"]?.boundedPercentage, false)
        XCTAssertEqual(byID["disk-utilization-max"]?.boundedPercentage, true)
        let live = try sample(#"{"cpum":88,"mm":12,"mz":2}"#)
        let peakSeries = HostMetricChartCatalog.additionalSeries(history: [live], visibleSectionIDs: ["cpu", "memory"])
        let peakByID = Dictionary(uniqueKeysWithValues: peakSeries.map { ($0.id, $0) })
        XCTAssertNotNil(peakByID["cpu-max"])
        XCTAssertNil(peakByID["memory-cache"]?.read(live))
        let sparse = try sample("{}", at: 60)
        XCTAssertNil(try XCTUnwrap(peakByID["cpu-max"]).read(sparse), "Missing peak readings stay gaps")
    }
    func testAdditionalSourceReadingsAreOptionalPerSample() throws {
        let present = try sample(#"{"cpum":40,"mz":1,"bm":[2048,4096],"diom":[1024,2048],"diosm":[0,0,0,0,0,0],"dios":[1,2,3,4,5,6]}"#)
        let missing = try sample("{}", at: 60)
        let series = HostMetricChartCatalog.additionalSeries(history: [present, missing], visibleSectionIDs: ["cpu", "memory", "network", "diskIO"])
        let byID = Dictionary(uniqueKeysWithValues: series.map { ($0.id, $0) })
        for id in ["cpu-max", "memory-zfs-arc", "upload-max", "download-max", "disk-read-max", "disk-write-max", "disk-utilization-max", "disk-weighted-io-max"] {
            XCTAssertNil(try XCTUnwrap(byID[id]).read(missing), id)
            XCTAssertNotNil(try XCTUnwrap(byID[id]).read(present), id)
        }
        XCTAssertTrue(HostMetricChartCatalog.additionalSeries(history: [present], visibleSectionIDs: []).isEmpty)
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
