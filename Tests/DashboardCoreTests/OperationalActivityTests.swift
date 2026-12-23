import Foundation
import XCTest
@testable import DashboardCore

private final class OperationalActivityStub: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var error: URLError?
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var hold: (@Sendable () -> Void)?
    nonisolated(unsafe) static var pending: [OperationalActivityStub] = []
    static func set(_ status: Int = 200, body: Data = Data(), error: URLError? = nil) {
        lock.lock(); defer { lock.unlock() }; Self.status = status; Self.body = body; Self.error = error; lastRequest = nil; hold = nil; pending = []
    }
    static func holdResponses(_ started: @escaping @Sendable () -> Void) { lock.withLock { hold = started } }
    static func releaseResponses() {
        let values = lock.withLock { let values = pending; pending = []; hold = nil; return values }
        for value in values { value.respond() }
    }
    static func request() -> URLRequest? { lock.lock(); defer { lock.unlock() }; return lastRequest }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let held = Self.lock.withLock { Self.lastRequest = request; if Self.hold != nil { Self.pending.append(self) }; return Self.hold }
        if let held { held(); return }
        respond()
    }
    private func respond() {
        Self.lock.lock(); let status = Self.status; let body = Self.body; let error = Self.error; Self.lock.unlock()
        if let error { client?.urlProtocol(self, didFailWithError: error); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Length": String(body.count)])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
final class OperationalActivityTests: XCTestCase {
    func testWindowActivityClientsShareAuthorizationWithoutSupersedingRequests() async throws {
        let authorization = SourceAuthorizationService()
        let reference = try SourceAuthorizationReference(origin: source().endpoint, method: .bearer)
        try await authorization.save(SourceCredential(method: .bearer, secret: "synthetic"), for: reference, remember: false)
        func windowClient() -> OperationalClient {
            let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [OperationalActivityStub.self]
            return OperationalClient(session: URLSession(configuration: config), authorization: authorization)
        }
        let first = windowClient(), second = windowClient()
        var assigned = source(); assigned.authorization = reference
        let source = assigned, now = now
        OperationalActivityStub.set(body: try payload())
        let started = expectation(description: "Both independent window requests are in flight"); started.expectedFulfillmentCount = 2
        OperationalActivityStub.holdResponses { started.fulfill() }
        let a = Task { try await first.fetch(source: source, now: now) }, b = Task { try await second.fetch(source: source, now: now) }
        await fulfillment(of: [started], timeout: 3)
        OperationalActivityStub.releaseResponses()
        let firstSnapshot = try await a.value, secondSnapshot = try await b.value
        XCTAssertNil(firstSnapshot.issue); XCTAssertNil(secondSnapshot.issue)
        try await authorization.forget(reference)
        OperationalActivityStub.set(body: try payload())
        let afterA = try await first.fetch(source: source, now: now), afterB = try await second.fetch(source: source, now: now)
        XCTAssertEqual(afterA.issue, .authentication); XCTAssertEqual(afterB.issue, .authentication)
        XCTAssertNil(OperationalActivityStub.request(), "Neither window may send after the shared credential is forgotten")
    }
    func testCredentialRevisionClearsActivityReplayAndLastKnownState() async throws {
        let authorization = SourceAuthorizationService()
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [OperationalActivityStub.self]
        let client = OperationalClient(session: URLSession(configuration: config), authorization: authorization)
        OperationalActivityStub.set(body: try payload(sequence: 99))
        _ = try await client.fetch(source: source(), now: now)
        await authorization.invalidate()
        OperationalActivityStub.set(body: try payload(sequence: 1, state: "idle"))
        let next = try await client.fetch(source: source(), now: now)
        XCTAssertEqual(try items(next)[0].state, "Last observed idle", "A different credential scope cannot inherit the earlier watermark or activity")
    }
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func source(host: String = "station") -> OperationalSource {
        .init(id: "agents", title: "Agent activity", presentation: .list, endpoint: URL(string: "https://activity.example.invalid/summary")!, fields: [], activity: .init(host: host, provider: .codex))
    }
    func client() -> OperationalClient {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [OperationalActivityStub.self]
        return OperationalClient(session: URLSession(configuration: config))
    }
    func payload(host: String = "station", checked: Double = 0, age: Double = 0, sequence: Int = 1, generation: String = "g1", state: String = "running", empty: Bool = false) throws -> Data {
        let date = ISO8601DateFormatter()
        return try JSONSerialization.data(withJSONObject: ["version": 1, "host": host, "provider": "codex", "coverage": "connected-observed-sessions", "collectorGeneration": generation, "collectorCheckedAt": date.string(from: now.addingTimeInterval(checked)), "sessions": empty ? [] : [["id": "opaque-session", "state": state, "observedAt": date.string(from: now.addingTimeInterval(-age)), "evidence": "runtime-status", "sequence": sequence]]])
    }
    func items(_ snapshot: WidgetSnapshot) throws -> [StatusItem] {
        guard case .list(let values) = snapshot.value else { throw ActivityError.invalidSummary }; return values
    }
    func testThirtyThirdSourceEvictsOldCacheWithoutErasingOtherSourceOrdering() async throws {
        let client = client()
        func indexed(_ index: Int) -> OperationalSource {
            var result = source(); result.id = String(format: "source-%02d", index); return result
        }
        for index in 0..<33 {
            OperationalActivityStub.set(body: try payload(sequence: 99))
            _ = try await client.fetch(source: indexed(index), now: now)
        }
        // The oldest lexical key was evicted, while another cached source still rejects replay.
        OperationalActivityStub.set(body: try payload(checked: 1, sequence: 1, state: "idle"))
        let retained = try await client.fetch(source: indexed(32), now: now)
        XCTAssertEqual(try items(retained)[0].state, "Last observed running")
        let reloaded = try await client.fetch(source: indexed(0), now: now)
        XCTAssertEqual(try items(reloaded)[0].state, "Last observed idle")
        XCTAssertNil(reloaded.issue)
    }
    func testSwitchingToGenericSourceClearsPreviousActivityOrdering() async throws {
        let client = client()
        OperationalActivityStub.set(body: try payload(sequence: 99))
        _ = try await client.fetch(source: source(), now: now)
        var generic = source()
        generic.activity = nil
        generic.fields = [.init(key: "status", label: "Status")]
        OperationalActivityStub.set(body: Data(#"{"status":"Available"}"#.utf8))
        _ = try await client.fetch(source: generic, now: now)
        OperationalActivityStub.set(body: try payload(sequence: 1, state: "idle"))
        let restored = try await client.fetch(source: source(), now: now)
        XCTAssertNil(restored.issue)
        XCTAssertEqual(try items(restored)[0].state, "Last observed idle", "Returning to activity starts new ordering rather than retaining the old99 watermark")
        XCTAssertFalse(restored.sourceIsStale)
    }
    func testConfigurationBindingAndBackwardCompatibility() throws {
        let config = DeploymentConfiguration(sources: [source()])
        let decoded = try DeploymentConfiguration.decode(config.encoded())
        XCTAssertEqual(decoded.sources[0].activity?.provider, .codex)
        var invalid = source(); invalid.presentation = .statistics
        XCTAssertThrowsError(try invalid.validated())
        invalid = source(host: "private/path"); XCTAssertThrowsError(try invalid.validated())
        invalid = source(); invalid.fields = [.init(key: "prompt", label: "Prompt")]
        XCTAssertThrowsError(try invalid.validated())
        invalid = source(); invalid.freshness = .init(); XCTAssertThrowsError(try invalid.validated())
        let legacy = try DeploymentConfiguration.decode(DeploymentConfiguration.sample.encoded())
        XCTAssertNil(legacy.sources[0].activity)
    }
    func testPartialEmptyAndStaleEvidenceAreHonest() async throws {
        let client = client()
        OperationalActivityStub.set(body: try payload(empty: true))
        let empty = try await client.fetch(source: source(), now: now)
        XCTAssertEqual(try items(empty)[0].state, "Running: Unknown · Idle: Unknown")
        XCTAssertTrue(empty.config.source.contains("Partial coverage"))
        let request = try XCTUnwrap(OperationalActivityStub.request())
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        OperationalActivityStub.set(body: try payload(checked: 1, age: 91))
        let stale = try await client.fetch(source: source(), now: now)
        XCTAssertTrue(stale.isStale(at: now))
        XCTAssertEqual(try items(stale)[0].state, "Last observed running · Stale")
        XCTAssertTrue(try items(stale)[0].detail.contains("station · codex · Last observed"))
        XCTAssertEqual(stale.sampledAt, now.addingTimeInterval(1))
        XCTAssertTrue(stale.config.source.contains("Collector check"))
    }
    func testOrderingRestartAndConfigurationReplacement() async throws {
        let client = client()
        OperationalActivityStub.set(body: try payload(sequence: 5))
        let initial = try await client.fetch(source: source(), now: now)
        XCTAssertFalse(initial.isStale(at: now))
        XCTAssertTrue(initial.isStale(at: now.addingTimeInterval(90)))
        OperationalActivityStub.set(body: try payload(checked: 1, sequence: 4, state: "idle"))
        let old = try await client.fetch(source: source(), now: now)
        XCTAssertEqual(try items(old)[0].state, "Last observed running")
        OperationalActivityStub.set(body: try payload(checked: 2, generation: "g2"))
        let restarted = try await client.fetch(source: source(), now: now)
        XCTAssertTrue(restarted.isStale(at: now))
        OperationalActivityStub.set(body: try payload(host: "other", state: "idle"))
        let changed = try await client.fetch(source: source(host: "other"), now: now)
        XCTAssertFalse(changed.isStale(at: now))
        XCTAssertEqual(try items(changed)[0].state, "Last observed idle")
        XCTAssertTrue(try items(changed)[0].detail.contains("other · codex"))
    }
    func testCompleteCountsRequireCurrentKnownEvidence() async throws {
        let client = client()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload(state: "idle")) as? [String: Any])
        object["coverage"] = "complete"
        OperationalActivityStub.set(body: try JSONSerialization.data(withJSONObject: object))
        let current = try await client.fetch(source: source(), now: now)
        XCTAssertEqual(try items(current).last?.state, "Running: 0 · Idle: 1")
        let expired = try await client.fetch(source: source(), now: now.addingTimeInterval(90))
        XCTAssertEqual(try items(expired).last?.state, "Running: Unknown · Idle: Unknown")
        OperationalActivityStub.set(body: try payload(host: "wrong"))
        let wrongSource = try await client.fetch(source: source(), now: now)
        XCTAssertEqual(wrongSource.issue, .unavailable)
        XCTAssertEqual(try items(wrongSource).last?.state, "Running: Unknown · Idle: Unknown")
        OperationalActivityStub.set(error: URLError(.cancelled))
        do { _ = try await client.fetch(source: source(), now: now); XCTFail("Expected cancellation") }
        catch { XCTAssertTrue(error is CancellationError) }
    }
    func testFailureRetainsFeedButRequiresNewEvidence() async throws {
        let client = client()
        OperationalActivityStub.set(body: try payload())
        _ = try await client.fetch(source: source(), now: now)
        OperationalActivityStub.set(500)
        let failed = try await client.fetch(source: source(), now: now)
        XCTAssertTrue(failed.isStale(at: now))
        XCTAssertEqual(failed.issue, .unavailable)
        XCTAssertEqual(try items(failed).last?.state, "Running: Unknown · Idle: Unknown")
        OperationalActivityStub.set(body: try payload())
        let replay = try await client.fetch(source: source(), now: now)
        XCTAssertEqual(replay.issue, .unavailable)
        XCTAssertTrue(replay.isStale(at: now))
        OperationalActivityStub.set(body: try payload(checked: 1, sequence: 2))
        let recovered = try await client.fetch(source: source(), now: now)
        XCTAssertNil(recovered.issue)
    }
    @MainActor func testStoreImmediatelyShowsUnknownCountsOnFailures() async throws {
        // Store owns its wall clock; supply source evidence at that same current clock.
        let date = ISO8601DateFormatter().string(from: Date())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload()) as? [String: Any])
        object["coverage"] = "complete"; object["collectorCheckedAt"] = date
        var sessions = try XCTUnwrap(object["sessions"] as? [[String: Any]])
        sessions[0]["observedAt"] = date; object["sessions"] = sessions
        let good = try JSONSerialization.data(withJSONObject: object)
        for status in [500, 401, 200] {
            let store = OperationalStore(provider: client())
            OperationalActivityStub.set(body: good)
            await store.refresh(sources: [source()])
            XCTAssertEqual(try items(XCTUnwrap(store.snapshots["agents"])).last?.state, "Running: 1 · Idle: 0")
            OperationalActivityStub.set(status, body: Data("invalid summary".utf8))
            await store.refresh(sources: [source()])
            let failed = try XCTUnwrap(store.snapshots["agents"])
            XCTAssertEqual(failed.issue, status == 401 ? .authentication : .unavailable)
            XCTAssertTrue(failed.sourceIsStale)
            XCTAssertEqual(try items(failed).last?.state, "Running: Unknown · Idle: Unknown")
            XCTAssertEqual(try items(failed)[0].state, "Last observed running · Stale")
        }
    }
    func testFutureResponseThenCorrectedResponseRecovers() async throws {
        let client = client()
        OperationalActivityStub.set(body: try payload(checked: 10_000))
        let future = try await client.fetch(source: source(), now: now)
        XCTAssertEqual(future.issue, .unavailable)
        XCTAssertNil(future.sampledAt)
        OperationalActivityStub.set(body: try payload())
        let corrected = try await client.fetch(source: source(), now: now)
        XCTAssertNil(corrected.issue)
        XCTAssertEqual(try items(corrected)[0].state, "Last observed running")
        OperationalActivityStub.set(body: try payload(checked: 1, age: -10_000, sequence: 100))
        _ = try await client.fetch(source: source(), now: now)
        OperationalActivityStub.set(body: try payload(checked: 2, sequence: 2, state: "idle"))
        let recovered = try await client.fetch(source: source(), now: now)
        XCTAssertNil(recovered.issue)
        XCTAssertEqual(try items(recovered)[0].state, "Last observed idle")
    }

    func testInitialAuthAndMalformedActivityFailuresDoNotFabricateZero() async throws {
        for (status, body, expectedIssue) in [
            (401, Data("{\"error\":\"unauthorized\"}".utf8), WidgetIssue.authentication),
            (403, Data("{\"error\":\"forbidden\"}".utf8), WidgetIssue.authentication),
            (200, Data("{\"error\":\"Credential required\"}".utf8), WidgetIssue.unavailable),
        ] {
            let client = client()
            OperationalActivityStub.set(status, body: body)
            let snapshot = try await client.fetch(source: source(), now: now)
            XCTAssertEqual(snapshot.issue, expectedIssue)
            XCTAssertNil(snapshot.sampledAt)
            XCTAssertTrue(snapshot.sourceIsStale)
            XCTAssertEqual(try items(snapshot).map(\.state), ["Running: Unknown · Idle: Unknown"])
        }
    }

}
