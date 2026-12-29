import XCTest
@testable import DashboardCore

final class PrometheusAndFleetTests: XCTestCase {

    // MARK: - PrometheusTextParser

    func testParsesPrometheusAndOpenMetricsWithMetadataLabelsTimestampsAndExemplars() throws {
        let payload = """
        # HELP http_requests_total Total HTTP requests\\nacross all routes\\\\v1
        # TYPE http_requests_total counter
        # UNIT http_requests_total requests
        http_requests_total{method="GET",path="/api/v1,status=\\"ok\\"}#1",} 1024 1700000000000
        http_requests_total{method="POST",path="/submit"} 1.5e2 1700000005.25 # {trace_id="abc123"} 0.042 1700000005.5

        # TYPE http_request_duration_seconds histogram
        http_request_duration_seconds_bucket{le="0.1"} 10
        http_request_duration_seconds_bucket{le="+Inf"} 12
        http_request_duration_seconds_sum 1.85
        http_request_duration_seconds_count 12

        # TYPE custom_flag untyped
        custom_flag{} 0
        # EOF
        ignored_after_eof 999
        """

        let doc = try PrometheusTextParser.parse(payload, mode: .strict)
        XCTAssertTrue(doc.hasEOFMarker)
        XCTAssertTrue(doc.warnings.isEmpty)
        XCTAssertEqual(doc.samples.count, 7)
        XCTAssertNil(doc.latestValue(named: "ignored_after_eof"))

        let reqFamily = try XCTUnwrap(doc.family(named: "http_requests_total"))
        XCTAssertEqual(reqFamily.type, .counter)
        XCTAssertEqual(reqFamily.unit, "requests")
        XCTAssertEqual(reqFamily.help, "Total HTTP requests\nacross all routes\\v1")
        XCTAssertEqual(reqFamily.samples.count, 2)

        let getSample = reqFamily.samples[0]
        XCTAssertEqual(getSample.labels["method"], "GET")
        XCTAssertEqual(getSample.labels["path"], #"/api/v1,status="ok"}#1"#)
        XCTAssertEqual(getSample.value, 1024)
        XCTAssertEqual(getSample.timestamp, Date(timeIntervalSince1970: 1_700_000_000))

        let postSample = reqFamily.samples[1]
        XCTAssertEqual(postSample.value, 150)
        XCTAssertEqual(postSample.timestamp, Date(timeIntervalSince1970: 1_700_000_005.25))
        XCTAssertEqual(postSample.exemplar?.labels, ["trace_id": "abc123"])
        XCTAssertEqual(postSample.exemplar?.value, 0.042)
        XCTAssertEqual(postSample.exemplar?.timestamp, Date(timeIntervalSince1970: 1_700_000_005.5))

        let histFamily = try XCTUnwrap(doc.family(named: "http_request_duration_seconds"))
        XCTAssertEqual(histFamily.type, .histogram)
        XCTAssertEqual(histFamily.samples.count, 4)

        let untypedFamily = try XCTUnwrap(doc.family(named: "custom_flag"))
        XCTAssertEqual(untypedFamily.type, .unknown)
        XCTAssertEqual(untypedFamily.samples.first?.labels, [:])
        XCTAssertEqual(untypedFamily.samples.first?.value, 0)

        XCTAssertEqual(doc.sum(named: "http_requests_total"), 1174)
        XCTAssertEqual(doc.latestValue(named: "http_requests_total"), 150)
        XCTAssertEqual(doc.latestValue(named: "http_requests_total", matching: ["method": "GET"]), 1024)
    }

    func testHandlesSpecialValuesAndCRLFEscapes() throws {
        let payload = "metric_pos_inf +Inf\r\nmetric_neg_inf -Inf\r\nmetric_nan NaN\r\nmetric_zero -0.0\r\n"
        let doc = try PrometheusTextParser.parse(data: Data(payload.utf8), mode: .strict)

        XCTAssertEqual(doc.latestValue(named: "metric_pos_inf"), Double.infinity)
        XCTAssertEqual(doc.latestValue(named: "metric_neg_inf"), -Double.infinity)
        let nanValue = try XCTUnwrap(doc.latestValue(named: "metric_nan"))
        XCTAssertTrue(nanValue.isNaN)
        XCTAssertEqual(doc.latestValue(named: "metric_zero"), 0)

        XCTAssertNil(doc.sum(named: "metric_nan"))
        XCTAssertNil(doc.sum(named: "metric_pos_inf"))

        let stats = doc.toStatistics(limit: 10)
        XCTAssertEqual(stats.count, 4)
        XCTAssertEqual(stats[0].value, .missing)
        XCTAssertEqual(stats[1].value, .missing)
        XCTAssertEqual(stats[2].value, .missing)
        XCTAssertEqual(stats[3].value, .number(0))
    }

    func testEnforcesByteSampleAndLabelBounds() throws {
        let oversized = String(repeating: "a 1\n", count: 50)
        XCTAssertThrowsError(try PrometheusTextParser.parse(oversized, maximumBytes: 32)) { error in
            guard case PrometheusParseError.payloadTooLarge(_, let limit) = error else {
                return XCTFail("Expected payloadTooLarge, got \(error)")
            }
            XCTAssertEqual(limit, 32)
        }

        let manySamples = (0..<10).map { "m_\($0) \($0)" }.joined(separator: "\n")
        XCTAssertThrowsError(try PrometheusTextParser.parse(manySamples, maximumSamples: 5)) { error in
            XCTAssertEqual(error as? PrometheusParseError, .sampleLimitExceeded(limit: 5))
        }

        let tooManyLabels = #"m{a="1",b="2",c="3"} 1"#
        XCTAssertThrowsError(
            try PrometheusTextParser.parse(tooManyLabels, mode: .strict, maximumLabelsPerSample: 2)
        ) { error in
            guard case PrometheusParseError.malformedLine(let line, _) = error else {
                return XCTFail("Expected malformedLine, got \(error)")
            }
            XCTAssertEqual(line, 1)
        }
    }

    func testLenientVsStrictMalformedLines() throws {
        let mixed = """
        valid_metric 42
        123_bad_name 10
        missing_value
        bad_number{a="1"} not_a_number
        dup_label{a="1",a="2"} 1
        no_space{a="1"}99
        unterminated{a="oops} 1
        bad_escape{a="\\q"} 1
        second_valid{env="prod"} 7
        """

        let lenient = try PrometheusTextParser.parse(mixed, mode: .lenient)
        XCTAssertEqual(lenient.samples.count, 2)
        XCTAssertEqual(lenient.warnings.count, 7)
        XCTAssertEqual(lenient.latestValue(named: "valid_metric"), 42)
        XCTAssertEqual(lenient.latestValue(named: "second_valid", matching: ["env": "prod"]), 7)

        XCTAssertThrowsError(try PrometheusTextParser.parse(mixed, mode: .strict)) { error in
            guard case PrometheusParseError.malformedLine(let lineNumber, _) = error else {
                return XCTFail("Expected malformedLine, got \(error)")
            }
            XCTAssertEqual(lineNumber, 2)
        }
    }

    func testProjectsNodeExporterToHostSnapshot() throws {
        let scrape = """
        up 1 1700000500000
        node_cpu_utilization_percent 37.5
        node_memory_MemTotal_bytes 1000
        node_memory_MemAvailable_bytes 250
        node_filesystem_size_bytes{device="/dev/nvme0n1p2",mountpoint="/"} 2000
        node_filesystem_avail_bytes{device="/dev/nvme0n1p2",mountpoint="/"} 500
        node_filesystem_size_bytes{device="/dev/nvme0n1p1",mountpoint="/boot"} 100
        node_filesystem_avail_bytes{device="/dev/nvme0n1p1",mountpoint="/boot"} 90
        node_load1 1.25
        node_load5 1.10
        node_load15 0.95
        node_hwmon_temp_celsius{chip="coretemp",sensor="temp1"} 58.0
        node_hwmon_temp_celsius{chip="coretemp",sensor="temp2"} 64.5
        node_hwmon_temp_celsius{chip="nvme",sensor="temp1"} 42.0
        node_time_seconds 1700003600
        node_boot_time_seconds 1700000000
        """

        let doc = try PrometheusTextParser.parse(scrape, mode: .strict)
        let host = doc.toHostSnapshot(id: "prom-1", name: "nuc-01")

        XCTAssertEqual(host.id, "prom-1")
        XCTAssertEqual(host.name, "nuc-01")
        XCTAssertEqual(host.state, .up)
        XCTAssertEqual(host.sampledAt, Date(timeIntervalSince1970: 1_700_000_500))
        XCTAssertEqual(host.cpu, 37.5)
        XCTAssertEqual(host.memory ?? -1, 75.0, accuracy: 0.001)
        XCTAssertEqual(host.disk ?? -1, 75.0, accuracy: 0.001)
        XCTAssertEqual(host.uptimeSeconds ?? -1, 3600, accuracy: 0.001)
        XCTAssertEqual(host.loadAverage, [1.25, 1.10, 0.95])
        XCTAssertEqual(host.metrics?.temperaturesCelsius["coretemp"], 64.5)
        XCTAssertEqual(host.metrics?.temperaturesCelsius["nvme"], 42.0)
    }

    // MARK: - FleetHealthRollup

    func testEmptyFleetRollupReturnsUnknownAndFailsSLA() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let rollup = FleetHealthRollup.compute(hosts: [], at: now)

        XCTAssertEqual(rollup.sla.totalHosts, 0)
        XCTAssertNil(rollup.sla.availabilityPercent)
        XCTAssertNil(rollup.sla.freshAvailabilityPercent)
        XCTAssertFalse(rollup.sla.meetsTarget(99.0))
        XCTAssertNil(rollup.cpu)
        XCTAssertNil(rollup.memory)
        XCTAssertNil(rollup.disk)
        XCTAssertNil(rollup.temperature)
        XCTAssertTrue(rollup.hottestHosts.isEmpty)
        XCTAssertTrue(rollup.anomalies.isEmpty)
        XCTAssertEqual(rollup.overallState, .unknown)
        XCTAssertEqual(rollup.summary, "No hosts in fleet")
    }

    func testAggregateUtilizationHottestRankingAndSLAComputation() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        var hotMetrics = HostMetrics()
        hotMetrics.temperaturesCelsius = ["cpu": 82]

        var fallbackMetrics = HostMetrics()
        fallbackMetrics.cpuBreakdown = CPUBreakdown(userPercent: 35, systemPercent: 5, ioWaitPercent: 0, stealPercent: 0, idlePercent: 60)
        fallbackMetrics.memoryTotalBytes = 100
        fallbackMetrics.memoryUsedBytes = 50
        fallbackMetrics.diskTotalBytes = 200
        fallbackMetrics.diskUsedBytes = 60

        let hosts: [HostSnapshot] = [
            HostSnapshot(id: "h1", name: "alpha", status: "up", sampledAt: now.addingTimeInterval(-30), cpu: 20, memory: 40, disk: 30, bytesPerSecond: nil, history: []),
            HostSnapshot(id: "h2", name: "bravo", status: "up", sampledAt: now.addingTimeInterval(-20), cpu: 88, memory: 76, disk: 65, bytesPerSecond: nil, history: [], metrics: hotMetrics),
            HostSnapshot(id: "h3", name: "charlie", status: "up", sampledAt: now.addingTimeInterval(-300), cpu: nil, memory: nil, disk: nil, bytesPerSecond: nil, history: [], metrics: fallbackMetrics),
            HostSnapshot(id: "h4", name: "delta", status: "down", sampledAt: now.addingTimeInterval(-10), cpu: 10, memory: 20, disk: 25, bytesPerSecond: nil, history: []),
        ]

        let rollup = FleetHealthRollup.compute(hosts: hosts, at: now, configuration: FleetRollupConfiguration(topHottestLimit: 2))

        XCTAssertEqual(rollup.sla.totalHosts, 4)
        XCTAssertEqual(rollup.sla.upHosts, 3)
        XCTAssertEqual(rollup.sla.downHosts, 1)
        XCTAssertEqual(rollup.sla.staleHosts, 1)
        XCTAssertEqual(rollup.sla.freshUpHosts, 2)
        XCTAssertEqual(try XCTUnwrap(rollup.sla.availabilityPercent), 75.0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(rollup.sla.freshAvailabilityPercent), 50.0, accuracy: 0.001)
        XCTAssertFalse(rollup.sla.meetsTarget(90.0))
        XCTAssertTrue(rollup.sla.meetsTarget(75.0))

        let cpuStats = try XCTUnwrap(rollup.cpu)
        // CPU values: 20, 88, 40 (from breakdown 100-60), 10 -> avg 39.5, min 10, max 88, median 30
        XCTAssertEqual(cpuStats.sampleCount, 4)
        XCTAssertEqual(cpuStats.average, 39.5, accuracy: 0.001)
        XCTAssertEqual(cpuStats.minimum, 10.0, accuracy: 0.001)
        XCTAssertEqual(cpuStats.maximum, 88.0, accuracy: 0.001)
        XCTAssertEqual(cpuStats.median, 30.0, accuracy: 0.001)

        XCTAssertEqual(rollup.hottestHosts.count, 2)
        XCTAssertEqual(rollup.hottestHosts[0].id, "h2")
        XCTAssertEqual(rollup.hottestHosts[0].dominantMetric, .cpu)
        XCTAssertEqual(rollup.hottestHosts[1].id, "h3")

        XCTAssertEqual(rollup.overallState, .critical)
        XCTAssertTrue(rollup.summary.contains("3/4 up"))
        XCTAssertTrue(rollup.summary.contains("1 down"))
        XCTAssertTrue(rollup.summary.contains("hottest bravo"))

        let stats = rollup.toStatistics()
        XCTAssertEqual(stats.first(where: { $0.id == "fleet-availability" })?.value, .number(75.0))
        let healthItems = rollup.toHealthItems()
        XCTAssertEqual(healthItems.first?.state, .critical)
    }

    func testCrossHostPeerZScoreAnomalyDetectionAndConstantFleetSuppression() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // Constant fleet: stdDev == 0 must produce zero anomalies without NaN/div-by-zero
        let identicalHosts = (1...6).map { index in
            HostSnapshot(
                id: "flat-\(index)",
                name: "flat-\(index)",
                status: "up",
                sampledAt: now,
                cpu: 25,
                memory: 50,
                disk: 40,
                bytesPerSecond: nil,
                history: []
            )
        }
        let flatRollup = FleetHealthRollup.compute(hosts: identicalHosts, at: now)
        XCTAssertTrue(flatRollup.anomalies.isEmpty)
        XCTAssertEqual(flatRollup.overallState, .healthy)

        // 11-host fleet with 10 normal nodes around ~20% CPU and 1 runaway node at 94% CPU (z > 3.0 -> critical)
        let normalCPUs = [19.0, 20.0, 21.0, 20.0, 18.0, 22.0, 20.0, 19.0, 21.0, 20.0]
        var fleet = normalCPUs.enumerated().map { idx, cpu in
            HostSnapshot(
                id: "node-\(idx)",
                name: "node-\(idx)",
                status: "up",
                sampledAt: now,
                cpu: cpu,
                memory: 40,
                disk: 40,
                bytesPerSecond: nil,
                history: []
            )
        }
        fleet.append(HostSnapshot(
            id: "node-hot",
            name: "node-hot",
            status: "up",
            sampledAt: now,
            cpu: 94.0,
            memory: 40,
            disk: 40,
            bytesPerSecond: nil,
            history: []
        ))

        let rollup = FleetHealthRollup.compute(hosts: fleet, at: now)
        let cpuAnomaly = try XCTUnwrap(rollup.anomalies.first(where: { $0.hostID == "node-hot" && $0.metric == .cpu }))
        XCTAssertEqual(cpuAnomaly.scope, .fleetPeer)
        XCTAssertEqual(cpuAnomaly.direction, .spike)
        XCTAssertEqual(cpuAnomaly.severity, .critical)
        XCTAssertGreaterThanOrEqual(cpuAnomaly.zScore, 3.0)
        XCTAssertEqual(rollup.overallState, .critical)
    }

    func testHistoricalZScoreDetectsSpikesAndDrops() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let cpuBaseline = [20.0, 21.0, 19.0, 20.0, 22.0, 18.0, 21.0, 19.0, 20.0, 20.0]
        let memBaseline = [70.0, 71.0, 69.0, 70.0, 72.0, 68.0, 71.0, 69.0, 70.0, 70.0]
        let history = zip(cpuBaseline, memBaseline).enumerated().map { offset, pair in
            MetricPoint(
                date: now.addingTimeInterval(Double(offset - 10) * 60),
                cpu: pair.0,
                memory: pair.1
            )
        }

        let host = HostSnapshot(
            id: "db-1",
            name: "db-1",
            status: "up",
            sampledAt: now,
            cpu: 78.0,   // huge spike over ~20% baseline
            memory: 25.0, // huge drop under ~70% baseline
            disk: 40.0,
            bytesPerSecond: nil,
            history: history
        )

        let anomalies = FleetHealthRollup.detectHistoricalAnomalies(for: host)
        let cpuAnomaly = try XCTUnwrap(anomalies.first(where: { $0.metric == .cpu }))
        XCTAssertEqual(cpuAnomaly.scope, .hostHistory)
        XCTAssertEqual(cpuAnomaly.direction, .spike)
        XCTAssertEqual(cpuAnomaly.severity, .critical)
        XCTAssertGreaterThan(cpuAnomaly.zScore, 10.0)

        let memAnomaly = try XCTUnwrap(anomalies.first(where: { $0.metric == .memory }))
        XCTAssertEqual(memAnomaly.scope, .hostHistory)
        XCTAssertEqual(memAnomaly.direction, .drop)
        XCTAssertEqual(memAnomaly.severity, .critical)
        XCTAssertLessThan(memAnomaly.zScore, -10.0)
    }

    func testConfigurationSanitizesInvalidParameters() {
        let config = FleetRollupConfiguration(
            staleAfter: -50,
            warningZScore: .nan,
            criticalZScore: 1.0,
            minimumAnomalySampleCount: 1,
            targetAvailabilityPercent: 150,
            warningUtilizationPercent: 90,
            criticalUtilizationPercent: 70,
            temperatureScaleMaximumCelsius: -10,
            topHottestLimit: 0
        )

        XCTAssertEqual(config.staleAfter, 0)
        XCTAssertEqual(config.warningZScore, 2.0)
        XCTAssertEqual(config.criticalZScore, 2.0)
        XCTAssertEqual(config.minimumAnomalySampleCount, 3)
        XCTAssertEqual(config.targetAvailabilityPercent, 100.0)
        XCTAssertEqual(config.warningUtilizationPercent, 90.0)
        XCTAssertEqual(config.criticalUtilizationPercent, 90.0)
        XCTAssertEqual(config.temperatureScaleMaximumCelsius, 100.0)
        XCTAssertEqual(config.topHottestLimit, 1)
    }
}
