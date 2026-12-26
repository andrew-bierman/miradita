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
/// Holds chosen sources until released and records how many requests overlapped.
private actor GatedProvider: OperationalProviding {
    private var gated: Set<String>
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var active = 0
    private(set) var peak = 0
    init(gated: Set<String>) { self.gated = gated }
    func open() {
        gated = []
        waiting.forEach { $0.resume() }
        waiting = []
    }
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        active += 1; peak = max(peak, active)
        defer { active -= 1 }
        if gated.contains(source.id) { await withCheckedContinuation { waiting.append($0) } }
        else { try await Task.sleep(for: .milliseconds(5)) }
        return WidgetSnapshot(config: .init(id: source.rawValue, title: source.title, family: .list, source: "test"), value: .list([]), sampledAt: Date(timeIntervalSince1970: 100))
    }
}
final class OperationalStoreTests: XCTestCase {
    private func sources(_ count: Int) -> [OperationalSource] {
        (0..<count).map { OperationalSource(id: "source-\($0)", title: "Source \($0)", presentation: .list, endpoint: URL(string: "https://example.invalid/\($0)")!, fields: []) }
    }
    @MainActor func testOneSourceThatNeverAnswersDelaysNoOther() async {
        let provider = GatedProvider(gated: ["source-0"])
        let store = OperationalStore(provider: provider)
        let refresh = Task { await store.refresh(sources: sources(10)) }
        for _ in 0..<500 where store.snapshots.count < 9 { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.snapshots.count, 9)
        XCTAssertNil(store.snapshots["source-0"])
        XCTAssertTrue(store.loading)
        await provider.open()
        await refresh.value
        XCTAssertEqual(store.snapshots.count, 10)
        XCTAssertFalse(store.loading)
    }
    @MainActor func testAtMostSixSourcesLoadAtOnce() async {
        let all = sources(10)
        let provider = GatedProvider(gated: Set(all.map(\.id)))
        let store = OperationalStore(provider: provider)
        let refresh = Task { await store.refresh(sources: all) }
        for _ in 0..<200 { if await provider.peak == 6 { break }; try? await Task.sleep(for: .milliseconds(10)) }
        try? await Task.sleep(for: .milliseconds(50))
        let blockedPeak = await provider.peak
        XCTAssertEqual(blockedPeak, 6)
        await provider.open()
        await refresh.value
        let peak = await provider.peak
        XCTAssertEqual(peak, 6)
        XCTAssertEqual(store.snapshots.count, 10)
    }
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
    @MainActor func testCancelledEntryRefreshDoesNotFetch() async {
        let provider = SummaryProvider()
        let store = OperationalStore(provider: provider)
        let task = Task { await store.refresh(sources: [.sampleList]) }
        task.cancel()
        await task.value
        let calls = await provider.calls
        XCTAssertEqual(calls, 0)
        XCTAssertFalse(store.loading)
        XCTAssertTrue(store.snapshots.isEmpty)
    }
    @MainActor func testPollPausesOnAuthenticationUntilAuthorizationRevisionOrSourceConfigChanges() async {
        let provider = AuthPauseProvider()
        let store = OperationalStore(provider: provider)
        let source = OperationalSource.sampleList

        let initialPoll = Task { await store.poll(sources: [source]) }
        while await provider.calls < 1 || store.loading { await Task.yield() }
        initialPoll.cancel()
        await initialPoll.value
        XCTAssertEqual(store.snapshots[source.id]?.issue, .authentication)

        let pausedPoll = Task { await store.poll(sources: [source]) }
        for _ in 0..<5 { await Task.yield() }
        pausedPoll.cancel()
        await pausedPoll.value
        let callsWhilePaused = await provider.calls
        XCTAssertEqual(callsWhilePaused, 1)

        await provider.setAuthentication(false)
        await provider.bumpRevision()
        let revisionResumedPoll = Task { await store.poll(sources: [source]) }
        while await provider.calls < 2 || store.loading { await Task.yield() }
        revisionResumedPoll.cancel()
        await revisionResumedPoll.value
        XCTAssertNil(store.snapshots[source.id]?.issue)

        await provider.setAuthentication(true)
        let reFailedPoll = Task { await store.poll(sources: [source]) }
        while await provider.calls < 3 || store.loading { await Task.yield() }
        reFailedPoll.cancel()
        await reFailedPoll.value
        XCTAssertEqual(store.snapshots[source.id]?.issue, .authentication)

        let rePausedPoll = Task { await store.poll(sources: [source]) }
        for _ in 0..<5 { await Task.yield() }
        rePausedPoll.cancel()
        await rePausedPoll.value
        let callsWhileRePaused = await provider.calls
        XCTAssertEqual(callsWhileRePaused, 3)

        var reconfigured = source
        reconfigured.endpoint = URL(string: "https://reconfigured.example.invalid/status")!
        await provider.setAuthentication(false)
        let configResumedPoll = Task { await store.poll(sources: [reconfigured]) }
        while await provider.calls < 4 || store.loading { await Task.yield() }
        configResumedPoll.cancel()
        await configResumedPoll.value
        XCTAssertNil(store.snapshots[reconfigured.id]?.issue)
    }
    @MainActor func testManualRefreshRetriesAfterAuthenticationAndClearsPauseOnSuccess() async {
        let provider = AuthPauseProvider()
        let store = OperationalStore(provider: provider)
        let source = OperationalSource.sampleList

        let initialPoll = Task { await store.poll(sources: [source]) }
        while await provider.calls < 1 || store.loading { await Task.yield() }
        initialPoll.cancel()
        await initialPoll.value
        XCTAssertEqual(store.snapshots[source.id]?.issue, .authentication)

        let pausedPoll = Task { await store.poll(sources: [source]) }
        for _ in 0..<5 { await Task.yield() }
        pausedPoll.cancel()
        await pausedPoll.value
        let callsWhilePaused = await provider.calls
        XCTAssertEqual(callsWhilePaused, 1)

        await store.refresh(sources: [source])
        let callsAfterFailedManual = await provider.calls
        XCTAssertEqual(callsAfterFailedManual, 2)
        XCTAssertEqual(store.snapshots[source.id]?.issue, .authentication)

        await provider.setAuthentication(false)
        await store.refresh(sources: [source])
        let callsAfterRecoveredManual = await provider.calls
        XCTAssertEqual(callsAfterRecoveredManual, 3)
        XCTAssertNil(store.snapshots[source.id]?.issue)

        let resumedPoll = Task { await store.poll(sources: [source]) }
        while await provider.calls < 4 || store.loading { await Task.yield() }
        resumedPoll.cancel()
        await resumedPoll.value
        let callsAfterResumedPoll = await provider.calls
        XCTAssertEqual(callsAfterResumedPoll, 4)
    }
}

private actor AuthPauseProvider: OperationalProviding {
    private var revision: UInt64 = 1
    private var authentication = true
    private(set) var calls = 0
    var authorizationRevision: UInt64 { revision }
    func setAuthentication(_ value: Bool) { authentication = value }
    func bumpRevision() { revision &+= 1 }
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        calls += 1
        if authentication { throw DashboardError.authentication }
        return WidgetSnapshot(config: .init(id: source.rawValue, title: source.title, family: source.family, source: "test"),
                              value: .list([]), sampledAt: Date(timeIntervalSince1970: 100))
    }
}
