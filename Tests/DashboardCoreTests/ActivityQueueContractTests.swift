import Foundation
import XCTest
@testable import DashboardCore

private final class ContractStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (status, data) = handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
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
                ContractStubProtocol.handler = { _ in (status, Data()) }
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
}
