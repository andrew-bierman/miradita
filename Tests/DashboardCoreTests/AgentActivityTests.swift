import Foundation
import XCTest
@testable import DashboardCore

final class AgentActivityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func payload(age: Double = 0, checked: Double = 0, sequence: Int = 1, generation: String = "g1", coverage: String = "complete", state: String = "running", evidence: String = "runtime-status", ids: [String] = ["session1"]) throws -> Data {
        let date = ISO8601DateFormatter()
        return try JSONSerialization.data(withJSONObject: ["version": 1, "host": "workstation", "provider": "codex", "coverage": coverage, "collectorGeneration": generation, "collectorCheckedAt": date.string(from: now.addingTimeInterval(checked)), "sessions": ids.map { ["id": $0, "state": state, "observedAt": date.string(from: now.addingTimeInterval(-age)), "evidence": evidence, "sequence": sequence] }])
    }
    private func decode(_ data: Data) throws -> AgentActivitySummary { try .decode(data, host: "workstation", provider: .codex) }
    func testStrictSanitizedSchemaAndSourceBinding() throws {
        let valid = try payload()
        XCTAssertEqual(try decode(valid).sessions.first?.state, .running)
        XCTAssertThrowsError(try AgentActivitySummary.decode(valid, host: "another", provider: .codex)) { XCTAssertEqual($0 as? ActivityError, .wrongSource) }
        XCTAssertThrowsError(try AgentActivitySummary.decode(valid, host: "workstation", provider: .claudeCode))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: valid) as? [String: Any])
        object["prompt"] = "must never be accepted"
        XCTAssertThrowsError(try decode(JSONSerialization.data(withJSONObject: object)))
        object.removeValue(forKey: "prompt"); object["version"] = 2
        XCTAssertThrowsError(try decode(JSONSerialization.data(withJSONObject: object)))
        XCTAssertThrowsError(try decode(Data(repeating: 32, count: AgentActivitySummary.maximumBytes + 1)))
        XCTAssertThrowsError(try decode(payload(ids: ["same", "same"])))
        XCTAssertThrowsError(try decode(payload(ids: ["private/path"])))
        XCTAssertThrowsError(try decode(payload(ids: (0...100).map { "s\($0)" })))
        XCTAssertThrowsError(try decode(payload(state: "running", evidence: "unverified")))
        XCTAssertThrowsError(try decode(payload(state: "running", evidence: "validated-idle")))
        XCTAssertThrowsError(try decode(payload(state: "idle", evidence: "session-end")))
        XCTAssertThrowsError(try decode(payload(state: "ended")))
        XCTAssertEqual(try decode(payload(state: "ended", evidence: "session-end")).sessions.first?.state, .ended)
    }
    func testPartlyInvalidSnapshotCannotAdvanceAnySessionOrHeartbeat() throws {
        var feed = AgentActivityFeed(host: "workstation", provider: .codex)
        try feed.ingest(payload(sequence: 1), now: now)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload(checked: 10, sequence: 100, state: "idle", ids: ["session1", "session2"])) as? [String: Any])
        var sessions = try XCTUnwrap(object["sessions"] as? [[String: Any]])
        sessions[1]["observedAt"] = "not-a-timestamp"
        object["sessions"] = sessions
        XCTAssertThrowsError(try feed.ingest(JSONSerialization.data(withJSONObject: object), now: now.addingTimeInterval(10)))
        XCTAssertEqual(feed.summary?.collectorCheckedAt, now)
        XCTAssertEqual(feed.sessions.count, 1)
        XCTAssertEqual(feed.sessions[0].sequence, 1)
        XCTAssertEqual(feed.sessions[0].state, .running)
        XCTAssertTrue(try feed.ingest(payload(checked: 2, sequence: 2, state: "idle"), now: now.addingTimeInterval(2)))
        XCTAssertEqual(feed.sessions[0].state, .idle)
    }
    func testFreshnessBoundariesAndUnknownCounts() throws {
        for (age, stale) in [(89.0, false), (90, true), (-60, false), (-61, true)] {
            var feed = AgentActivityFeed(host: "workstation", provider: .codex)
            if age < -60 {
                XCTAssertThrowsError(try feed.ingest(payload(age: age), now: now))
                continue
            }
            try feed.ingest(payload(age: age), now: now)
            XCTAssertEqual(feed.isStale(feed.sessions[0], at: now), stale)
            XCTAssertEqual(feed.runningCount(at: now), stale ? nil : 1)
        }
        var feed = AgentActivityFeed(host: "workstation", provider: .codex)
        XCTAssertNil(feed.runningCount(at: now))
        try feed.ingest(payload(state: "unknown", evidence: "unverified"), now: now)
        XCTAssertNil(feed.runningCount(at: now))
        try feed.ingest(payload(checked: 1, ids: []), now: now.addingTimeInterval(1))
        XCTAssertEqual(feed.runningCount(at: now), 0)
        try feed.ingest(payload(checked: 2, coverage: "connected-observed-sessions", ids: []), now: now.addingTimeInterval(2))
        XCTAssertNil(feed.runningCount(at: now))
    }
    func testHeartbeatsNeverRefreshActivityAndLossRetainsSample() throws {
        var feed = AgentActivityFeed(host: "workstation", provider: .codex)
        try feed.ingest(payload(), now: now)
        try feed.ingest(payload(checked: 100), now: now.addingTimeInterval(100))
        XCTAssertEqual(feed.sessions[0].observedAt, now)
        XCTAssertTrue(feed.isStale(feed.sessions[0], at: now.addingTimeInterval(100)))
        feed.markUnavailable()
        XCTAssertEqual(feed.sessions.count, 1)
        XCTAssertNil(feed.runningCount(at: now))
        try feed.ingest(payload(age: -101, checked: 101, sequence: 2, state: "waiting"), now: now.addingTimeInterval(101))
        XCTAssertFalse(feed.unavailable)
        XCTAssertEqual(feed.runningCount(at: now.addingTimeInterval(101)), 0)
    }
    func testOrderRestartAndPartialRetention() throws {
        var feed = AgentActivityFeed(host: "workstation", provider: .codex)
        try feed.ingest(payload(sequence: 5), now: now)
        XCTAssertFalse(try feed.ingest(payload(checked: -1), now: now.addingTimeInterval(-1)))
        XCTAssertFalse(try feed.ingest(payload(generation: "g2"), now: now))
        try feed.ingest(payload(checked: 1, sequence: 4, state: "idle"), now: now.addingTimeInterval(1))
        XCTAssertEqual(feed.sessions[0].state, .running)
        try feed.ingest(payload(age: 1, checked: 2, sequence: 6, state: "idle"), now: now.addingTimeInterval(2))
        XCTAssertEqual(feed.sessions[0].state, .running)
        try feed.ingest(payload(checked: 3, coverage: "connected-observed-sessions", ids: []), now: now.addingTimeInterval(3))
        XCTAssertEqual(feed.sessions.count, 1)
        try feed.ingest(payload(checked: 4, generation: "g2"), now: now.addingTimeInterval(4))
        XCTAssertTrue(feed.isStale(feed.sessions[0], at: now))
        try feed.ingest(payload(checked: 5, sequence: 2, generation: "g2"), now: now.addingTimeInterval(5))
        XCTAssertFalse(feed.isStale(feed.sessions[0], at: now))
    }
    func testPartialRetentionRemainsBounded() throws {
        var feed = AgentActivityFeed(host: "workstation", provider: .codex)
        for i in 0..<110 { try feed.ingest(payload(checked: Double(i), coverage: "connected-observed-sessions", ids: ["s\(i)"]), now: now.addingTimeInterval(Double(i))) }
        XCTAssertEqual(feed.sessions.count, 100)
        try feed.ingest(payload(checked: 86_400, coverage: "connected-observed-sessions", ids: []), now: now.addingTimeInterval(86_400))
        XCTAssertTrue(feed.sessions.isEmpty)
        XCTAssertNil(feed.runningCount(at: now.addingTimeInterval(86_400)))
    }
    func testFutureTimestampsCannotPoisonOrdering() throws {
        var feed = AgentActivityFeed(host: "workstation", provider: .codex)
        XCTAssertThrowsError(try feed.ingest(payload(checked: 10_000, sequence: 100), now: now))
        XCTAssertNil(feed.summary)
        try feed.ingest(payload(), now: now)
        XCTAssertThrowsError(try feed.ingest(payload(age: -10_000, checked: 1, sequence: 100), now: now))
        XCTAssertEqual(feed.sessions[0].sequence, 1)
        try feed.ingest(payload(checked: 2, sequence: 2, state: "idle"), now: now)
        XCTAssertEqual(feed.sessions[0].state, .idle)
        XCTAssertThrowsError(try feed.ingest(payload(checked: 10_000, generation: "g2"), now: now))
        try feed.ingest(payload(checked: 3, generation: "g2"), now: now)
        try feed.ingest(payload(checked: 4, sequence: 2, generation: "g2"), now: now)
        XCTAssertEqual(feed.runningCount(at: now), 1)
    }

    func testEndedSessionOlderThanNinetySecondsDoesNotPoisonCompleteCounts() throws {
        var feed = AgentActivityFeed(host: "workstation", provider: .codex)
        let date = ISO8601DateFormatter()
        let endedData = try JSONSerialization.data(withJSONObject: [
            "version": 1,
            "host": "workstation",
            "provider": "codex",
            "coverage": "complete",
            "collectorGeneration": "g1",
            "collectorCheckedAt": date.string(from: now),
            "sessions": [[
                "id": "ended-1",
                "state": "ended",
                "observedAt": date.string(from: now.addingTimeInterval(-120)),
                "evidence": "session-end",
                "sequence": 1,
            ]],
        ])
        XCTAssertTrue(try feed.ingest(endedData, now: now))
        XCTAssertEqual(feed.runningCount(at: now), 0)
        XCTAssertEqual(feed.idleCount(at: now), 0)

        // An active session older than 90s still forces Unknown (nil) counts.
        try feed.ingest(payload(age: 120, checked: 10, sequence: 2, state: "running"), now: now.addingTimeInterval(10))
        XCTAssertNil(feed.runningCount(at: now.addingTimeInterval(10)))
    }

    func testEndedSessionOlderThanNinetySecondsDoesNotMarkSnapshotStale() throws {
        let source = OperationalSource(
            id: "codex-activity",
            title: "Codex Activity",
            presentation: .list,
            endpoint: URL(string: "https://example.invalid/activity")!,
            fields: [],
            activity: .init(host: "workstation", provider: .codex)
        )
        var feed = AgentActivityFeed(host: "workstation", provider: .codex)
        let date = ISO8601DateFormatter()
        let endedData = try JSONSerialization.data(withJSONObject: [
            "version": 1,
            "host": "workstation",
            "provider": "codex",
            "coverage": "complete",
            "collectorGeneration": "g1",
            "collectorCheckedAt": date.string(from: now),
            "sessions": [[
                "id": "ended-1",
                "state": "ended",
                "observedAt": date.string(from: now.addingTimeInterval(-120)),
                "evidence": "session-end",
                "sequence": 1,
            ]],
        ])
        XCTAssertTrue(try feed.ingest(endedData, now: now))

        let snapshot = AgentActivitySnapshots.project(feed, source: source, now: now)
        XCTAssertFalse(snapshot.sourceIsStale)
        XCTAssertEqual(snapshot.config.staleAfter, 90)
        guard case .list(let items) = snapshot.value else { return XCTFail("Expected list snapshot") }
        let endedRow = try XCTUnwrap(items.first { $0.id == "ended-1" })
        XCTAssertEqual(endedRow.state, "Last observed ended")
        XCTAssertFalse(endedRow.state.contains("Stale"))

        // An active session older than 90s still marks the snapshot and its row stale.
        try feed.ingest(payload(age: 120, checked: 10, sequence: 2, state: "running"), now: now.addingTimeInterval(10))
        let staleSnapshot = AgentActivitySnapshots.project(feed, source: source, now: now.addingTimeInterval(10))
        XCTAssertTrue(staleSnapshot.sourceIsStale)
        XCTAssertEqual(staleSnapshot.config.staleAfter, 0)
        guard case .list(let staleItems) = staleSnapshot.value else { return XCTFail("Expected list snapshot") }
        let activeRow = try XCTUnwrap(staleItems.first { $0.id == "session1" })
        XCTAssertEqual(activeRow.state, "Last observed running · Stale")
    }

    func testClaudeCodeProviderDecodeIngestAndProject() throws {
        let date = ISO8601DateFormatter()
        let data = try JSONSerialization.data(withJSONObject: [
            "version": 1,
            "host": "workstation",
            "provider": "claude-code",
            "coverage": "complete",
            "collectorGeneration": "g1",
            "collectorCheckedAt": date.string(from: now),
            "sessions": [[
                "id": "claude-1",
                "state": "running",
                "observedAt": date.string(from: now),
                "evidence": "runtime-status",
                "sequence": 1,
            ]],
        ])
        let summary = try AgentActivitySummary.decode(data, host: "workstation", provider: .claudeCode)
        XCTAssertEqual(summary.provider, .claudeCode)
        XCTAssertEqual(summary.sessions.first?.id, "claude-1")

        var feed = AgentActivityFeed(host: "workstation", provider: .claudeCode)
        XCTAssertTrue(try feed.ingest(data, now: now))
        XCTAssertEqual(feed.runningCount(at: now), 1)

        let source = OperationalSource(
            id: "claude-activity",
            title: "Claude Code Activity",
            presentation: .list,
            endpoint: URL(string: "https://example.invalid/claude")!,
            fields: [],
            activity: .init(host: "workstation", provider: .claudeCode)
        )
        let snapshot = AgentActivitySnapshots.project(feed, source: source, now: now)
        XCTAssertFalse(snapshot.sourceIsStale)
        XCTAssertTrue(snapshot.config.source.contains("claude-code"))
        guard case .list(let items) = snapshot.value else { return XCTFail("Expected list snapshot") }
        XCTAssertEqual(items.first(where: { $0.id == "claude-1" })?.state, "Last observed running")
        XCTAssertEqual(items.first(where: { $0.id == "activity:counts" })?.state, "Running: 1 · Idle: 0")
    }

}
