import Foundation
import XCTest
@testable import DashboardCore

private final class ContractStubProtocol: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) private static var status = 200
    nonisolated(unsafe) private static var body = Data()
    nonisolated(unsafe) private static var error: URLError?
    nonisolated(unsafe) private static var requests: [URLRequest] = []
    static func set(status: Int = 200, body: Data = Data()) {
        lock.withLock {
            Self.status = status
            Self.body = body
            Self.error = nil
            Self.requests = []
        }
    }
    static func fail(_ error: URLError) {
        lock.withLock {
            Self.error = error
            Self.body = Data()
            Self.requests = []
        }
    }
    static func requestCount() -> Int { lock.withLock { Self.requests.count } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let result = Self.lock.withLock { () -> (Int, Data, URLError?) in
            Self.requests.append(request)
            return (Self.status, Self.body, Self.error)
        }
        if let error = result.2 {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: result.0, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: result.1)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class ActivityQueueContractTests: XCTestCase, @unchecked Sendable {
    private func makeClient() -> (OperationalClient, URLSession) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ContractStubProtocol.self]
        let session = URLSession(configuration: config)
        return (OperationalClient(session: session), session)
    }

    func testActivityAuthAndUnavailableNeverCollapseToZeroCounts() async throws {
        let (client, session) = makeClient()
        defer { session.invalidateAndCancel() }
        let now = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        for provider in [ActivityProvider.codex, .claudeCode] {
            let source = OperationalSource(
                id: "activity-\(provider.rawValue)", title: "Activity", presentation: .list,
                endpoint: URL(string: "https://example.invalid/\(provider.rawValue)")!,
                fields: [], activity: .init(host: "rig", provider: provider))
            for (status, expectedIssue) in [(401, WidgetIssue.authentication), (503, WidgetIssue.unavailable)] {
                ContractStubProtocol.set(status: status)
                let snapshot = try await client.fetch(source: source, now: now)
                XCTAssertEqual(snapshot.issue, expectedIssue)
                XCTAssertTrue(snapshot.sourceIsStale)
                guard case .list(let items) = snapshot.value else { return XCTFail("Expected list") }
                XCTAssertEqual(items.last?.state, "Running: Unknown · Idle: Unknown")
            }
        }
    }

    func testPartialCoverageAndGenerationRestartKeepCountsUnknownUntilReconfirmed() throws {
        let t0 = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        let t1 = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:10Z"))
        let t2 = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:20Z"))
        var feed = AgentActivityFeed(host: "rig", provider: .codex)
        let initial = Data(#"{"version":1,"host":"rig","provider":"codex","coverage":"connected-observed-sessions","collectorGeneration":"gen-1","collectorCheckedAt":"2026-01-01T00:00:00Z","sessions":[{"id":"s1","state":"running","observedAt":"2026-01-01T00:00:00Z","evidence":"runtime-status","sequence":1}]}"#.utf8)
        XCTAssertTrue(try feed.ingest(initial, now: t0))
        XCTAssertNil(feed.runningCount(at: t0), "Partial coverage cannot report complete running count")

        let restarted = Data(#"{"version":1,"host":"rig","provider":"codex","coverage":"complete","collectorGeneration":"gen-2","collectorCheckedAt":"2026-01-01T00:00:10Z","sessions":[{"id":"s1","state":"running","observedAt":"2026-01-01T00:00:05Z","evidence":"runtime-status","sequence":1}]}"#.utf8)
        XCTAssertTrue(try feed.ingest(restarted, now: t1))
        XCTAssertNil(feed.runningCount(at: t1), "Restarted generation requires reconfirmation")
        let source = OperationalSource(id: "act", title: "Activity", presentation: .list,
            endpoint: URL(string: "https://example.invalid/act")!, fields: [], activity: .init(host: "rig", provider: .codex))
        let snap1 = AgentActivitySnapshots.project(feed, source: source, now: t1)
        if case .list(let items) = snap1.value {
            XCTAssertEqual(items.last?.state, "Running: Unknown · Idle: Unknown")
        } else { XCTFail("Expected list") }

        let reconfirmed = Data(#"{"version":1,"host":"rig","provider":"codex","coverage":"complete","collectorGeneration":"gen-2","collectorCheckedAt":"2026-01-01T00:00:20Z","sessions":[{"id":"s1","state":"running","observedAt":"2026-01-01T00:00:20Z","evidence":"runtime-status","sequence":2}]}"#.utf8)
        XCTAssertTrue(try feed.ingest(reconfirmed, now: t2))
        XCTAssertEqual(feed.runningCount(at: t2), 1)
        XCTAssertEqual(feed.idleCount(at: t2), 0)
    }

    func testQueueFreshStaleAuthAndUnavailableDistinguishZeroFromMissing() throws {
        let now = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        let source = OperationalSource(
            id: "queue", title: "Queue", presentation: .statistics,
            endpoint: URL(string: "https://example.invalid/queue")!,
            fields: [.init(key: "pending", label: "Pending", kind: .count)],
            freshness: .init())

        let freshZero = OperationalSnapshots.decode(Data(#"{"state":"Fresh","age":"0s","pending":0}"#.utf8), source: source, now: now)
        XCTAssertNil(freshZero.issue)
        XCTAssertFalse(freshZero.sourceIsStale)
        if case .statistics(let stats) = freshZero.value { XCTAssertEqual(stats.first?.value, .number(0)) }
        else { XCTFail("Expected statistics") }

        let staleZero = OperationalSnapshots.decode(Data(#"{"state":"Stale","age":"5s","pending":0}"#.utf8), source: source, now: now)
        XCTAssertNil(staleZero.issue)
        XCTAssertTrue(staleZero.sourceIsStale)
        if case .statistics(let stats) = staleZero.value { XCTAssertEqual(stats.first?.value, .number(0)) }
        else { XCTFail("Expected statistics") }

        for (state, expectedIssue) in [("Credential required", WidgetIssue.authentication), ("Degraded", WidgetIssue.unavailable)] {
            let degraded = OperationalSnapshots.decode(Data(#"{"state":"\#(state)","age":"0s","pending":0}"#.utf8), source: source, now: now)
            XCTAssertEqual(degraded.issue, expectedIssue)
            XCTAssertNil(degraded.sampledAt)
            if case .statistics(let stats) = degraded.value { XCTAssertEqual(stats.first?.value, .missing) }
            else { XCTFail("Expected statistics") }
        }
    }

    private func activityPayload(provider: ActivityProvider, host: String = "rig",
                                 coverage: String = "complete", checkedAt: Date,
                                 sessions: [[String: Any]] = []) throws -> Data {
        let formatter = ISO8601DateFormatter()
        return try JSONSerialization.data(withJSONObject: [
            "version": 1,
            "host": host,
            "provider": provider.rawValue,
            "coverage": coverage,
            "collectorGeneration": "gen-1",
            "collectorCheckedAt": formatter.string(from: checkedAt),
            "sessions": sessions
        ])
    }

    private func queueSource(provenance: SourceProvenance = .live) -> OperationalSource {
        OperationalSource(
            id: "queue", title: "Queue", presentation: .statistics,
            endpoint: URL(string: "https://example.invalid/queue")!,
            fields: [
                .init(key: "pending", label: "Pending", kind: .count),
                .init(key: "claimed", label: "Claimed", kind: .count),
                .init(key: "blocked", label: "Blocked", kind: .count),
                .init(key: "completed", label: "Completed", kind: .count)
            ],
            freshness: .init(), provenance: provenance)
    }

    func testActivityAuthUnavailableMalformedAndTransportFailuresStayUnknown() async throws {
        let now = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        for provider in [ActivityProvider.codex, .claudeCode] {
            let (client, session) = makeClient()
            defer { session.invalidateAndCancel() }
            let source = OperationalSource(
                id: "activity-\(provider.rawValue)", title: "Activity", presentation: .list,
                endpoint: URL(string: "https://example.invalid/\(provider.rawValue)")!,
                fields: [], activity: .init(host: "rig", provider: provider))
            func assertFailure(_ snapshot: WidgetSnapshot, issue: WidgetIssue,
                               file: StaticString = #filePath, line: UInt = #line) {
                XCTAssertEqual(snapshot.issue, issue, file: file, line: line)
                XCTAssertNil(snapshot.sampledAt, file: file, line: line)
                XCTAssertTrue(snapshot.isStale(at: now), file: file, line: line)
                guard case .list(let items) = snapshot.value else {
                    return XCTFail("Expected list", file: file, line: line)
                }
                XCTAssertEqual(items.map(\.id), ["activity:counts"], file: file, line: line)
                XCTAssertEqual(items.last?.state, "Running: Unknown · Idle: Unknown", file: file, line: line)
            }

            for status in [401, 403] {
                ContractStubProtocol.set(status: status)
                let snapshot = try await client.fetch(source: source, now: now)
                assertFailure(snapshot, issue: .authentication)
            }
            ContractStubProtocol.set(status: 503)
            let unavailable = try await client.fetch(source: source, now: now)
            assertFailure(unavailable, issue: .unavailable)

            ContractStubProtocol.fail(URLError(.cannotConnectToHost))
            let transport = try await client.fetch(source: source, now: now)
            assertFailure(transport, issue: .unavailable)

            let malformedBodies = [
                Data("not json".utf8),
                Data("{}".utf8),
                Data(#"{"version":1,"host":"rig","provider":"codex","coverage":"complete","collectorGeneration":"gen-1","collectorCheckedAt":"2026-01-01T00:00:00Z","sessions":[],"sessions":[]}"#.utf8),
                Data(#"{"version":1,"host":"rig","provider":"codex","coverage":"complete","collectorGeneration":"gen-1","collectorCheckedAt":"2027-01-01T00:00:00Z","sessions":[]}"#.utf8),
                Data(#"{"version":1,"host":"rig","provider":"codex","coverage":"complete","collectorGeneration":"gen-1","collectorCheckedAt":"2026-01-01T00:00:00Z","sessions":[{"id":"s1","state":"ended","observedAt":"2026-01-01T00:00:00Z","evidence":"runtime-status","sequence":1}]}"#.utf8)
            ]
            for body in malformedBodies {
                ContractStubProtocol.set(body: body)
                let snapshot = try await client.fetch(source: source, now: now)
                assertFailure(snapshot, issue: .unavailable)
            }

            var protectedSource = source
            protectedSource.authorization = try SourceAuthorizationReference(
                origin: source.endpoint, method: .bearer)
            ContractStubProtocol.set(body: try activityPayload(provider: provider, checkedAt: now))
            let missingCredential = try await client.fetch(source: protectedSource, now: now)
            assertFailure(missingCredential, issue: .authentication)
            XCTAssertEqual(ContractStubProtocol.requestCount(), 0)

            ContractStubProtocol.set(body: try activityPayload(provider: provider, checkedAt: now))
            let healthyEmpty = try await client.fetch(source: source, now: now)
            XCTAssertNil(healthyEmpty.issue)
            XCTAssertFalse(healthyEmpty.sourceIsStale)
            XCTAssertFalse(healthyEmpty.isStale(at: now))
            XCTAssertEqual(healthyEmpty.sampledAt, now)
            guard case .list(let healthyItems) = healthyEmpty.value else {
                return XCTFail("Expected list")
            }
            XCTAssertEqual(healthyItems.last?.state, "Running: 0 · Idle: 0")
        }
    }

    func testActivitySummaryRejectsDuplicateKeysAndInvalidEvidence() throws {
        let now = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        let duplicate = Data(#"{"version":1,"host":"rig","provider":"codex","coverage":"complete","collectorGeneration":"gen-1","collectorCheckedAt":"2026-01-01T00:00:00Z","sessions":[],"sessions":[]}"#.utf8)
        XCTAssertThrowsError(try AgentActivitySummary.decode(duplicate, host: "rig", provider: .codex)) {
            XCTAssertEqual($0 as? ActivityError, .invalidSummary)
        }
        let duplicateSession = Data(#"{"version":1,"host":"rig","provider":"codex","coverage":"complete","collectorGeneration":"gen-1","collectorCheckedAt":"2026-01-01T00:00:00Z","sessions":[{"id":"s1","id":"s2","state":"running","observedAt":"2026-01-01T00:00:00Z","evidence":"runtime-status","sequence":1}]}"#.utf8)
        XCTAssertThrowsError(try AgentActivitySummary.decode(duplicateSession, host: "rig", provider: .codex)) {
            XCTAssertEqual($0 as? ActivityError, .invalidSummary)
        }
        let healthy = try activityPayload(provider: .codex, checkedAt: now)
        let summary = try AgentActivitySummary.decode(healthy, host: "rig", provider: .codex)
        XCTAssertEqual(summary.version, 1)
        XCTAssertEqual(summary.sessions, [])
        XCTAssertThrowsError(try AgentActivitySummary.decode(healthy, host: "other", provider: .codex)) {
            XCTAssertEqual($0 as? ActivityError, .wrongSource)
        }
    }

    func testQueueHealthyZeroAndMalformedDuplicateFields() throws {
        let now = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        let source = queueSource()
        let healthy = OperationalSnapshots.decode(
            Data(#"{"state":"Fresh","age":"0s","pending":0,"claimed":0,"blocked":0,"completed":0}"#.utf8),
            source: source, now: now)
        XCTAssertNil(healthy.issue)
        XCTAssertFalse(healthy.sourceIsStale)
        XCTAssertFalse(healthy.isStale(at: now))
        XCTAssertEqual(healthy.sampledAt, now)
        guard case .statistics(let healthyStats) = healthy.value else { return XCTFail("Expected statistics") }
        XCTAssertEqual(healthyStats.map(\.value), Array(repeating: .number(0), count: 4))

        let malformedBodies = [
            Data("not json".utf8),
            Data("[]".utf8),
            Data(repeating: 32, count: 262_145),
            Data(#"{"state":"Fresh","state":"Credential required","age":"0s","pending":0,"claimed":0,"blocked":0,"completed":0}"#.utf8)
        ]
        for body in malformedBodies {
            let snapshot = OperationalSnapshots.decode(body, source: source, now: now)
            XCTAssertEqual(snapshot.issue, .unavailable)
            XCTAssertNil(snapshot.sampledAt)
            XCTAssertTrue(snapshot.isStale(at: now))
            guard case .statistics(let stats) = snapshot.value else { return XCTFail("Expected statistics") }
            XCTAssertEqual(stats.map(\.value), Array(repeating: .missing, count: 4))
        }

        let duplicateField = OperationalSnapshots.decode(
            Data(#"{"state":"Fresh","age":"0s","pending":0,"pending":0,"claimed":0,"blocked":0,"completed":0}"#.utf8),
            source: source, now: now)
        XCTAssertNil(duplicateField.issue)
        guard case .statistics(let duplicateStats) = duplicateField.value else {
            return XCTFail("Expected statistics")
        }
        XCTAssertEqual(duplicateStats.first { $0.id == "pending" }?.value, .missing)
        XCTAssertEqual(duplicateStats.first { $0.id == "claimed" }?.value, .number(0))
        XCTAssertNotNil(duplicateField.fieldNotices["pending"])
    }

    @MainActor
    func testQueueMalformedAuthAndTransportFailuresStayDistinctFromZero() async throws {
        let now = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        let source = queueSource()
        let healthyBody = Data(#"{"state":"Fresh","age":"0s","pending":0,"claimed":0,"blocked":0,"completed":0}"#.utf8)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ContractStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let client = OperationalClient(session: session)

        ContractStubProtocol.set(body: healthyBody)
        let liveHealthy = try await client.fetch(source: source, now: now)
        XCTAssertNil(liveHealthy.issue)
        guard case .statistics(let zeroStats) = liveHealthy.value else {
            return XCTFail("Expected statistics")
        }
        XCTAssertEqual(zeroStats.map(\.value), Array(repeating: .number(0), count: 4))

        ContractStubProtocol.set(body: Data("not json".utf8))
        let malformed = try await client.fetch(source: source, now: now)
        XCTAssertEqual(malformed.issue, .unavailable)
        XCTAssertNil(malformed.sampledAt)
        XCTAssertTrue(malformed.isStale(at: now))
        guard case .statistics(let missingStats) = malformed.value else {
            return XCTFail("Expected statistics")
        }
        XCTAssertEqual(missingStats.map(\.value), Array(repeating: .missing, count: 4))

        for (status, expectedIssue) in [(401, WidgetIssue.authentication),
                                        (403, WidgetIssue.authentication),
                                        (503, WidgetIssue.unavailable)] {
            ContractStubProtocol.set(status: status, body: healthyBody)
            let store = OperationalStore(provider: OperationalClient(session: session))
            await store.refresh(sources: [source])
            let failed = try XCTUnwrap(store.snapshots[source.id])
            XCTAssertEqual(failed.issue, expectedIssue)
            XCTAssertNil(failed.sampledAt)
            XCTAssertTrue(failed.isStale(at: now))
            if case .statistics(let stats) = failed.value {
                XCTAssertFalse(stats.contains { $0.value == .number(0) })
            } else {
                XCTFail("Expected statistics")
            }
        }

        ContractStubProtocol.fail(URLError(.timedOut))
        let transportStore = OperationalStore(provider: OperationalClient(session: session))
        await transportStore.refresh(sources: [source])
        let transport = try XCTUnwrap(transportStore.snapshots[source.id])
        XCTAssertEqual(transport.issue, .unavailable)
        XCTAssertNil(transport.sampledAt)
        XCTAssertTrue(transport.isStale(at: now))
        if case .statistics(let stats) = transport.value {
            XCTAssertFalse(stats.contains { $0.value == .number(0) })
        } else {
            XCTFail("Expected statistics")
        }
    }

    func testFixtureProvenanceSurvivesActivityAndQueueFailures() async throws {
        let now = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        let queue = queueSource(provenance: .fixture)
        let queueFailure = OperationalSnapshots.decode(Data("not json".utf8), source: queue, now: now)
        XCTAssertEqual(queueFailure.config.provenance, .fixture)
        XCTAssertEqual(queueFailure.issue, .unavailable)
        XCTAssertNil(queueFailure.sampledAt)

        let (client, session) = makeClient()
        defer { session.invalidateAndCancel() }
        let activity = OperationalSource(
            id: "fixture-activity", title: "Activity", presentation: .list,
            endpoint: URL(string: "https://example.invalid/fixture-activity")!,
            fields: [], activity: .init(host: "rig", provider: .codex), provenance: .fixture)
        ContractStubProtocol.set(status: 401)
        let activityFailure = try await client.fetch(source: activity, now: now)
        XCTAssertEqual(activityFailure.config.provenance, .fixture)
        XCTAssertEqual(activityFailure.issue, .authentication)
        XCTAssertNil(activityFailure.sampledAt)

        ContractStubProtocol.set(body: try activityPayload(provider: .codex, checkedAt: now))
        let activityHealthy = try await client.fetch(source: activity, now: now)
        XCTAssertEqual(activityHealthy.config.provenance, .fixture)
        XCTAssertNil(activityHealthy.issue)
        XCTAssertEqual(activityHealthy.sampledAt, now)
    }
}
