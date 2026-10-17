import XCTest
@testable import DashboardCore

private actor SummaryProvider: OperationalProviding {
    var failed = false
    var calls = 0
    var authentication = false
    func fail(_ value: Bool) { failed = value }
    func requireAuthentication() { authentication = true }
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        calls += 1
        if authentication { throw DashboardError.authentication }
        if failed { throw DashboardError.unavailable }
        return WidgetSnapshot(config: .init(id: source.rawValue, title: source.title, family: .list, source: "test"), value: .list([]), sampledAt: Date(timeIntervalSince1970: 100))
    }
}
private actor SuspendedSummaryProvider: OperationalProviding {
    var continuation: CheckedContinuation<WidgetSnapshot, Never>?
    var calls = 0
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        calls += 1
        return await withCheckedContinuation { continuation = $0 }
    }
    var started: Bool { continuation != nil }
    func finish() {
        continuation?.resume(returning: WidgetSnapshot(config: .init(id: "late", title: "Late", family: .list, source: "test"), value: .list([]), sampledAt: .now))
        continuation = nil
    }
}
private actor EmptyRefreshProvider: OperationalProviding {
    private var raw = #"{"pending":3}"#
    func setResponse(_ value: String) { raw = value }
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        OperationalSnapshots.decode(Data(raw.utf8), source: source, now: now)
    }
}
final class OperationalStoreTests: XCTestCase {
    @MainActor func testEmptyFlatResponseRetainsLastGoodValues() async {
        let provider = EmptyRefreshProvider()
        let store = OperationalStore(provider: provider)
        var source = OperationalSource.sampleStats
        source.freshness = nil
        source.fields = [.init(key: "pending", label: "Pending", kind: .count)]
        await store.refresh(sources: [source])
        for raw in ["{}", #"{"extension":{"nested":2}}"#] {
            await provider.setResponse(raw)
            await store.refresh(sources: [source])
            XCTAssertEqual(store.snapshots[source.id]?.issue, .unavailable)
            guard case .statistics(let values) = store.snapshots[source.id]?.value else { return XCTFail("Expected retained values") }
            XCTAssertEqual(values.first?.value, .number(3))
        }
    }
    @MainActor func testInitialFixtureFailureRetainsDeclaredProvenance() async {
        let provider = SummaryProvider()
        await provider.fail(true)
        let store = OperationalStore(provider: provider)
        var source = OperationalSource.sampleList
        source.provenance = .fixture
        await store.refresh(sources: [source])
        XCTAssertEqual(store.snapshots[source.id]?.config.provenance, .fixture)
        XCTAssertEqual(store.snapshots[source.id]?.issue, .unavailable)
    }
    @MainActor func testFailureRetainsSampleAndRecoveryClearsIssue() async {
        let provider = SummaryProvider()
        let store = OperationalStore(provider: provider)
        await store.refresh(sources: [.sampleList])
        XCTAssertEqual(store.snapshots[OperationalSource.sampleList.rawValue]?.sampledAt, Date(timeIntervalSince1970: 100))
        await provider.fail(true)
        await store.refresh(sources: [.sampleList])
        XCTAssertEqual(store.snapshots[OperationalSource.sampleList.rawValue]?.issue, .unavailable)
        XCTAssertEqual(store.snapshots[OperationalSource.sampleList.rawValue]?.failedResponse?.issue, .unavailable)
        XCTAssertEqual(store.snapshots[OperationalSource.sampleList.rawValue]?.sampledAt, Date(timeIntervalSince1970: 100))
        await provider.fail(false)
        await store.refresh(sources: [.sampleList])
        XCTAssertNil(store.snapshots[OperationalSource.sampleList.rawValue]?.issue)
        XCTAssertNil(store.snapshots[OperationalSource.sampleList.rawValue]?.failedResponse)
        XCTAssertFalse(store.loading)
    }
    @MainActor func testCanceledRefreshAllowsRecoveryAndOverlappingFetchIsSuppressed() async {
        let provider = SuspendedSummaryProvider()
        let store = OperationalStore(provider: provider)
        let first = Task { await store.refresh(sources: [.sampleList]) }
        while !(await provider.started) { await Task.yield() }
        await store.refresh(sources: [.sampleList])
        let firstCalls = await provider.calls
        XCTAssertEqual(firstCalls, 1)
        first.cancel()
        await provider.finish()
        await first.value
        XCTAssertTrue(store.snapshots.isEmpty)
        let recovery = Task { await store.refresh(sources: [.sampleList]) }
        while !(await provider.started) { await Task.yield() }
        await provider.finish()
        await recovery.value
        XCTAssertNotNil(store.snapshots[OperationalSource.sampleList.rawValue]?.sampledAt)
        XCTAssertNil(store.snapshots[OperationalSource.sampleList.rawValue]?.issue)
        XCTAssertFalse(store.loading)
        let recoveredCalls = await provider.calls
        XCTAssertEqual(recoveredCalls, 2)
    }
    @MainActor func testInitialAuthorizationFailureRemainsActionable() async {
        let provider = SummaryProvider()
        await provider.requireAuthentication()
        let store = OperationalStore(provider: provider)
        await store.refresh(sources: [.sampleStats, .sampleList])
        for source in [OperationalSource.sampleStats, .sampleList] {
            let snapshot = store.snapshots[source.rawValue]
            XCTAssertEqual(snapshot?.config.family, source.family)
            XCTAssertEqual(snapshot?.issue, .authentication)
            XCTAssertNil(snapshot?.sampledAt)
        }
    }
    @MainActor func testInitialFailureKeepsRenderableFamily() async {
        let provider = SummaryProvider()
        await provider.fail(true)
        let store = OperationalStore(provider: provider)
        await store.refresh(sources: [.sampleStats, .sampleList])
        XCTAssertEqual(store.snapshots[OperationalSource.sampleStats.rawValue]?.config.family, .statistics)
        XCTAssertEqual(store.snapshots[OperationalSource.sampleList.rawValue]?.config.family, .list)
        XCTAssertEqual(store.snapshots[OperationalSource.sampleStats.rawValue]?.issue, .unavailable)
        XCTAssertNil(store.snapshots[OperationalSource.sampleStats.rawValue]?.sampledAt)
    }
    @MainActor func testResetRejectsLateResponseFromOldDeployment() async {
        let provider = SuspendedSummaryProvider()
        let store = OperationalStore(provider: provider)
        let pending = Task { await store.refresh(sources: [.sampleList]) }
        while !(await provider.started) { await Task.yield() }
        store.reset()
        await provider.finish()
        await pending.value
        XCTAssertTrue(store.snapshots.isEmpty)
        XCTAssertFalse(store.loading)
    }
    @MainActor func testDuplicateBindingsOnlyFetchOnce() async {
        let provider = SummaryProvider()
        let store = OperationalStore(provider: provider)
        await store.refresh(sources: [.sampleList, .sampleList])
        let calls = await provider.calls
        XCTAssertEqual(calls, 1)
    }
}
