import XCTest
@testable import DashboardCore

final class BeszelHardwareTests: XCTestCase {
    private func decode(_ json: String) throws -> HostMetrics {
        try JSONDecoder().decode(BeszelStats.self, from: Data(json.utf8)).metrics
    }

    func testCPUCoreIndexesAndBreakdownOrderArePreserved() throws {
        let value = try decode(#"{"cpus":[0,25,-1,75],"cpub":[10,20,3,2,65]}"#)
        XCTAssertEqual(value.cpuCoreUsagePercent, [0, 25, nil, 75])
        let breakdown = try XCTUnwrap(value.cpuBreakdown)
        XCTAssertEqual(breakdown.userPercent, 10)
        XCTAssertEqual(breakdown.systemPercent, 20)
        XCTAssertEqual(breakdown.ioWaitPercent, 3)
        XCTAssertEqual(breakdown.stealPercent, 2)
        XCTAssertEqual(breakdown.idlePercent, 65)
    }

    func testInterfaceRatesRemainDistinctFromCumulativeCounters() throws {
        let value = try decode(#"{"ni":{"z-interface":[1,2,3000,4000],"a-interface":[0,1024,2048,8192],"malformed":[1,2]}}"#)
        XCTAssertEqual(value.networkInterfaces.map(\.id), ["a-interface", "z-interface"])
        let item = try XCTUnwrap(value.networkInterfaces.first)
        XCTAssertEqual(item.uploadBytesPerSecond, 0)
        XCTAssertEqual(item.downloadBytesPerSecond, 1024)
        XCTAssertEqual(item.totalUploadBytes, 2048)
        XCTAssertEqual(item.totalDownloadBytes, 8192)
    }

    func testDiskIOPercentagesLatencyAndCountersRetainUnits() throws {
        let value = try decode(#"{"dios":[1,2,3,4.5,6.5,120],"diot":[1048576,0]}"#)
        let io = try XCTUnwrap(value.diskIO)
        XCTAssertEqual(io.readTimePercent, 1)
        XCTAssertEqual(io.writeTimePercent, 2)
        XCTAssertEqual(io.utilizationPercent, 3)
        XCTAssertEqual(io.readAwaitMilliseconds, 4.5)
        XCTAssertEqual(io.writeAwaitMilliseconds, 6.5)
        XCTAssertEqual(io.weightedIOPercent, 120) // queued/weighted I/O can exceed 100
        XCTAssertEqual(value.diskTotalReadBytes, 1_048_576)
        XCTAssertEqual(value.diskTotalWriteBytes, 0)
    }

    func testBatteryStatesStoppedFansAndNegativeDBmAreNotMissing() throws {
        for state in 0...5 {
            let value = try decode("{\"bat\":[0,\(state)],\"bats\":{\"empty\":0,\"full\":100,\"bad\":101},\"f\":{\"stopped\":0,\"active\":1200,\"bad\":-1},\"wf\":{\"wlan0\":-62}}")
            XCTAssertEqual(value.batteryPercent, 0)
            XCTAssertEqual(value.batteryState?.rawValue, state)
            XCTAssertEqual(value.batteriesPercent, ["empty": 0, "full": 100])
            XCTAssertEqual(value.fanRPM, ["stopped": 0, "active": 1200])
            XCTAssertEqual(value.wifiSignalDBm, ["wlan0": -62])
        }
    }

    func testAbsentAndMalformedOptionalHardwareDoesNotInventCapabilities() throws {
        let absent = try decode("{}")
        XCTAssertNil(absent.cpuCoreUsagePercent)
        XCTAssertNil(absent.cpuBreakdown)
        XCTAssertNil(absent.diskIO)
        XCTAssertNil(absent.batteryPercent)
        XCTAssertNil(absent.batteryState)
        XCTAssertTrue(absent.networkInterfaces.isEmpty)
        XCTAssertTrue(absent.fanRPM.isEmpty)
        XCTAssertTrue(absent.wifiSignalDBm.isEmpty)
        XCTAssertTrue(absent.batteriesPercent.isEmpty)
        let malformed = try decode(#"{"cpub":[1],"dios":[1,2],"diot":[1],"bat":[101,99]}"#)
        XCTAssertNil(malformed.cpuBreakdown)
        XCTAssertNil(malformed.diskIO)
        XCTAssertNil(malformed.diskTotalReadBytes)
        XCTAssertNil(malformed.batteryPercent)
        XCTAssertNil(malformed.batteryState)
        XCTAssertNil(try decode(#"{"bat":[50]}"#).batteryPercent)
        XCTAssertNil(try decode(#"{"bat":[50,2.5]}"#).batteryState)
    }
}
