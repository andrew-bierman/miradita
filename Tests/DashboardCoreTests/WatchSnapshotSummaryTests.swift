import XCTest
import Foundation
@testable import DashboardCore

final class WatchSnapshotSummaryTests: XCTestCase {
    private let referenceNow = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeHost(
        id: String,
        name: String? = nil,
        status: String = "up",
        ageSeconds: TimeInterval = 20,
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

    func testEmptyFleetProducesUnknownToneAndPlaceholderGauge() {
        let summary = WatchSnapshotSummary.project(hosts: [], now: referenceNow)
        XCTAssertEqual(summary.totalHosts, 0)
        XCTAssertEqual(summary.overallTone, WatchHealthTone.unknown)
        XCTAssertEqual(summary.headline, "No hosts")
        XCTAssertEqual(summary.availabilityGauge.formattedValue, "--")
        XCTAssertTrue(summary.prioritizedHosts.isEmpty)
        XCTAssertEqual(summary.smartStackCards.count, 1)
    }

    func testPrioritizesDownAlertingStaleAndHighLoadHostsFirst() {
        let hosts = [
            makeHost(id: "calm", name: "calm", status: "up", cpu: 15, memory: 25, disk: 30),
            makeHost(id: "stale", name: "stale", status: "up", ageSeconds: 300, cpu: 20, memory: 30, disk: 40),
            makeHost(id: "alerting", name: "alerting", status: "up", cpu: 55, memory: 60, disk: 50),
            makeHost(id: "down", name: "down", status: "down", cpu: 95, memory: 90, disk: 80),
        ]
        let alerts = [
            HubAlert(id: "a1", hostID: "alerting", name: "CPU", value: 92, startedAt: referenceNow, isActive: true),
            HubAlert(id: "a2", hostID: "alerting", name: "Disk", value: 85, startedAt: referenceNow, isActive: true),
            HubAlert(id: "a3", hostID: "calm", name: "CPU", value: 80, startedAt: referenceNow, endedAt: referenceNow, isActive: false),
        ]

        let summary = WatchSnapshotSummary.project(hosts: hosts, alerts: alerts, now: referenceNow)
        XCTAssertEqual(summary.totalHosts, 4)
        XCTAssertEqual(summary.healthyHosts, 1)
        XCTAssertEqual(summary.attentionHosts, 3)
        XCTAssertEqual(summary.downHosts, 1)
        XCTAssertEqual(summary.staleHosts, 1)
        XCTAssertEqual(summary.activeAlertCount, 2)
        XCTAssertEqual(summary.overallTone, WatchHealthTone.critical)
        XCTAssertEqual(summary.headline, "1 down · 1/4 healthy")
        XCTAssertEqual(summary.availabilityGauge.formattedValue, "25%")

        // alerting has 2 active alerts (critical), down has 0 alerts (critical), stale is warning, calm is healthy.
        XCTAssertEqual(summary.prioritizedHosts.map(\.id), ["alerting", "down", "stale", "calm"])
        XCTAssertEqual(summary.hostSummary(for: "alerting")?.activeAlertCount, 2)
        XCTAssertEqual(summary.hostSummary(for: "calm")?.tone, WatchHealthTone.healthy)
    }

    func testSmartStackCardsRespectLimitAndRelevanceOrder() {
        let hosts = [
            makeHost(id: "h1", name: "One", cpu: 10, memory: 12),
            makeHost(id: "h2", name: "Two", cpu: 92, memory: 80),
            makeHost(id: "h3", name: "Three", cpu: 75, memory: 60),
            makeHost(id: "h4", name: "Four", cpu: 30, memory: 35),
        ]
        let summary = WatchSnapshotSummary.project(hosts: hosts, now: referenceNow, maxSmartStackCards: 3)
        XCTAssertEqual(summary.smartStackCards.count, 3)
        XCTAssertEqual(summary.smartStackCards.first?.id, "fleet-overview")
        XCTAssertEqual(summary.smartStackCards[1].hostID, "h2")
        XCTAssertGreaterThanOrEqual(summary.smartStackCards[0].relevanceScore, summary.smartStackCards[1].relevanceScore)
        XCTAssertGreaterThanOrEqual(summary.smartStackCards[1].relevanceScore, summary.smartStackCards[2].relevanceScore)
        XCTAssertTrue(WatchSnapshotSummary.project(hosts: hosts, now: referenceNow, maxSmartStackCards: 0).smartStackCards.isEmpty)
    }

    func testComplicationGaugeClampsAndHandlesNonFiniteMetrics() {
        let hot = WatchComplicationGauge.percentage(label: "CPU", percent: 135.6)
        XCTAssertEqual(hot.value, 100.0, accuracy: 1e-9)
        XCTAssertEqual(hot.formattedValue, "100%")
        XCTAssertEqual(hot.tone, WatchHealthTone.critical)

        let missing = WatchComplicationGauge.percentage(label: "CPU", percent: .nan)
        XCTAssertEqual(missing.value, 0.0, accuracy: 1e-9)
        XCTAssertEqual(missing.formattedValue, "--")
        XCTAssertEqual(missing.tone, WatchHealthTone.unknown)
    }
}
