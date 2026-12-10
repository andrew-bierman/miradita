import XCTest
@testable import DashboardCore

final class HostHistoryChartProjectionTests: XCTestCase {
    private struct Reading {
        let id: String
        let value: Double
        let unit: String
        let section: String
        var bounded = false
    }

    // Independent wire-to-display expectations; never derive these from a descriptor.
    private let readings: [Reading] = [
        .init(id: "cpu", value: 25, unit: "%", section: "cpu", bounded: true),
        .init(id: "memory", value: 40, unit: "%", section: "memory", bounded: true),
        .init(id: "core:0", value: 0, unit: "%", section: "cpu", bounded: true),
        .init(id: "core:1", value: 12.5, unit: "%", section: "cpu", bounded: true),
        .init(id: "cpu-user", value: 11, unit: "%", section: "cpu", bounded: true),
        .init(id: "cpu-system", value: 22, unit: "%", section: "cpu", bounded: true),
        .init(id: "cpu-iowait", value: 3, unit: "%", section: "cpu", bounded: true),
        .init(id: "cpu-steal", value: 4, unit: "%", section: "cpu", bounded: true),
        .init(id: "cpu-idle", value: 60, unit: "%", section: "cpu", bounded: true),
        .init(id: "memory-used", value: 2.5, unit: "GiB", section: "memory"),
        .init(id: "memory-cache", value: 1.5, unit: "GiB", section: "memory"),
        .init(id: "swap", value: 0.25, unit: "GiB", section: "swap"),
        .init(id: "disk", value: 12.5, unit: "%", section: "storage", bounded: true),
        .init(id: "disk-used", value: 3, unit: "GiB", section: "storage"),
        .init(id: "load", value: 1, unit: "load", section: "load"),
        .init(id: "load-5", value: 5, unit: "load", section: "load"),
        .init(id: "load-15", value: 15, unit: "load", section: "load"),
        .init(id: "upload", value: 1, unit: "MiB/s", section: "network"),
        .init(id: "download", value: 2, unit: "MiB/s", section: "network"),
        .init(id: "disk-read", value: 3, unit: "MiB/s", section: "diskIO"),
        .init(id: "disk-write", value: 4, unit: "MiB/s", section: "diskIO"),
        .init(id: "disk-read-time", value: 6, unit: "%", section: "diskIO", bounded: true),
        .init(id: "disk-write-time", value: 7, unit: "%", section: "diskIO", bounded: true),
        .init(id: "disk-utilization", value: 8, unit: "%", section: "diskIO", bounded: true),
        .init(id: "disk-latency-read", value: 9, unit: "ms", section: "diskIO"),
        .init(id: "disk-latency-write", value: 10, unit: "ms", section: "diskIO"),
        .init(id: "disk-weighted-io", value: 140, unit: "%", section: "diskIO"),
        .init(id: "interface-upload:eth0", value: 5, unit: "MiB/s", section: "interfaces"),
        .init(id: "interface-download:eth0", value: 6, unit: "MiB/s", section: "interfaces"),
        .init(id: "gpu:gpu0", value: 37.5, unit: "%", section: "gpu", bounded: true),
        .init(id: "gpu-memory:gpu0", value: 1.5, unit: "GiB", section: "gpu"),
        .init(id: "gpu-power:gpu0", value: 40, unit: "W", section: "gpu"),
        .init(id: "filesystem-used:data", value: 4.5, unit: "GiB", section: "filesystems"),
        .init(id: "filesystem-read:data", value: 7, unit: "MiB/s", section: "filesystems"),
        .init(id: "filesystem-write:data", value: 8, unit: "MiB/s", section: "filesystems"),
        .init(id: "battery", value: 0, unit: "%", section: "battery", bounded: true),
        .init(id: "battery:UPS", value: 25, unit: "%", section: "battery", bounded: true),
        .init(id: "fan:fan0", value: 1200, unit: "RPM", section: "fans"),
        .init(id: "wifi:en0", value: -55, unit: "dBm", section: "wifi"),
        .init(id: "temperature:cold", value: -5, unit: "°C", section: "temperatures")
    ]

    private let populated = #"""
    {"cpu":25,"mp":40,"mu":2.5,"mb":1.5,"su":0.25,"du":3,"dp":12.5,
     "cpus":[0,12.5],"cpub":[11,22,3,4,60],"la":[1,5,15],
     "b":[1048576,2097152],"ns":99,"nr":99,
     "dio":[3145728,4194304],"dr":99,"dw":99,"dios":[6,7,8,9,10,140],
     "ni":{"eth0":[5242880,6291456,700000000,800000000]},
     "g":{"gpu0":{"n":"Synthetic GPU","u":37.5,"mu":1536,"p":40}},
     "efs":{"data":{"du":4.5,"rb":7340032,"wb":8388608,"r":99,"w":99}},
     "bat":[0,1],"bats":{"UPS":25},"f":{"fan0":1200},"wf":{"en0":-55},"t":{"cold":-5}}
    """#

    func testEverySelectableLoadedSeriesProjectsIndependentWireValuesAndUnits() throws {
        let history = [try sample(populated, at: 120)]
        for reading in readings {
            let chart = try projection(reading.id, history: history)
            XCTAssertEqual(chart.seriesID, reading.id)
            XCTAssertEqual(chart.unit, reading.unit, reading.id)
            XCTAssertEqual(chart.boundedPercentage, reading.bounded, reading.id)
            XCTAssertEqual(chart.loadedSampleCount, 1, reading.id)
            XCTAssertEqual(chart.sampledAt, history[0].date, reading.id)
            XCTAssertEqual(chart.points.count, 1, reading.id)
            XCTAssertEqual(try XCTUnwrap(chart.points.first).value, reading.value, accuracy: 0.000_000_001, reading.id)
        }
    }

    func testLegacyAggregateAndFilesystemRatesProjectTheSameBinaryUnits() throws {
        let point = try sample(#"{"ns":1,"nr":2,"dr":3,"dw":4,"efs":{"data":{"r":7,"w":8}}}"#)
        let expected = [("upload", 1.0), ("download", 2.0), ("disk-read", 3.0), ("disk-write", 4.0),
                        ("filesystem-read:data", 7.0), ("filesystem-write:data", 8.0)]
        for (id, value) in expected {
            let chart = try projection(id, history: [point])
            XCTAssertEqual(chart.unit, "MiB/s", id)
            XCTAssertEqual(chart.points.map(\.value), [value], id)
        }
    }

    func testNativeZeroRatesAreNotReplacedWithNonzeroLegacyValues() throws {
        let point = try sample(#"{"b":[0,0],"ns":99,"nr":99,"dio":[0,0],"dr":99,"dw":99,"efs":{"data":{"rb":0,"wb":0,"r":99,"w":99}}}"#)
        for id in ["upload", "download", "disk-read", "disk-write", "filesystem-read:data", "filesystem-write:data"] {
            let chart = try projection(id, history: [point])
            XCTAssertEqual(chart.unit, "MiB/s", id)
            XCTAssertEqual(chart.points.map(\.value), [0], id)
        }
    }

    func testAllSeriesRetainZeroAndBreakAcrossNullOrAbsentReadings() throws {
        let nulls = #"{"cpu":null,"mp":null,"mu":null,"mb":null,"su":null,"du":null,"dp":null,"cpus":null,"cpub":null,"la":null,"b":null,"dio":null,"dios":null,"ni":null,"g":null,"efs":null,"bat":null,"bats":null,"f":null,"wf":null,"t":null}"#
        let zeros = #"""
        {"cpu":0,"mp":0,"mu":0,"mb":0,"su":0,"du":0,"dp":0,
         "cpus":[0,0],"cpub":[0,0,0,0,0],"la":[0,0,0],"b":[0,0],"dio":[0,0],"dios":[0,0,0,0,0,0],
         "ni":{"eth0":[0,0,700000000,800000000]},"g":{"gpu0":{"u":0,"mu":0,"p":0}},
         "efs":{"data":{"du":0,"rb":0,"wb":0}},"bat":[0,1],"bats":{"UPS":0},
         "f":{"fan0":0},"wf":{"en0":0},"t":{"cold":0}}
        """#
        let history = [try sample("{}", at: 180), try sample(zeros, at: 120),
                       try sample(nulls, at: 60), try sample(populated, at: 0)]
        for reading in readings {
            let chart = try projection(reading.id, history: history)
            XCTAssertEqual(chart.points.map(\.value), [reading.value, 0], reading.id)
            XCTAssertEqual(chart.points.map(\.date), [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 120)], reading.id)
            XCTAssertNotEqual(chart.points[0].segment, chart.points[1].segment, reading.id)
            XCTAssertEqual(chart.loadedSampleCount, 4, reading.id)
            XCTAssertEqual(chart.sampledAt, Date(timeIntervalSince1970: 120), reading.id)
        }
    }

    func testDisappearingDevicesAndShortenedCoreArraysKeepHistoricalIdentity() throws {
        let history = [try sample(populated, at: 0), try sample(#"{"cpu":77,"cpus":[3]}"#, at: 60),
                       try sample(#"{"cpu":88}"#, at: 120), try sample(populated, at: 180)]
        for reading in readings where reading.id.contains(":") {
            let chart = try projection(reading.id, history: history)
            let expected = reading.id == "core:0" ? [0, 3, 0] : [reading.value, reading.value]
            XCTAssertEqual(chart.seriesID, reading.id)
            XCTAssertEqual(chart.points.map(\.value), expected, reading.id)
            XCTAssertEqual(chart.points.first?.date, Date(timeIntervalSince1970: 0), reading.id)
            XCTAssertEqual(chart.points.last?.date, Date(timeIntervalSince1970: 180), reading.id)
            XCTAssertNotEqual(chart.points.first?.segment, chart.points.last?.segment, reading.id)
        }
    }

    func testAbsentDevicesAndAllMissingFixedMetricsNeverFallBackToCPU() throws {
        let history = [try sample(#"{"cpu":91,"mp":null,"ni":null,"g":null,"efs":null,"cpus":null,"bats":null,"f":null,"wf":null,"t":null}"#)]
        for reading in readings where reading.id != "cpu" {
            guard case .unavailable = HostHistoryChartProjection.resolve(selection: .init(seriesID: reading.id), history: history) else {
                return XCTFail("Missing \(reading.id) must not become the reported CPU value")
            }
        }
    }

    func testReorderedDeviceKeysAndRenamedGPUDoNotRebindSelectedValues() throws {
        let first = #"""
        {"ni":{"z":[1048576,2097152,90,80],"a":[3145728,4194304,70,60]},
         "g":{"z":{"n":"Shared name","u":10,"mu":1024,"p":20},"a":{"n":"Shared name","u":30,"mu":2048,"p":40}},
         "efs":{"z":{"du":3,"rb":5242880,"wb":6291456},"a":{"du":7,"rb":8388608,"wb":9437184}},
         "f":{"z":1200,"a":0},"wf":{"z":-55,"a":-65},"t":{"z":5,"a":-5},"bats":{"z":20,"a":80}}
        """#
        let reordered = #"""
        {"bats":{"a":80,"z":20},"t":{"a":-5,"z":5},"wf":{"a":-65,"z":-55},"f":{"a":0,"z":1200},
         "efs":{"a":{"wb":9437184,"rb":8388608,"du":7},"z":{"wb":6291456,"rb":5242880,"du":3}},
         "g":{"a":{"p":40,"mu":2048,"u":30,"n":"Renamed A"},"z":{"p":20,"mu":1024,"u":10,"n":"Renamed Z"}},
         "ni":{"a":[3145728,4194304,70,60],"z":[1048576,2097152,90,80]}}
        """#
        let a = try sample(first, at: 0), b = try sample(reordered, at: 60)
        XCTAssertEqual(HostHistoryChartCatalog.series(history: [a]).map(\.id), HostHistoryChartCatalog.series(history: [b]).map(\.id))
        let expected: [(String, Double)] = [
            ("interface-upload:z", 1), ("interface-download:z", 2), ("interface-upload:a", 3), ("interface-download:a", 4),
            ("gpu:z", 10), ("gpu-memory:z", 1), ("gpu-power:z", 20), ("gpu:a", 30), ("gpu-memory:a", 2), ("gpu-power:a", 40),
            ("filesystem-used:z", 3), ("filesystem-read:z", 5), ("filesystem-write:z", 6),
            ("filesystem-used:a", 7), ("filesystem-read:a", 8), ("filesystem-write:a", 9),
            ("fan:z", 1200), ("fan:a", 0), ("wifi:z", -55), ("wifi:a", -65),
            ("temperature:z", 5), ("temperature:a", -5), ("battery:z", 20), ("battery:a", 80)
        ]
        for (id, value) in expected {
            let chart = try projection(id, history: [b, a])
            XCTAssertEqual(chart.seriesID, id)
            XCTAssertEqual(chart.points.map(\.value), [value, value], id)
        }
    }

    func testSectionVisibilityFiltersPickerChoicesWithoutInvalidatingSavedProjection() throws {
        let history = [try sample(populated)]
        for section in Set(readings.map(\.section)) {
            let visible = HostHistoryChartCatalog.series(history: history, visibleSectionIDs: [section])
            XCTAssertEqual(Set(visible.map(\.id)), Set(readings.filter { $0.section == section }.map(\.id)), section)
        }
        XCTAssertTrue(HostHistoryChartCatalog.series(history: history, visibleSectionIDs: []).isEmpty)
        let memoryOnly = HostHistoryChartCatalog.series(history: history, visibleSectionIDs: ["memory"])
        XCTAssertFalse(memoryOnly.contains { $0.id == "gpu-memory:gpu0" })
        let hiddenSelection = try projection("gpu-memory:gpu0", history: history)
        XCTAssertEqual(hiddenSelection.seriesID, "gpu-memory:gpu0")
        XCTAssertEqual(hiddenSelection.points.map(\.value), [1.5])
    }

    private func sample(_ json: String, at seconds: Double = 0) throws -> MetricPoint {
        let stats = try JSONDecoder().decode(BeszelStats.self, from: Data(json.utf8))
        return MetricPoint(date: Date(timeIntervalSince1970: seconds), cpu: stats.cpu, memory: stats.mp, metrics: stats.metrics)
    }

    private func projection(_ id: String, history: [MetricPoint], file: StaticString = #filePath, line: UInt = #line) throws -> HostHistoryChart {
        guard case .available(let chart) = HostHistoryChartProjection.resolve(selection: .init(seriesID: id), history: history) else {
            XCTFail("Expected a reported value for \(id)", file: file, line: line)
            throw NSError(domain: "SyntheticChartProjection", code: 1)
        }
        return chart
    }
}
