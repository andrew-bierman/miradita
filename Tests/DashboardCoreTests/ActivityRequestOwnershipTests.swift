import Foundation
import XCTest
@testable import DashboardCore

private final class DeferredActivityProtocol: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var pending: DeferredActivityProtocol?
    nonisolated(unsafe) static var started: XCTestExpectation?
    static func arm(_ expectation: XCTestExpectation) { lock.lock(); defer { lock.unlock() }; started = expectation; pending = nil }
    static func completeOld(error: URLError? = nil) {
        lock.lock(); let request = pending; pending = nil; lock.unlock()
        if let error, let request { request.client?.urlProtocol(request, didFailWithError: error) }
        else { request?.respond(state: "running", sequence: 99) }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        if request.url?.path == "/old" {
            Self.lock.lock(); Self.pending = self; let started = Self.started; Self.started = nil; Self.lock.unlock()
            started?.fulfill()
        } else { respond(state: "idle", sequence: 1) }
    }
    private func respond(state: String, sequence: Int) {
        let data = Data("""
        {"version":1,"host":"fixture","provider":"codex","coverage":"complete","collectorGeneration":"generation","collectorCheckedAt":"2026-01-01T00:00:00Z","sessions":[{"id":"session","state":"\(state)","observedAt":"2026-01-01T00:00:00Z","evidence":"runtime-status","sequence":\(sequence)}]}
        """.utf8)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class ActivityRequestOwnershipTests: XCTestCase, @unchecked Sendable {
    func testLateOldEndpointCannotOverwriteReplacementSourceOrItsCounts() async throws {
        try await verifyReplacement(oldError: nil)
    }
    func testLateOldEndpointFailureCannotMarkReplacementSourceUnavailable() async throws {
        try await verifyReplacement(oldError: URLError(.networkConnectionLost))
    }
    private func verifyReplacement(oldError: URLError?) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DeferredActivityProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = OperationalClient(session: session)
        let now = try XCTUnwrap(PBDate.parse("2026-01-01T00:00:00Z"))
        let old = OperationalSource(id: "activity", title: "Activity", presentation: .list,
            endpoint: URL(string: "https://fixture.invalid/old")!, fields: [], activity: .init(host: "fixture", provider: .codex))
        var replacement = old; replacement.endpoint = URL(string: "https://fixture.invalid/new")!
        let started = expectation(description: "old endpoint started")
        DeferredActivityProtocol.arm(started)
        let first = Task { try await client.fetch(source: old, now: now) }
        await fulfillment(of: [started], timeout: 2)
        let newest = try await client.fetch(source: replacement, now: now)
        DeferredActivityProtocol.completeOld(error: oldError)
        do { _ = try await first.value; XCTFail("Superseded request must be discarded") }
        catch { XCTAssertTrue(error is CancellationError) }
        let after = try await client.fetch(source: replacement, now: now)
        for snapshot in [newest, after] {
            XCTAssertNil(snapshot.issue)
            guard case .list(let items) = snapshot.value else { return XCTFail("Expected activity list") }
            XCTAssertEqual(items.first?.state, "Last observed idle")
            XCTAssertEqual(items.last?.state, "Running: 0 · Idle: 1")
        }
    }
}
