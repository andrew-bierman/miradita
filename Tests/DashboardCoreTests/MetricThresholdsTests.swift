import XCTest
@testable import DashboardCore

final class MetricThresholdsTests: XCTestCase {
    func testBoundaryEqualityMatchesWarningAndCritical() {
        let thresholds = MetricThresholds.defaults

        XCTAssertEqual(thresholds.evaluate(74.9, for: .cpu), .healthy)
        XCTAssertEqual(thresholds.evaluate(75.0, for: .cpu), .warning)
        XCTAssertEqual(thresholds.evaluate(89.9, for: .cpu), .warning)
        XCTAssertEqual(thresholds.evaluate(90.0, for: .cpu), .critical)
        XCTAssertEqual(thresholds.evaluate(100.0, for: .cpu), .critical)

        XCTAssertEqual(thresholds.evaluate(70.0, for: .temperature), .warning)
        XCTAssertEqual(thresholds.evaluate(85.0, for: .temperature), .critical)
    }

    func testEqualWarningAndCriticalPrefersCriticalAtBoundary() {
        let rule = MetricThresholdRule(warning: 80, critical: 80, in: 0...100)
        XCTAssertEqual(rule.evaluate(79.9), .healthy)
        XCTAssertEqual(rule.evaluate(80.0), .critical)
    }

    func testNilAndNonFiniteMetricsReturnUnknown() {
        let thresholds = MetricThresholds.defaults

        XCTAssertEqual(thresholds.evaluate(nil, for: .cpu), .unknown)
        XCTAssertEqual(thresholds.evaluate(nil, for: .temperature), .unknown)
        XCTAssertEqual(thresholds.evaluate(Double.nan, for: .ram), .unknown)
        XCTAssertEqual(thresholds.evaluate(Double.infinity, for: .disk), .unknown)

        let emptyEvaluation = thresholds.evaluate(HostMetrics())
        XCTAssertEqual(emptyEvaluation.overallState, .unknown)
        XCTAssertEqual(emptyEvaluation.summary, "All metrics unavailable")
        XCTAssertTrue(emptyEvaluation.readings.allSatisfy { $0.state == .unknown })
    }

    func testInvertedAndOutOfRangeThresholdsAreClamped() {
        let inverted = MetricThresholdRule(warning: 95, critical: 60, in: 0...100)
        XCTAssertEqual(inverted.warning, 60)
        XCTAssertEqual(inverted.critical, 95)
        XCTAssertLessThanOrEqual(inverted.warning, inverted.critical)

        let outOfRange = MetricThresholdRule(warning: -20, critical: 250, in: 0...100)
        XCTAssertEqual(outOfRange.warning, 0)
        XCTAssertEqual(outOfRange.critical, 100)

        var thresholds = MetricThresholds.defaults
        thresholds.setRule(MetricThresholdRule(warning: 180, critical: -10), for: .temperature)
        XCTAssertEqual(thresholds.temperature.warning, 0)
        XCTAssertEqual(thresholds.temperature.critical, 150)
    }

    func testHostMetricsAggregateWorstStateAndMissingTemperature() {
        let thresholds = MetricThresholds.defaults
        var metrics = HostMetrics()
        metrics.memoryTotalBytes = 100
        metrics.memoryUsedBytes = 82 // 82% -> warning
        metrics.diskPercent = 50 // 50% -> healthy
        // temperaturesCelsius left empty -> .unknown

        let warningEval = thresholds.evaluate(metrics, cpuPercent: 25)
        XCTAssertEqual(warningEval.overallState, .warning)
        XCTAssertEqual(warningEval.reading(for: .cpu)?.state, .healthy)
        XCTAssertEqual(warningEval.reading(for: .ram)?.state, .warning)
        XCTAssertEqual(warningEval.reading(for: .disk)?.state, .healthy)
        XCTAssertEqual(warningEval.reading(for: .temperature)?.state, .unknown)
        XCTAssertTrue(warningEval.summary.contains("RAM 82%"))

        metrics.temperaturesCelsius = ["cpu": 88, "nvme": 42] // peak 88°C -> critical
        let criticalEval = thresholds.evaluate(metrics, cpuPercent: 25)
        XCTAssertEqual(criticalEval.overallState, .critical)
        XCTAssertEqual(criticalEval.reading(for: .temperature)?.state, .critical)
        XCTAssertTrue(criticalEval.summary.contains("Temperature 88°C"))
    }

    func testHostMetricsHealthyWithMissingTemperatureRemainsHealthy() {
        let thresholds = MetricThresholds.defaults
        var metrics = HostMetrics()
        metrics.memoryTotalBytes = 100
        metrics.memoryUsedBytes = 40
        metrics.diskTotalBytes = 200
        metrics.diskUsedBytes = 80

        let evaluation = thresholds.evaluate(metrics, cpuPercent: 30)
        XCTAssertEqual(evaluation.overallState, .healthy)
        XCTAssertEqual(evaluation.reading(for: .temperature)?.state, .unknown)
        XCTAssertEqual(evaluation.summary, "All available metrics healthy")
    }

    func testHostSnapshotEvaluation() {
        let thresholds = MetricThresholds.defaults
        var metrics = HostMetrics()
        metrics.temperaturesCelsius = ["pkg": 72]

        let snapshot = HostSnapshot(
            id: "node-1",
            name: "Node 1",
            status: "up",
            sampledAt: Date(timeIntervalSince1970: 1_700_000_000),
            cpu: 91,
            memory: 50,
            disk: 40,
            bytesPerSecond: nil,
            history: [],
            metrics: metrics
        )

        let evaluation = thresholds.evaluate(snapshot)
        XCTAssertEqual(evaluation.overallState, .critical)
        XCTAssertEqual(evaluation.reading(for: .cpu)?.state, .critical)
        XCTAssertEqual(evaluation.reading(for: .temperature)?.state, .warning)
    }

    func testCodableRoundTripAndValidationOnDecode() throws {
        var original = MetricThresholds.defaults
        original[.cpu] = MetricThresholdRule(warning: 65, critical: 85)
        original[.temperature] = MetricThresholdRule(warning: 60, critical: 80)

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MetricThresholds.self, from: data)
        XCTAssertEqual(decoded, original)

        let invalidJSON = Data(#"{"cpu":{"warning":95,"critical":50},"ram":{"warning":-10,"critical":200}}"#.utf8)
        let sanitized = try JSONDecoder().decode(MetricThresholds.self, from: invalidJSON)
        XCTAssertEqual(sanitized.cpu, MetricThresholdRule(warning: 50, critical: 95))
        XCTAssertEqual(sanitized.ram, MetricThresholdRule(warning: 0, critical: 100))
        XCTAssertEqual(sanitized.disk, MetricKind.disk.defaultRule)
        XCTAssertEqual(sanitized.temperature, MetricKind.temperature.defaultRule)
    }

    func testNegativePercentagesReturnUnknownWhileNegativeTemperatureIsHealthy() {
        let thresholds = MetricThresholds.defaults

        XCTAssertEqual(thresholds.evaluate(-5, for: .cpu), .unknown)
        XCTAssertEqual(thresholds.evaluate(-1, for: .ram), .unknown)
        XCTAssertEqual(thresholds.evaluate(-0.1, for: .disk), .unknown)
        XCTAssertEqual(thresholds.evaluate(-10, for: .temperature), .healthy)

        let eval = thresholds.evaluate(cpuPercent: -5, temperatureCelsius: -10)
        XCTAssertEqual(eval.reading(for: .cpu)?.state, .unknown)
        XCTAssertEqual(eval.reading(for: .temperature)?.state, .healthy)
        XCTAssertEqual(eval.overallState, .healthy)
    }

    func testSummaryOrdersCriticalAlertsBeforeWarnings() {
        let thresholds = MetricThresholds.defaults
        let eval = thresholds.evaluate(cpuPercent: 78, ramPercent: 96, diskPercent: 50, temperatureCelsius: 72)

        XCTAssertEqual(eval.overallState, .critical)
        XCTAssertTrue(eval.summary.hasPrefix("RAM 96%"))
        XCTAssertTrue(eval.summary.contains("CPU 78%"))
        XCTAssertTrue(eval.summary.contains("Temperature 72°C"))
    }

    func testHostMetricsCPUFallbacksAndMutatedRuleSafety() {
        let thresholds = MetricThresholds.defaults

        var breakdownMetrics = HostMetrics()
        breakdownMetrics.cpuBreakdown = CPUBreakdown(
            userPercent: 60,
            systemPercent: 20,
            ioWaitPercent: 0,
            stealPercent: 0,
            idlePercent: 20
        )
        XCTAssertEqual(thresholds.evaluate(breakdownMetrics).reading(for: .cpu)?.state, .warning)

        var coreMetrics = HostMetrics()
        coreMetrics.cpuCoreUsagePercent = [90, 94, nil]
        XCTAssertEqual(thresholds.evaluate(coreMetrics).reading(for: .cpu)?.state, .critical)

        var maxMetrics = HostMetrics()
        maxMetrics.maxCPUPercent = 50
        XCTAssertEqual(thresholds.evaluate(maxMetrics).reading(for: .cpu)?.state, .healthy)

        XCTAssertEqual(thresholds.evaluate(nil as HostMetrics?, cpuPercent: 80).overallState, .warning)

        var mutated = MetricThresholdRule(warning: 70, critical: 90)
        mutated.warning = Double.nan
        XCTAssertEqual(mutated.evaluate(50), .unknown)

        var swapped = MetricThresholdRule(warning: 70, critical: 90)
        swapped.warning = 95
        swapped.critical = 60
        XCTAssertEqual(swapped.evaluate(65), .warning)
        XCTAssertEqual(swapped.evaluate(95), .critical)
    }
}
