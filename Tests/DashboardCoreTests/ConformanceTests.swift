import XCTest
@testable import DashboardCore

/// Provider-independent behavior that each concrete integration should preserve.
final class ConformanceTests: XCTestCase {
    func testExplicitDownAndStaleRemainDifferentStates() async throws {
        let now = Date(timeIntervalSince1970: 1_792_065_600)
        let down = try await FixtureProvider(scenario: .down, now: now).fetch()
        let stale = try await FixtureProvider(scenario: .stale, now: now).fetch()
        XCTAssertTrue(down.contains { $0.status == "down" })
        XCTAssertFalse(down.contains { $0.isStale(at: now) })
        XCTAssertTrue(stale.allSatisfy { $0.status == "up" && $0.isStale(at: now) })
    }

    func testFixtureIsRepeatableForAnExplicitClock() async throws {
        let now = Date(timeIntervalSince1970: 1_792_065_600)
        let first = try await FixtureProvider(now: now).fetch()
        let second = try await FixtureProvider(now: now).fetch()
        XCTAssertEqual(first.map(\.id), second.map(\.id))
        XCTAssertEqual(first.map(\.sampledAt), second.map(\.sampledAt))
        XCTAssertEqual(first.map(\.cpu), second.map(\.cpu))
        XCTAssertEqual(first.map(\.memory), second.map(\.memory))
        XCTAssertEqual(first.map(\.disk), second.map(\.disk))
        XCTAssertEqual(first.map(\.bytesPerSecond), second.map(\.bytesPerSecond))
        XCTAssertEqual(first.flatMap(\.history).map(\.date), second.flatMap(\.history).map(\.date))
        XCTAssertEqual(first.flatMap(\.history).map(\.cpu), second.flatMap(\.history).map(\.cpu))
        XCTAssertEqual(first.flatMap(\.history).map(\.memory), second.flatMap(\.history).map(\.memory))
    }

    @MainActor func testEmptyResultCompletesAsSuccess() async {
        let store = DashboardStore(provider: FixtureProvider(scenario: .empty))
        await store.refresh()
        XCTAssertTrue(store.hosts.isEmpty)
        XCTAssertNotNil(store.lastSuccess)
        XCTAssertNil(store.error)
        XCTAssertFalse(store.loading)
    }

    @MainActor func testConcurrentRefreshDoesNotDuplicateProviderRequest() async {
        let provider = GatedProvider()
        let store = DashboardStore(provider: provider)
        let first = Task { await store.refresh() }
        await provider.waitUntilEntered()
        XCTAssertTrue(store.loading)
        await store.refresh()
        let count = await provider.count
        XCTAssertEqual(count, 1)
        await provider.finish(failing: false)
        await first.value
        XCTAssertFalse(store.hosts.isEmpty)
        XCTAssertFalse(store.loading)
    }

    @MainActor func testRefreshKeepsLastGoodCardsDuringFailureAndRecovery() async {
        let provider = GatedProvider()
        let store = DashboardStore(provider: provider)
        let initial = Task { await store.refresh() }
        await provider.waitUntilEntered()
        await provider.finish(failing: false)
        await initial.value
        let ids = store.hosts.map(\.id)
        XCTAssertFalse(ids.isEmpty)

        for failing in [true, false] {
            let refresh = Task { await store.refresh() }
            await provider.waitUntilEntered()
            XCTAssertTrue(store.loading)
            XCTAssertEqual(store.hosts.map(\.id), ids)
            await provider.finish(failing: failing)
            await refresh.value
            XCTAssertFalse(store.loading)
            XCTAssertEqual(store.error != nil, failing)
            XCTAssertEqual(store.hosts.map(\.id), ids)
        }
    }

    @MainActor func testCancelledRefreshCannotPublishSuccessOrFailure() async {
        // Some transports still finish after cancellation. Neither outcome may
        // publish a snapshot, error, or successful-refresh timestamp.
        for failing in [false, true] {
            let provider = GatedProvider()
            let store = DashboardStore(provider: provider)
            let pending = Task { await store.refresh() }
            await provider.waitUntilEntered()
            pending.cancel()
            await provider.finish(failing: failing)
            await pending.value
            XCTAssertTrue(store.hosts.isEmpty)
            XCTAssertNil(store.lastSuccess)
            XCTAssertNil(store.error)
            XCTAssertFalse(store.loading)
        }
    }
}

private actor GatedProvider: DashboardProvider {
    private(set) var count = 0
    private var gate: CheckedContinuation<Bool, Never>?
    private var entered: CheckedContinuation<Void, Never>?

    func fetch() async throws -> [HostSnapshot] {
        count += 1
        let failing = await withCheckedContinuation { continuation in
            gate = continuation
            entered?.resume()
            entered = nil
        }
        if failing { throw DashboardError.unavailable }
        return try await FixtureProvider().fetch()
    }

    func waitUntilEntered() async {
        if gate != nil { return }
        await withCheckedContinuation { entered = $0 }
    }

    func finish(failing: Bool) {
        gate?.resume(returning: failing)
        gate = nil
    }
}
