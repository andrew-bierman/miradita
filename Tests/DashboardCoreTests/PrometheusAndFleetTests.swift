import XCTest
import Foundation
@testable import DashboardCore

final class PrometheusAndFleetTests: XCTestCase {
    private let referenceNow = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeHost(
        id: String,
        name: String? = nil,
        status: String = "up",
        ageSeconds: TimeInterval = 15,
        cpu: Double? = nil,
        memory: Double? = nil,
        disk: Double? = nil,
        bytesPerSecond: Double? = nil
    ) -> HostSnapshot {
        HostSnapshot(
            id: id,
            name: name ?? id,
            status: status,
            sampledAt: referenceNow.addingTimeInterval(-ageSeconds),
            cpu: cpu,
            memory: memory,
            disk: disk,
            bytesPerSecond: bytesPerSecond,
            history: []
        )
    }

    // MARK: - PrometheusTextParser

    func testParsesPrometheusMetadataLabelsValuesAndTimestamps() {
        let payload = """
        # HELP node_cpu_seconds_total Seconds the CPUs spent in each mode.\\nPath C:\\\\metrics.
        # TYPE node_cpu_seconds_total counter
        # UNIT node_cpu_seconds_total seconds
        # Free-form comment that should be ignored
        node_cpu_seconds_total{cpu="0",mode="user"} 1234.5 1700000000000
        node_cpu_seconds_total{cpu="0",mode="system",} 42.25 1700000000.5
        node_memory_MemAvailable_bytes{} 8.5e+9
        up 1
        """

        let exposition = PrometheusTextParser.parse(payload)
        XCTAssertEqual(exposition.skippedLines, 0)
        XCTAssertEqual(exposition.samples.count, 4)
        XCTAssertEqual(exposition.typeByMetric["node_cpu_seconds_total"], PrometheusMetricType.counter)
        XCTAssertEqual(exposition.unitByMetric["node_cpu_seconds_total"], "seconds")
        XCTAssertEqual(
            exposition.helpByMetric["node_cpu_seconds_total"],
            "Seconds the CPUs spent in each mode.\nPath C:\\metrics."
        )

        let userSample = exposition.samples(named: "node_cpu_seconds_total", labels: ["mode": "user"]).first
        XCTAssertEqual(userSample?.labels, ["cpu": "0", "mode": "user"])
        XCTAssertEqual(userSample?.value, 1234.5)
        XCTAssertEqual(userSample?.timestampMilliseconds, 1_700_000_000_000)
        XCTAssertEqual(userSample?.timestamp, Date(timeIntervalSince1970: 1_700_000_000))

        let sysSample = exposition.samples(named: "node_cpu_seconds_total", labels: ["mode": "system"]).first
        XCTAssertEqual(sysSample?.value, 42.25)
        XCTAssertEqual(sysSample?.timestampMilliseconds, 1_700_000_000_500)

        XCTAssertEqual(exposition.firstValue(named: "node_memory_MemAvailable_bytes"), 8_500_000_000)
        XCTAssertEqual(exposition.firstValue(named: "up"), 1)
        XCTAssertEqual(exposition.sum(named: "node_cpu_seconds_total", labels: ["cpu": "0"]) ?? 0, 1276.75, accuracy: 1e-9)
    }

    func testParsesEscapedLabelValuesSpecialFloatsExemplarsCRLFAndEOF() {
        let payload = [
            "# TYPE http_request_duration_seconds histogram",
            "http_request_duration_seconds_bucket{path=\"/a,b{c}=\\\"d\\\"\\nline\",le=\"+Inf\"} 9 1700000001000 # {trace_id=\"abc123\"} 0.42 1700000001.0",
            "probe_latency_seconds +Inf",
            "probe_floor_seconds -Inf",
            "probe_missing_seconds NaN",
            "# EOF",
            "ignored_after_eof 99",
        ].joined(separator: "\r\n")

        let exposition = PrometheusTextParser.parse(payload)
        XCTAssertEqual(exposition.skippedLines, 0)
        XCTAssertEqual(exposition.samples.count, 4)
        XCTAssertNil(exposition.firstValue(named: "ignored_after_eof"))

        let bucket = exposition.samples(named: "http_request_duration_seconds_bucket").first
        XCTAssertEqual(bucket?.labels["path"], "/a,b{c}=\"d\"\nline")
        XCTAssertEqual(bucket?.labels["le"], "+Inf")
        XCTAssertEqual(bucket?.value, 9)
        XCTAssertEqual(bucket?.timestampMilliseconds, 1_700_000_001_000)

        XCTAssertEqual(exposition.firstValue(named: "probe_latency_seconds"), Double.infinity)
        XCTAssertEqual(exposition.firstValue(named: "probe_floor_seconds"), -Double.infinity)
        XCTAssertTrue(exposition.firstValue(named: "probe_missing_seconds")?.isNaN == true)
        XCTAssertNil(exposition.sum(named: "probe_missing_seconds"))

        let families = exposition.families()
        let histogramFamily = families.first { $0.name == "http_request_duration_seconds" }
        XCTAssertEqual(histogramFamily?.type, PrometheusMetricType.histogram)
        XCTAssertEqual(histogramFamily?.samples.count, 1)
    }

    func testSkipsMalformedLinesWithoutFailingValidSamples() {
        let payload = """
        123invalid_metric 5
        unterminated_label{env="prod 10
        bad_escape{k="\\q"} 1
        missing_value
        too_many_tokens 1 2 3
        bad_timestamp 12 not_a_timestamp
        valid_metric{env="prod"} 7.5
        """

        let exposition = PrometheusTextParser.parse(payload)
        XCTAssertEqual(exposition.skippedLines, 6)
        XCTAssertEqual(exposition.samples.count, 1)
        XCTAssertEqual(exposition.firstValue(named: "valid_metric", labels: ["env": "prod"]), 7.5)
    }

    // MARK: - FleetHealthRollup

    func testEmptyFleetProducesNilAggregatesAndZeroCounts() {
        let rollup = FleetHealthRollup.compute(hosts: [], now: referenceNow)
        XCTAssertEqual(rollup.totalHosts, 0)
        XCTAssertEqual(rollup.upHosts, 0)
        XCTAssertEqual(rollup.healthyHosts, 0)
        XCTAssertNil(rollup.availabilityPercent)
        XCTAssertNil(rollup.healthyAvailabilityPercent)
        XCTAssertNil(rollup.cpu)
        XCTAssertNil(rollup.memory)
        XCTAssertNil(rollup.disk)
        XCTAssertNil(rollup.totalNetworkBytesPerSecond)
        XCTAssertTrue(rollup.hottestHosts.isEmpty)
        XCTAssertTrue(rollup.anomalies.isEmpty)
    }

    func testComputesStateCountsAvailabilityAggregatesAndHottestHostRanking() {
        let hosts = [
            makeHost(id: "h1", name: "alpha", status: "up", ageSeconds: 10, cpu: 20, memory: 40, disk: 50, bytesPerSecond: 1000),
            makeHost(id: "h2", name: "bravo", status: "up", ageSeconds: 300, cpu: 92, memory: 88, disk: 70, bytesPerSecond: 2500),
            makeHost(id: "h3", name: "charlie", status: "down", ageSeconds: 20, cpu: .nan, memory: 60, disk: 95, bytesPerSecond: -5),
            makeHost(id: "h4", name: "delta", status: "paused", ageSeconds: 15, cpu: 10, memory: nil, disk: nil, bytesPerSecond: 500),
        ]

        let rollup = FleetHealthRollup.compute(hosts: hosts, now: referenceNow)
        XCTAssertEqual(rollup.totalHosts, 4)
        XCTAssertEqual(rollup.upHosts, 2)
        XCTAssertEqual(rollup.downHosts, 1)
        XCTAssertEqual(rollup.pausedHosts, 1)
        XCTAssertEqual(rollup.staleHosts, 1)
        XCTAssertEqual(rollup.healthyHosts, 1)
        XCTAssertEqual(rollup.availabilityPercent ?? 0, 50.0, accuracy: 1e-9)
        XCTAssertEqual(rollup.healthyAvailabilityPercent ?? 0, 25.0, accuracy: 1e-9)

        XCTAssertEqual(rollup.cpu?.sampleCount, 3)
        XCTAssertEqual(rollup.cpu?.minimum ?? 0, 10.0, accuracy: 1e-9)
        XCTAssertEqual(rollup.cpu?.maximum ?? 0, 92.0, accuracy: 1e-9)
        XCTAssertEqual(rollup.cpu?.average ?? 0, 40.6666666667, accuracy: 1e-6)

        XCTAssertEqual(rollup.memory?.sampleCount, 3)
        XCTAssertEqual(rollup.disk?.sampleCount, 3)
        XCTAssertEqual(rollup.totalNetworkBytesPerSecond ?? 0, 4000.0, accuracy: 1e-9)

        XCTAssertEqual(rollup.hottestHosts.map(\.id), ["h2", "h3", "h1", "h4"])
        XCTAssertEqual(rollup.hottestHosts.first?.peakMetric, FleetUtilizationMetric.cpu)
        XCTAssertEqual(rollup.hottestHosts.first?.peakPercent, 92)
        XCTAssertEqual(rollup.topHottestHosts(limit: 2).map(\.id), ["h2", "h3"])
    }

    func testZScoreAnomalyDetectionFlagsOutlierAndIgnoresUniformOrSmallFleets() {
        let uniform = [
            makeHost(id: "u1", cpu: 50, memory: 50, disk: 50),
            makeHost(id: "u2", cpu: 50, memory: 50, disk: 50),
            makeHost(id: "u3", cpu: 50, memory: 50, disk: 50),
        ]
        XCTAssertTrue(FleetHealthRollup.compute(hosts: uniform, now: referenceNow).anomalies.isEmpty)

        let small = [
            makeHost(id: "s1", cpu: 5),
            makeHost(id: "s2", cpu: 99),
        ]
        XCTAssertTrue(FleetHealthRollup.compute(hosts: small, now: referenceNow).anomalies.isEmpty)

        // Five normal hosts around ~20% CPU plus one runaway host at 98% CPU (z > 2.2).
        let skewed = [
            makeHost(id: "n1", name: "node-1", cpu: 18, memory: 40, disk: 50),
            makeHost(id: "n2", name: "node-2", cpu: 20, memory: 41, disk: 51),
            makeHost(id: "n3", name: "node-3", cpu: 21, memory: 39, disk: 49),
            makeHost(id: "n4", name: "node-4", cpu: 19, memory: 40, disk: 50),
            makeHost(id: "n5", name: "node-5", cpu: 22, memory: 40, disk: 50),
            makeHost(id: "hot", name: "node-hot", cpu: 98, memory: 40, disk: 50),
        ]
        let rollup = FleetHealthRollup.compute(hosts: skewed, now: referenceNow, zScoreThreshold: 2.0)
        XCTAssertEqual(rollup.anomalies.count, 1)
        XCTAssertEqual(rollup.anomalies.first?.hostID, "hot")
        XCTAssertEqual(rollup.anomalies.first?.metric, FleetUtilizationMetric.cpu)
        XCTAssertEqual(rollup.anomalies.first?.value, 98)
        XCTAssertGreaterThan(rollup.anomalies.first?.zScore ?? 0, 2.0)
    }

    func testHottestHostTieBreakIsDeterministicByNameThenID() {
        let hosts = [
            makeHost(id: "b", name: "Same", cpu: 50),
            makeHost(id: "a", name: "Same", cpu: 50),
            makeHost(id: "c", name: "Alpha", cpu: 50),
        ]
        let rollup = FleetHealthRollup.compute(hosts: hosts, now: referenceNow)
        XCTAssertEqual(rollup.hottestHosts.map(\.id), ["c", "a", "b"])
    }
}
