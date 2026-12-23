import XCTest
@testable import DashboardCore

/// Simulates app task cancellation/resumption without changing any system network setting.
private actor PollGate: DashboardProvider, OperationalProviding {
    private var began: XCTestExpectation?
    private var pending: [CheckedContinuation<Void, Never>] = []
    private(set) var count = 0
    func arm(_ expectation: XCTestExpectation) { began = expectation }
    private func suspend() async {
        count += 1
        await withCheckedContinuation { continuation in
            pending.append(continuation)
            began?.fulfill()
            began = nil
        }
    }
    func finish() {
        let continuations = pending
        pending.removeAll()
        for continuation in continuations { continuation.resume() }
    }
    func fetch() async throws -> [HostSnapshot] {
        await suspend()
        return try await FixtureProvider(now: Date(timeIntervalSince1970: 100)).fetch()
    }
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        await suspend()
        return WidgetSnapshot(config: .init(id: source.rawValue, title: source.title, family: source.family, source: "simulated"),
                              value: .list([]), sampledAt: Date(timeIntervalSince1970: 100))
    }
}

final class PollLifecycleTests: XCTestCase, @unchecked Sendable {
    @MainActor func testAlreadyCanceledPollNeverStartsEitherProvider() async {
        let provider = PollGate()
        let hosts = DashboardStore(provider: provider)
        let summaries = OperationalStore(provider: provider)
        // Main-actor inheritance makes cancel happen before the task starts.
        let polling = Task {
            await hosts.poll()
            await summaries.poll(sources: [.sampleList])
        }
        polling.cancel()
        await polling.value
        let count = await provider.count
        XCTAssertEqual(count, 0)
        XCTAssertFalse(hosts.loading)
        XCTAssertFalse(summaries.loading)
        XCTAssertTrue(hosts.hosts.isEmpty)
        XCTAssertTrue(summaries.snapshots.isEmpty)
    }
    @MainActor func testHostPollingCanCancelAndResumeWithoutPublishingCanceledResults() async {
        let provider = PollGate()
        let store = DashboardStore(provider: provider)
        for round in 1...2 {
            let started = expectation(description: "host poll \(round) began")
            await provider.arm(started)
            let polling = Task { await store.poll() }
            await fulfillment(of: [started], timeout: 2)
            XCTAssertTrue(store.loading)
            polling.cancel()
            await provider.finish()
            await polling.value
            XCTAssertFalse(store.loading)
            XCTAssertTrue(store.hosts.isEmpty)
            XCTAssertNil(store.error)
            XCTAssertNil(store.lastSuccess)
            let calls = await provider.count
            XCTAssertEqual(calls, round, "Each resumed poll starts one fetch; canceled loop must terminate")
        }
    }

    @MainActor func testSummaryPollingCanCancelAndResumeWithoutPublishingCanceledResults() async {
        let provider = PollGate()
        let store = OperationalStore(provider: provider)
        for round in 1...2 {
            let started = expectation(description: "summary poll \(round) began")
            await provider.arm(started)
            let polling = Task { await store.poll(sources: [.sampleList]) }
            await fulfillment(of: [started], timeout: 2)
            XCTAssertTrue(store.loading)
            polling.cancel()
            await provider.finish()
            await polling.value
            XCTAssertFalse(store.loading)
            XCTAssertTrue(store.snapshots.isEmpty)
            let calls = await provider.count
            XCTAssertEqual(calls, round, "Each resumed poll starts one fetch; canceled loop must terminate")
        }
    }

    @MainActor func testOverlappingHostPollRestartPublishesReplacementResults() async {
        let provider = PollGate()
        let store = DashboardStore(provider: provider)

        let firstStarted = expectation(description: "first poll began")
        await provider.arm(firstStarted)
        let first = Task { await store.poll() }
        await fulfillment(of: [firstStarted], timeout: 2)

        first.cancel()

        let secondStarted = expectation(description: "replacement poll began before first unwound")
        await provider.arm(secondStarted)
        let second = Task { await store.poll() }
        await fulfillment(of: [secondStarted], timeout: 2)

        await provider.finish()
        await first.value
        for _ in 0..<20 where store.hosts.isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(store.hosts.count, 2)
        XCTAssertFalse(store.loading)
        XCTAssertNil(store.error)
        second.cancel()
        await second.value
    }

    @MainActor func testOverlappingSummaryPollRestartPublishesReplacementResults() async {
        let provider = PollGate()
        let store = OperationalStore(provider: provider)

        let firstStarted = expectation(description: "first summary poll began")
        await provider.arm(firstStarted)
        let first = Task { await store.poll(sources: [.sampleList]) }
        await fulfillment(of: [firstStarted], timeout: 2)

        first.cancel()

        let secondStarted = expectation(description: "replacement summary poll began before first unwound")
        await provider.arm(secondStarted)
        let second = Task { await store.poll(sources: [.sampleList]) }
        await fulfillment(of: [secondStarted], timeout: 2)

        await provider.finish()
        await first.value
        for _ in 0..<20 where store.snapshots.isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(store.snapshots[OperationalSource.sampleList.rawValue]?.sampledAt, Date(timeIntervalSince1970: 100))
        XCTAssertFalse(store.loading)
        second.cancel()
        await second.value
    }
}
