import Foundation
import XCTest
@testable import DashboardCore

final class MetricThresholdsAndSyncMergePerfTests: XCTestCase {
    func testMetricThresholdsEvaluationSummariesAndFastReadingLookup() {
        let thresholds = MetricThresholds.defaults

        let unknown = thresholds.evaluate()
        XCTAssertEqual(unknown.overallState, .unknown)
        XCTAssertEqual(unknown.summary, "All metrics unavailable")
        XCTAssertEqual(unknown.reading(for: .cpu)?.kind, .cpu)
        XCTAssertEqual(unknown.reading(for: .temperature)?.kind, .temperature)

        let healthy = thresholds.evaluate(cpuPercent: 20, ramPercent: 30, diskPercent: 40, temperatureCelsius: 45)
        XCTAssertEqual(healthy.overallState, .healthy)
        XCTAssertEqual(healthy.summary, "All available metrics healthy")
        XCTAssertEqual(healthy.reading(for: .ram)?.value, 30)

        let mixed = thresholds.evaluate(cpuPercent: 80, ramPercent: 96, diskPercent: 40, temperatureCelsius: 72)
        XCTAssertEqual(mixed.overallState, .critical)
        XCTAssertEqual(mixed.reading(for: .ram)?.state, .critical)
        XCTAssertEqual(mixed.reading(for: .cpu)?.state, .warning)
        XCTAssertEqual(mixed.reading(for: .temperature)?.state, .warning)
        XCTAssertTrue(mixed.summary.hasPrefix("RAM"))
        XCTAssertTrue(mixed.summary.contains("CPU"))
        XCTAssertTrue(mixed.summary.contains("Temperature"))
    }

    func testMetricThresholdsZeroAllocCoreAverageAndPeakTemperature() {
        let thresholds = MetricThresholds.defaults
        var metrics = HostMetrics()
        metrics.cpuCoreUsagePercent = [nil, -5, .nan, 60, 80, 100]
        metrics.temperaturesCelsius = ["bad": .infinity, "pkg": 76.5, "nvme": 42.0]

        let evaluation = thresholds.evaluate(metrics)
        XCTAssertEqual(evaluation.overallState, .warning)
        XCTAssertEqual(evaluation.reading(for: .cpu)?.value, 80)
        XCTAssertEqual(evaluation.reading(for: .temperature)?.value, 76.5)
    }

    func testDashboardSyncMergeAdoptingFastPathAndOrderDedup() throws {
        let sharedConfig = DashboardConfiguration(
            title: "Lab",
            columns: 3,
            cards: [.init(id: "c1", type: "hosts", binding: .init(source: "beszel"))]
        )
        let localConfig = DashboardConfiguration(
            title: "Lab",
            columns: 1,
            cards: [.init(id: "c1", type: "hosts", binding: .init(source: "beszel"))]
        )
        let remoteLayout = NamedDashboardLayout(id: "l1", name: "Lab", configuration: sharedConfig)
        let localLayout = NamedDashboardLayout(id: "l1", name: "Lab", configuration: localConfig)

        // Empty local fast path returns remote layouts unchanged
        let emptyAdopted = DashboardSyncMerge.adopting(layouts: [remoteLayout], over: [])
        XCTAssertEqual(emptyAdopted, [remoteLayout])

        // Non-empty local preserves local presentation columns
        let preserved = DashboardSyncMerge.adopting(layouts: [remoteLayout], over: [localLayout])
        XCTAssertEqual(preserved.first?.configuration.columns, 1)

        // First merge drops untouched default local layout cleanly
        let untouched = NamedDashboardLayout(id: "local-default", name: "Everyday", configuration: .standard)
        let merged = try DashboardSyncMerge(
            localLayouts: [untouched],
            localDeployment: .empty,
            remoteLayouts: [remoteLayout],
            remoteDeployment: .empty,
            base: .empty
        )
        XCTAssertEqual(merged.sharedLayouts.map(\.id), ["l1"])
        XCTAssertEqual(merged.localLayouts.map(\.id), ["l1"])
    }
}
