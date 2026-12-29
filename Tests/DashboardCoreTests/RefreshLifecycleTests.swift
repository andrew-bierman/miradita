import Foundation
import XCTest
@testable import DashboardCore

private func listState(of snapshot: WidgetSnapshot) -> String? {
    guard case .list(let items) = snapshot.value else { return nil }
    return items.first?.state
}

/// Suspends the alert read so single-flight and cancellation can be observed without changing system settings.
private actor DeferredAlertProvider: DashboardProvider {
    private var fetchCount = 0
    private var completed = 0
    private var released = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    var calls: Int { fetchCount }
    var completedRefreshes: Int { completed }
    var waitingCount: Int { waiters.count }

    func fetch() async throws -> [HostSnapshot] {
        fetchCount += 1
        return try await FixtureProvider(now: Date(timeIntervalSince1970: 100)).fetch()
    }

    func alerts() async throws -> [HubAlert] {
        if !released {
            await withCheckedContinuation { continuation in
                if released { continuation.resume() } else { waiters.append(continuation) }
            }
        }
        return [HubAlert(id: "late-alert", hostID: "fixture-0", name: "CPU", value: 90, startedAt: nil, isActive: true)]
    }

    func releaseAlerts() {
        released = true
        let pending = waiters
        waiters.removeAll()
        for continuation in pending { continuation.resume() }
    }

    func noteRefreshFinished() { completed += 1 }
}

/// Simulates a foreground/background task boundary with a controlled gate and an offline interval.
private actor LifecycleHostProvider: DashboardProvider {
    private var version = 0
    private var failing = false
    private var gateArmed = false
    private var gateReleased = false
    private var gateWaiters: [CheckedContinuation<Void, Never>] = []
    private(set) var calls = 0

    var waitingAtGate: Bool { gateArmed && !gateWaiters.isEmpty }

    func armGate() {
        gateArmed = true
        gateReleased = false
    }

    func setFailing(_ value: Bool) { failing = value }

    func releaseGate() {
        gateArmed = false
        gateReleased = true
        let waiters = gateWaiters
        gateWaiters.removeAll()
        for continuation in waiters { continuation.resume() }
    }

    func fetch() async throws -> [HostSnapshot] {
        calls += 1
        if gateArmed {
            await withCheckedContinuation { continuation in
                if gateReleased { continuation.resume() } else { gateWaiters.append(continuation) }
            }
            gateArmed = false
            gateReleased = false
        }
        if failing { throw URLError(.notConnectedToInternet) }
        version += 1
        return [HostSnapshot(
            id: "h1", name: "Rig", status: "up",
            sampledAt: Date(timeIntervalSince1970: TimeInterval(1000 + version)),
            cpu: Double(version), memory: 40, disk: 30, bytesPerSecond: 1024, history: []
        )]
    }

    func alerts() async throws -> [HubAlert] { [] }
}

/// A gated operational source with monotonically increasing successful versions.
private actor LifecycleSummaryProvider: OperationalProviding {
    private var version = 0
    private var gateArmed = false
    private var gateReleased = false
    private var gateWaiters: [CheckedContinuation<Void, Never>] = []
    private(set) var calls = 0

    var waitingAtGate: Bool { gateArmed && !gateWaiters.isEmpty }

    func armGate() {
        gateArmed = true
        gateReleased = false
    }

    func releaseGate() {
        gateArmed = false
        gateReleased = true
        let waiters = gateWaiters
        gateWaiters.removeAll()
        for continuation in waiters { continuation.resume() }
    }

    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        calls += 1
        if gateArmed {
            await withCheckedContinuation { continuation in
                if gateReleased { continuation.resume() } else { gateWaiters.append(continuation) }
            }
            gateArmed = false
            gateReleased = false
        }
        version += 1
        return WidgetSnapshot(
            config: .init(id: source.rawValue, title: source.title, family: .list, source: "lifecycle fixture"),
            value: .list([.init(id: "version", title: "Version", detail: "", state: "\(version)")]),
            sampledAt: now
        )
    }
}

/// Fails with a transport error until reconnected, then supplies a new ordered observation.
private actor SeriesOutageProvider: OperationalProviding {
    private let base = Date()
    private var failing = false
    private var successful = 0
    private(set) var calls = 0

    func setFailing(_ value: Bool) { failing = value }

    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        calls += 1
        if failing { throw URLError(.notConnectedToInternet) }
        successful += 1
        let sampledAt = base.addingTimeInterval(TimeInterval(successful * 10) - 20)
        return WidgetSnapshot(
            config: .init(id: source.rawValue, title: source.title, family: .timeSeries,
                          source: "lifecycle fixture", staleAfter: source.staleAfter),
            value: .timeSeries([.init(id: "pending", title: "Pending", unit: "",
                                      points: [.init(date: sampledAt, value: Double(successful))])]),
            sampledAt: sampledAt
        )
    }
}

/// Produces 150 ordered observations ten seconds apart, all within one source's freshness window.
private actor ProlongedRetentionProvider: OperationalProviding {
    private var tick = 0

    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        tick += 1
        let sampledAt = now.addingTimeInterval(-TimeInterval(150 - tick) * 10)
        return WidgetSnapshot(
            config: .init(id: source.rawValue, title: source.title, family: .timeSeries,
                          source: "lifecycle fixture", staleAfter: source.staleAfter),
            value: .timeSeries([.init(id: "pending", title: "Pending", unit: "",
                                      points: [.init(date: sampledAt, value: Double(tick))])]),
            sampledAt: sampledAt
        )
    }
}

final class RefreshLifecycleTests: XCTestCase {
    @MainActor func testHostRefreshIsSingleFlightThroughAlertRead() async {
        let provider = DeferredAlertProvider()
        let store = DashboardStore(provider: provider)
        store.use(provider, demo: false)

        let first = Task { await store.refresh() }
        for _ in 0..<1_000 {
            if await provider.waitingCount > 0 && store.hosts.count == 2 { break }
            await Task.yield()
        }
        let waitingForAlerts = await provider.waitingCount > 0
        XCTAssertTrue(waitingForAlerts, "First refresh should reach the alert read")
        XCTAssertTrue(store.loading, "Host loading stays true until alerts finish")
        XCTAssertEqual(store.hosts.count, 2)

        let overlapping = Task {
            await store.refresh()
            await provider.noteRefreshFinished()
        }
        for _ in 0..<1_000 {
            let calls = await provider.calls
            let completed = await provider.completedRefreshes
            if calls > 1 || completed > 0 { break }
            await Task.yield()
        }
        await provider.releaseAlerts()
        await first.value
        await overlapping.value

        let calls = await provider.calls
        XCTAssertEqual(calls, 1, "A refresh while alerts are loading must not start a second fetch")
        XCTAssertFalse(store.loading)
        XCTAssertEqual(store.alerts.map(\.id), ["late-alert"])
        XCTAssertTrue(store.alertsLoaded)
        XCTAssertFalse(store.alertsUnavailable)
    }

    @MainActor func testCanceledAlertReadLeavesLoadingFalseAndDropsLateAlerts() async {
        let provider = DeferredAlertProvider()
        let store = DashboardStore(provider: provider)
        store.use(provider, demo: false)

        let refreshing = Task { await store.refresh() }
        for _ in 0..<1_000 {
            if await provider.waitingCount > 0 && store.hosts.count == 2 { break }
            await Task.yield()
        }
        let waitingForAlerts = await provider.waitingCount > 0
        XCTAssertTrue(waitingForAlerts, "Refresh should be waiting for alerts")
        refreshing.cancel()
        await provider.releaseAlerts()
        await refreshing.value

        XCTAssertFalse(store.loading)
        XCTAssertNil(store.error)
        XCTAssertEqual(store.hosts.count, 2, "Hosts that already arrived remain visible")
        XCTAssertTrue(store.alerts.isEmpty)
        XCTAssertFalse(store.alertsLoaded)
    }

    @MainActor func testHostPollPauseAndOfflineRetriesRecoverWithLastKnownData() async throws {
        let provider = LifecycleHostProvider()
        let store = DashboardStore(provider: provider)
        store.use(provider, demo: false)

        await store.refresh()
        XCTAssertNil(store.error)
        XCTAssertEqual(store.hosts.first?.cpu, 1.0)
        let firstSuccess = try XCTUnwrap(store.lastSuccess)

        await provider.armGate()
        let paused = Task { await store.poll() }
        for _ in 0..<1_000 {
            if await provider.waitingAtGate { break }
            await Task.yield()
        }
        let waitingAtGate = await provider.waitingAtGate
        XCTAssertTrue(waitingAtGate, "Poll should be waiting inside the in-flight fetch")
        paused.cancel()
        await provider.releaseGate()
        await paused.value
        XCTAssertFalse(store.loading)
        XCTAssertEqual(store.hosts.first?.cpu, 1.0, "A canceled background refresh must not replace last-known hosts")
        XCTAssertEqual(store.lastSuccess, firstSuccess)

        await provider.setFailing(true)
        let failingPoll = Task { await store.poll() }
        for _ in 0..<1_000 {
            if store.error != nil && !store.loading { break }
            await Task.yield()
        }
        failingPoll.cancel()
        await failingPoll.value
        let failingError = store.error
        XCTAssertNotNil(failingError)
        XCTAssertEqual(store.hosts.first?.cpu, 1.0, "Offline retry keeps last-known hosts")
        XCTAssertEqual(store.lastSuccess, firstSuccess, "Failed retries must not advance last success")

        await provider.setFailing(false)
        let recoveredPoll = Task { await store.poll() }
        for _ in 0..<1_000 {
            if store.hosts.first?.cpu == 3.0 && store.error == nil && !store.loading { break }
            await Task.yield()
        }
        recoveredPoll.cancel()
        await recoveredPoll.value
        XCTAssertNil(store.error)
        XCTAssertEqual(store.hosts.first?.cpu, 3.0)
        XCTAssertNotEqual(store.lastSuccess, firstSuccess)
        XCTAssertFalse(store.loading)

        let calls = await provider.calls
        XCTAssertEqual(calls, 4)
    }

    @MainActor func testSummaryPollPauseRetainsLastGoodAndForegroundResumePublishesLatest() async throws {
        let provider = LifecycleSummaryProvider()
        let store = OperationalStore(provider: provider)
        let source = OperationalSource.sampleList

        await store.refresh(sources: [source])
        let initial = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertEqual(listState(of: initial), "1")

        await provider.armGate()
        let paused = Task { await store.poll(sources: [source]) }
        for _ in 0..<1_000 {
            if await provider.waitingAtGate { break }
            await Task.yield()
        }
        let waitingAtGate = await provider.waitingAtGate
        XCTAssertTrue(waitingAtGate, "Summary poll should be waiting inside the in-flight fetch")
        paused.cancel()
        await provider.releaseGate()
        await paused.value
        XCTAssertFalse(store.loading)
        let retained = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertEqual(listState(of: retained), "1", "A canceled background refresh keeps last-good data")
        XCTAssertNil(retained.issue)

        let resumed = Task { await store.poll(sources: [source]) }
        for _ in 0..<1_000 {
            if let snapshot = store.snapshots[source.id], listState(of: snapshot) == "3", !store.loading { break }
            await Task.yield()
        }
        resumed.cancel()
        await resumed.value
        let recovered = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertEqual(listState(of: recovered), "3")
        XCTAssertNil(recovered.issue)
        XCTAssertFalse(store.loading)

        let calls = await provider.calls
        XCTAssertEqual(calls, 3)
    }

    @MainActor func testSeriesOutageRetriesKeepStaleDataAndReconnectClearsFailure() async throws {
        let provider = SeriesOutageProvider()
        let store = OperationalStore(provider: provider)
        let source = OperationalSource(
            id: "lifecycle-series", title: "Lifecycle", presentation: .timeSeries,
            endpoint: URL(string: "https://lifecycle.example.invalid/status")!,
            fields: [.init(key: "pending", label: "Pending", kind: .count)],
            staleAfter: 300
        )

        await store.refresh(sources: [source])
        let initial = try XCTUnwrap(store.snapshots[source.id])
        let initialSampledAt = initial.sampledAt
        XCTAssertNil(initial.issue)
        guard case .timeSeries(let initialItems) = initial.value else {
            XCTFail("Expected time series")
            return
        }
        XCTAssertEqual(initialItems.first?.points.map(\.value), [1.0])

        await provider.setFailing(true)
        for episode in 0..<2 {
            await store.refresh(sources: [source])
            let failed = try XCTUnwrap(store.snapshots[source.id])
            XCTAssertEqual(failed.issue, .unavailable, "Failure episode \(episode)")
            XCTAssertEqual(failed.sampledAt, initialSampledAt, "Failure episode \(episode) keeps source time")
            XCTAssertEqual(failed.failedResponse?.issue, .unavailable, "Failure episode \(episode) records the latest failure separately")
            guard case .timeSeries(let failedItems) = failed.value else {
                XCTFail("Expected retained time series")
                return
            }
            XCTAssertEqual(failedItems.first?.points.map(\.value), [1.0], "Failed refreshes never append a sample")
            XCTAssertFalse(store.loading)
        }

        let failedCalls = await provider.calls
        XCTAssertEqual(failedCalls, 3)
        await provider.setFailing(false)
        await store.refresh(sources: [source])
        let recovered = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertNil(recovered.issue)
        XCTAssertNil(recovered.failedResponse)
        XCTAssertNotEqual(recovered.sampledAt, initialSampledAt)
        guard case .timeSeries(let recoveredItems) = recovered.value else {
            XCTFail("Expected recovered time series")
            return
        }
        let points = recoveredItems.first?.points ?? []
        XCTAssertEqual(points.map(\.value), [1.0, 2.0])
        XCTAssertEqual(points.map(\.segment), [0, 1], "Recovery after failures starts a new segment")
    }

    @MainActor func testProlongedRefreshCyclesKeepObservedSeriesBound() async throws {
        let provider = ProlongedRetentionProvider()
        let store = OperationalStore(provider: provider)
        let source = OperationalSource(
            id: "lifecycle-retention", title: "Retention", presentation: .timeSeries,
            endpoint: URL(string: "https://retention.example.invalid/status")!,
            fields: [.init(key: "pending", label: "Pending", kind: .count)],
            staleAfter: 4_000
        )

        for _ in 0..<150 {
            await store.refresh(sources: [source])
        }

        XCTAssertFalse(store.loading)
        let snapshot = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertNil(snapshot.issue)
        guard case .timeSeries(let items) = snapshot.value else {
            XCTFail("Expected time series")
            return
        }
        let points = try XCTUnwrap(items.first?.points)
        XCTAssertEqual(points.count, 60)
        XCTAssertEqual(points.first?.value, 91.0)
        XCTAssertEqual(points.last?.value, 150.0)
        let oldest = try XCTUnwrap(points.first?.date)
        XCTAssertLessThanOrEqual(Date().timeIntervalSince(oldest), 1_800)
        XCTAssertLessThanOrEqual(points.count, 60)
        XCTAssertEqual(points.map(\.value), (91...150).map { Double($0) })
    }
}
