import XCTest
@testable import DashboardCore

final class DashboardTests: XCTestCase {
    func testMissingMetricsAreNotZero() throws {
        let data = Data(#"{"id":"abc","name":"Mini","status":"down"}"#.utf8)
        let host = try JSONDecoder().decode(SystemRecord.self, from: data)
        XCTAssertNil(host.info?.cpu)
        XCTAssertEqual(host.status, "down")
    }
    func testPocketBaseDatesAndStaleness() {
        let date = PBDate.parse("2026-10-15 12:00:00.123Z")!
        XCTAssertNotNil(PBDate.parse("2026-10-15T12:00:00Z"))
        XCTAssertNil(PBDate.parse("bad"))
        let host = HostSnapshot(id: "a", name: "A", status: "up", sampledAt: date, cpu: 10, memory: 20, disk: 30, bytesPerSecond: nil, history: [])
        XCTAssertFalse(host.isStale(at: date.addingTimeInterval(179)))
        XCTAssertTrue(host.isStale(at: date.addingTimeInterval(181)))
    }
    func testFixtureMapping() async throws {
        let hosts = try await FixtureProvider().fetch()
        XCTAssertEqual(hosts.count, 2)
        XCTAssertEqual(hosts[0].cpu, 23)
        XCTAssertEqual(hosts[0].history.count, 30)
    }
    @MainActor func testFailureRetainsLastSuccessAndReconnects() async {
        let provider = SequenceProvider()
        let store = DashboardStore(provider: provider)
        await store.refresh()
        XCTAssertEqual(store.hosts.count, 2)
        await store.refresh()
        XCTAssertNotNil(store.error)
        XCTAssertEqual(store.hosts.count, 2)
        await store.refresh()
        XCTAssertNil(store.error)
        XCTAssertFalse(store.loading)
    }
    func testClientAcceptsExplicitHTTPAndHTTPSRootsWithoutEmbeddedIdentity() throws {
        XCTAssertNoThrow(try BeszelClient(baseURL: URL(string: "https://metrics.example.invalid")!))
        XCTAssertNoThrow(try BeszelClient(baseURL: URL(string: "http://example.com")!))
        XCTAssertThrowsError(try BeszelClient(baseURL: URL(string: "https://metrics.example.invalid@evil.com")!))
    }
}
actor SequenceProvider: DashboardProvider {
    var call = 0
    func fetch() async throws -> [HostSnapshot] {
        call += 1
        if call == 2 { throw DashboardError.unavailable }
        return try await FixtureProvider().fetch()
    }
}
