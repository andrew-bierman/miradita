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
    func testPeaksArcPoolsFilesystemIOAndGPUDetailsDecodeWithUnits() throws {
        let gib = 1_073_741_824.0, mib = 1_048_576.0
        let value = try metrics(#"""
        {
          "mz": 2, "cpum": 88.5, "mm": 12, "bm": [1048576, 2097152], "nsm": 7, "nrm": 8,
          "diom": [4096, 8192], "drm": 7, "dwm": 8, "diosm": [1, 2, 3, 4, 5, 600],
          "efs": {"data": {"d": 100, "du": 25, "rb": 10, "wb": 20, "tr": 1073741824, "tw": 2147483648,
            "rm": 50, "wm": 60, "rbm": 3145728, "wbm": 4194304,
            "dios": [1.5, 2.5, 3.5, 4.5, 5.5, 650], "diosm": [6, 7, 8, 9, 10, 700]}},
          "g": {"gpu0": {"n": "RTX", "u": 10, "mu": 512, "mt": 2048, "p": 100, "pp": 120,
            "e": {"3D": 25.5, "Compute": 0, "invalid": -2}}},
          "z": {
            "tank": {"n": "tank", "hu": false, "hi": false, "raw": true, "d": 1000, "du": 250, "rb": 123, "wb": 456, "h": "ONLINE"},
            "secret": {"n": " ", "hu": true, "hi": true, "raw": false, "d": -1, "du": -1, "rb": -1, "wb": -1, "h": ""}
          }
        }
        """#)
        XCTAssertEqual(value.memoryARCBytes, 2 * gib)
        XCTAssertEqual(value.maxCPUPercent, 88.5)
        XCTAssertEqual(value.maxMemoryUsedBytes, 12 * gib)
        XCTAssertEqual(value.maxNetworkUploadBytesPerSecond, 1_048_576)
        XCTAssertEqual(value.maxNetworkDownloadBytesPerSecond, 2_097_152)
        XCTAssertEqual(value.maxDiskReadBytesPerSecond, 4_096)
        XCTAssertEqual(value.maxDiskWriteBytesPerSecond, 8_192)
        XCTAssertEqual(value.maxDiskIO?.readTimePercent, 1)
        XCTAssertEqual(value.maxDiskIO?.utilizationPercent, 3)
        XCTAssertEqual(value.maxDiskIO?.weightedIOPercent, 600)

        let fs = try XCTUnwrap(value.filesystems.first)
        XCTAssertEqual(fs.totalReadBytes, gib)
        XCTAssertEqual(fs.totalWriteBytes, 2 * gib)
        XCTAssertEqual(fs.diskIO?.readTimePercent, 1.5)
        XCTAssertEqual(fs.diskIO?.weightedIOPercent, 650)
        XCTAssertEqual(fs.maxReadBytesPerSecond, 3 * mib, "Native byte rate wins over legacy MiB rate")
        XCTAssertEqual(fs.maxWriteBytesPerSecond, 4 * mib)
        XCTAssertEqual(fs.maxDiskIO?.utilizationPercent, 8)
        XCTAssertEqual(fs.maxDiskIO?.weightedIOPercent, 700)

        let gpu = try XCTUnwrap(value.gpus.first)
        XCTAssertEqual(gpu.packagePowerWatts, 120)
        XCTAssertEqual(gpu.engines, ["3D": 25.5, "Compute": 0])

        XCTAssertEqual(value.zfsPools.map(\.id), ["secret", "tank"])
        let secret = value.zfsPools[0], pool = value.zfsPools[1]
        XCTAssertEqual(secret.name, "secret", "Blank pool names fall back to their stable key")
        XCTAssertNil(secret.totalBytes); XCTAssertNil(secret.usedBytes)
        XCTAssertNil(secret.readBytesPerSecond); XCTAssertNil(secret.writeBytesPerSecond)
        XCTAssertNil(secret.health)
        XCTAssertTrue(secret.hideUsage); XCTAssertTrue(secret.hideIO)
        XCTAssertEqual(pool.name, "tank")
        XCTAssertEqual(pool.totalBytes, 1000 * gib)
        XCTAssertEqual(pool.usedBytes, 250 * gib)
        XCTAssertEqual(pool.readBytesPerSecond, 123)
        XCTAssertEqual(pool.writeBytesPerSecond, 456)
        XCTAssertEqual(pool.health, "ONLINE")
        XCTAssertTrue(pool.rawCapacity)
        XCTAssertFalse(pool.hideUsage); XCTAssertFalse(pool.hideIO)
    }
    func testPeakLegacyFallbacksAndMalformedValuesStayUnavailable() throws {
        let mib = 1_048_576.0
        let value = try metrics(#"{"cpum": -2, "mm": -1, "bm": [1], "nsm": 4, "nrm": 5, "diom": [1, 2, 3], "drm": 2, "dwm": 3, "diosm": [1, 2], "efs": {"data": {"rbm": -1, "rm": 4}}}"#)
        XCTAssertNil(value.maxCPUPercent)
        XCTAssertNil(value.maxMemoryUsedBytes)
        XCTAssertEqual(value.maxNetworkUploadBytesPerSecond, 4 * mib)
        XCTAssertEqual(value.maxNetworkDownloadBytesPerSecond, 5 * mib)
        XCTAssertEqual(value.maxDiskReadBytesPerSecond, 2 * mib, "A short native pair must fall back to the legacy rate")
        XCTAssertEqual(value.maxDiskWriteBytesPerSecond, 3 * mib)
        let noLegacy = try metrics(#"{"diom": [1, 2, 3]}"#)
        XCTAssertNil(noLegacy.maxDiskReadBytesPerSecond)
        XCTAssertNil(noLegacy.maxDiskWriteBytesPerSecond)
        XCTAssertNil(value.maxDiskIO)
        let fs = try XCTUnwrap(value.filesystems.first)
        XCTAssertEqual(fs.maxReadBytesPerSecond, 4 * mib)
        XCTAssertNil(fs.maxDiskIO)
    }
    func testContainerRecordsUseMegabyteUnitsAndNativeBandwidthPrecedence() throws {
        let json = #"""
        {"created":"2027-01-15 08:00:00.000Z","stats":[
          {"n":"web","c":12.5,"m":256,"b":[1048576,2097152],"ns":9,"nr":9},
          {"n":"db","c":0,"m":512,"ns":1,"nr":2},
          {"n":"  "},{"c":1},{"n":"negative","m":-1,"c":-2,"ns":-3,"nr":-4}
        ]}
        """#
        let record = try JSONDecoder().decode(ContainerStatsRecord.self, from: Data(json.utf8))
        let containers = containerMetrics(from: try XCTUnwrap(record.stats))
        XCTAssertEqual(containers.map(\.name), ["db", "negative", "web"])
        let db = containers[0], negative = containers[1], web = containers[2]
        XCTAssertEqual(db.cpuPercent, 0)
        XCTAssertEqual(db.memoryBytes, 512 * 1_048_576)
        XCTAssertEqual(db.networkUploadBytesPerSecond, 1 * 1_048_576)
        XCTAssertEqual(db.networkDownloadBytesPerSecond, 2 * 1_048_576)
        XCTAssertEqual(web.cpuPercent, 12.5)
        XCTAssertEqual(web.memoryBytes, 256 * 1_048_576)
        XCTAssertEqual(web.networkUploadBytesPerSecond, 1_048_576)
        XCTAssertEqual(web.networkDownloadBytesPerSecond, 2_097_152)
        XCTAssertNil(negative.cpuPercent); XCTAssertNil(negative.memoryBytes)
        XCTAssertNil(negative.networkUploadBytesPerSecond); XCTAssertNil(negative.networkDownloadBytesPerSecond)
    }
    func testInfoSummaryReportsOnlyPresentCapabilitiesAndOmitsEmptySummaries() throws {
        let json = #"""
        {"g":37.5,"dt":41.2,"rdn":" /dev/root ","efs":{"data":20,"bad":-1},
         "sv":[12,2],"pu":[5,1],"bat":[87,3],
         "wf":{"wlan0":{"s":"Home","r":-52},"empty":{"s":" ","r":null},"signal":{"s":"","r":-70}}}
        """#
        let info = try JSONDecoder().decode(SystemInfo.self, from: Data(json.utf8))
        let summary = info.summary
        XCTAssertFalse(summary.isEmpty)
        XCTAssertEqual(summary.gpuPercent, 37.5)
        XCTAssertEqual(summary.dashboardTemperatureCelsius, 41.2)
        XCTAssertEqual(summary.rootDiskName, "/dev/root")
        XCTAssertEqual(summary.extraFilesystemPercent, ["data": 20])
        XCTAssertEqual(summary.serviceTotal, 12); XCTAssertEqual(summary.serviceFailed, 2)
        XCTAssertEqual(summary.packageUpdatesTotal, 5); XCTAssertEqual(summary.packageUpdatesSecurity, 1)
        XCTAssertEqual(summary.batteryPercent, 87); XCTAssertEqual(summary.batteryState, .charging)
        XCTAssertEqual(summary.wifi["wlan0"], HostWiFiSummary(ssid: "Home", signalDBm: -52))
        XCTAssertEqual(summary.wifi["signal"], HostWiFiSummary(ssid: nil, signalDBm: -70))
        XCTAssertNil(summary.wifi["empty"])
        let empty = try JSONDecoder().decode(SystemInfo.self, from: Data(#"{"g":-1,"rdn":" ","efs":{"bad":-1},"sv":[],"pu":[],"bat":[-1,9],"wf":{"none":{"s":"","r":null}}}"#.utf8)).summary
        XCTAssertTrue(empty.isEmpty)
        let negative = try JSONDecoder().decode(SystemInfo.self, from: Data(#"{"sv":[-1,2],"pu":[3,-1]}"#.utf8)).summary
        XCTAssertNil(negative.serviceTotal); XCTAssertNil(negative.serviceFailed)
        XCTAssertEqual(negative.packageUpdatesTotal, 3); XCTAssertNil(negative.packageUpdatesSecurity)
        XCTAssertEqual(try JSONDecoder().decode(SystemInfo.self, from: Data(#"{"cpu":42,"mp":50}"#.utf8)).summary.isEmpty, true)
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
