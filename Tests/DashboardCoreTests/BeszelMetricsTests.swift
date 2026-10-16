import XCTest
@testable import DashboardCore

final class BeszelMetricsTests: XCTestCase {
    private func metrics(_ json: String) throws -> HostMetrics {
        try JSONDecoder().decode(BeszelStats.self, from: Data(json.utf8)).metrics
    }
    func testNativeBytesTakePrecedenceOverLegacyRatesIncludingZero() throws {
        let value = try metrics(#"{"b":[0,2048],"ns":9,"nr":9,"dio":[4096,0],"dr":9,"dw":9}"#)
        XCTAssertEqual(value.networkUploadBytesPerSecond, 0)
        XCTAssertEqual(value.networkDownloadBytesPerSecond, 2048)
        XCTAssertEqual(value.diskReadBytesPerSecond, 4096)
        XCTAssertEqual(value.diskWriteBytesPerSecond, 0)
    }
    func testCapacityAndLegacyRateUnitsAreBinary() throws {
        let value = try metrics(#"{"m":16,"mu":8,"mb":2,"s":4,"su":0,"d":512,"du":128,"dp":25,"ns":1.5,"nr":2,"dr":3,"dw":0.5}"#)
        XCTAssertEqual(value.memoryTotalBytes, 17_179_869_184)
        XCTAssertEqual(value.memoryUsedBytes, 8_589_934_592)
        XCTAssertEqual(value.memoryCacheBytes, 2_147_483_648)
        XCTAssertEqual(value.swapTotalBytes, 4_294_967_296)
        XCTAssertEqual(value.swapUsedBytes, 0)
        XCTAssertEqual(value.diskTotalBytes, 549_755_813_888)
        XCTAssertEqual(value.diskUsedBytes, 137_438_953_472)
        XCTAssertEqual(value.diskPercent, 25)
        XCTAssertEqual(value.networkUploadBytesPerSecond, 1_572_864)
        XCTAssertEqual(value.networkDownloadBytesPerSecond, 2_097_152)
        XCTAssertEqual(value.diskReadBytesPerSecond, 3_145_728)
        XCTAssertEqual(value.diskWriteBytesPerSecond, 524_288)
    }
    func testMissingAndInvalidMeasurementsStayUnavailable() throws {
        let value = try metrics(#"{"m":-1,"mu":1e200,"b":[1],"dio":[],"la":[1,2],"t":{"cold":-2}}"#)
        XCTAssertNil(value.memoryTotalBytes)
        XCTAssertEqual(value.memoryUsedBytes, 1e200 * 1_073_741_824) // finite after scaling; no invented cap
        XCTAssertNil(value.networkUploadBytesPerSecond)
        XCTAssertNil(value.diskReadBytesPerSecond)
        XCTAssertNil(value.loadAverage)
        XCTAssertEqual(value.temperaturesCelsius["cold"], -2)
        XCTAssertTrue(value.filesystems.isEmpty)
        XCTAssertTrue(value.gpus.isEmpty)
        XCTAssertNil(nonnegative(.infinity))
        XCTAssertNil(nonnegative(.nan))
        XCTAssertNil(try metrics(#"{"m":1e300}"#).memoryTotalBytes) // finite input overflows GiB-to-byte conversion
    }
    func testHardwareBreakdownsRetainIdentityAndUnits() throws {
        let value = try metrics(#"{"la":[1,2,3],"t":{"CPU":52},"efs":{"ssd":{"d":1,"du":0.5,"rb":0,"r":5,"w":2}},"g":{"gpu0":{"n":"Integrated","u":0,"mu":512,"mt":2048,"p":5}}}"#)
        XCTAssertEqual(value.loadAverage, [1, 2, 3])
        XCTAssertEqual(value.temperaturesCelsius["CPU"], 52)
        let fs = try XCTUnwrap(value.filesystems.first)
        XCTAssertEqual(fs.id, "ssd")
        XCTAssertEqual(fs.totalBytes, 1_073_741_824)
        XCTAssertEqual(fs.usedBytes, 536_870_912)
        XCTAssertEqual(fs.readBytesPerSecond, 0)
        XCTAssertEqual(fs.writeBytesPerSecond, 2_097_152)
        let gpu = try XCTUnwrap(value.gpus.first)
        XCTAssertEqual(gpu.id, "gpu0")
        XCTAssertEqual(gpu.name, "Integrated")
        XCTAssertEqual(gpu.usagePercent, 0)
        XCTAssertEqual(gpu.memoryUsedBytes, 536_870_912)
        XCTAssertEqual(gpu.memoryTotalBytes, 2_147_483_648)
        XCTAssertEqual(gpu.powerWatts, 5)
    }
    func testHardwareOrderingAndMissingNamesAreStableAcrossSamples() throws {
        let value = try metrics(#"{"efs":{"z":{"r":2,"wb":0,"w":9},"a":{"rb":-1,"r":1}},"g":{"z":{"mu":-1},"a":{"u":0}}}"#)
        XCTAssertEqual(value.filesystems.map(\.id), ["a", "z"])
        XCTAssertEqual(value.filesystems[0].readBytesPerSecond, 1_048_576)
        XCTAssertEqual(value.filesystems[1].writeBytesPerSecond, 0, "Native zero must win over a legacy rate")
        XCTAssertEqual(value.gpus.map(\.id), ["a", "z"])
        XCTAssertEqual(value.gpus.map(\.name), ["a", "z"], "Stable hardware ID is the fallback name")
        XCTAssertNil(value.gpus[1].memoryUsedBytes)
        XCTAssertEqual(value.gpus[0].usagePercent, 0)
    }
    func testFixtureExtendedHistoryIsDatedAndRepeatable() async throws {
        let provider = FixtureProvider()
        let first = try await provider.fetch()
        let second = try await provider.fetch()
        XCTAssertEqual(first[0].history.map { $0.metrics?.networkUploadBytesPerSecond }, second[0].history.map { $0.metrics?.networkUploadBytesPerSecond })
        XCTAssertEqual(first[0].metrics?.diskReadBytesPerSecond, first[0].history.last?.metrics?.diskReadBytesPerSecond)
        XCTAssertEqual(first[0].sampledAt, first[0].history.last?.date)
        XCTAssertEqual(first[0].agentVersion, "0.21.0")
    }
}
