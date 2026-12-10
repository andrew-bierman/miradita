import Foundation
import XCTest
@testable import DashboardCore

/// Delivers HTTP headers and a partial body, then waits for cancellation.
private final class ChunkedResponseProtocol: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var firstChunk: XCTestExpectation?
    static func set(body: Data, firstChunk: XCTestExpectation? = nil) {
        lock.lock(); defer { lock.unlock() }
        self.body = body; self.firstChunk = firstChunk
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); let body = Self.body, firstChunk = Self.firstChunk; Self.lock.unlock()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        if let firstChunk { firstChunk.fulfill() }
        else { client?.urlProtocolDidFinishLoading(self) }
    }
    override func stopLoading() {}
}

final class StreamCancellationTests: XCTestCase, @unchecked Sendable {
    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ChunkedResponseProtocol.self]
        return URLSession(configuration: config)
    }
    @MainActor func testCancelAfterConfigurationBodyBeginsPreservesSavedBoardAndCanRetry() async throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults)
        XCTAssertTrue(store.apply(try DashboardConfiguration.showcase.encoded()))
        let firstChunk = expectation(description: "configuration body chunk delivered")
        ChunkedResponseProtocol.set(body: Data(#"{"version":1,"title":"Unfinished""#.utf8), firstChunk: firstChunk)
        let loading = Task { await store.load(from: "https://fixture.invalid/board", session: session()) }
        await fulfillment(of: [firstChunk], timeout: 2)
        XCTAssertTrue(store.loading)
        loading.cancel()
        _ = await loading.value
        XCTAssertFalse(store.loading)
        XCTAssertNil(store.error)
        XCTAssertEqual(store.configuration, .showcase)
        XCTAssertEqual(ConfigurationStore(defaults: defaults).configuration, .showcase)
        ChunkedResponseProtocol.set(body: try DashboardConfiguration.standard.encoded())
        let candidate = await store.load(from: "https://fixture.invalid/board", session: session())
        XCTAssertEqual(store.configuration, .showcase)
        XCTAssertTrue(store.apply(try XCTUnwrap(candidate).encoded()))
        XCTAssertEqual(store.configuration, .standard)
        XCTAssertNil(store.error)
    }
    @MainActor func testCancelAfterSummaryBodyBeginsKeepsLastGoodThenRecovers() async throws {
        let transport = session()
        defer { transport.invalidateAndCancel() }
        let client = OperationalClient(session: transport)
        let store = OperationalStore(provider: client)
        ChunkedResponseProtocol.set(body: Data(#"{"state":"Fresh","age":"0s","gateway":"Running","active_agents":3,"heartbeat":"Fresh"}"#.utf8))
        await store.refresh(sources: [.sampleList])
        let previous = try XCTUnwrap(store.snapshots[OperationalSource.sampleList.id])
        let firstChunk = expectation(description: "summary body chunk delivered")
        ChunkedResponseProtocol.set(body: Data(#"{"state":"Fresh","active_agents":"#.utf8), firstChunk: firstChunk)
        let refreshing = Task { await store.refresh(sources: [.sampleList]) }
        await fulfillment(of: [firstChunk], timeout: 2)
        refreshing.cancel()
        await refreshing.value
        let retained = try XCTUnwrap(store.snapshots[OperationalSource.sampleList.id])
        XCTAssertFalse(store.loading)
        XCTAssertNil(retained.issue)
        XCTAssertEqual(retained.sampledAt, previous.sampledAt)
        guard case .list(let retainedItems) = retained.value else { return XCTFail("Expected retained list") }
        XCTAssertEqual(retainedItems.first { $0.id == "active_agents" }?.state, "3")
        ChunkedResponseProtocol.set(body: Data(#"{"state":"Fresh","age":"0s","gateway":"Stopped","active_agents":0,"heartbeat":"Fresh"}"#.utf8))
        await store.refresh(sources: [.sampleList])
        let recovered = try XCTUnwrap(store.snapshots[OperationalSource.sampleList.id])
        XCTAssertNil(recovered.issue)
        guard case .list(let recoveredItems) = recovered.value else { return XCTFail("Expected recovered list") }
        XCTAssertEqual(recoveredItems.first { $0.id == "active_agents" }?.state, "0")
    }
}
