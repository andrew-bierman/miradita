import Foundation
import XCTest
@testable import DashboardCore

private actor HostRecoveryProvider: DashboardProvider {
    var shouldFail = false
    var generation = 0
    func setFail(_ fail: Bool) { shouldFail = fail }
    func fetch() async throws -> [HostSnapshot] {
        if shouldFail { throw URLError(.notConnectedToInternet) }
        generation += 1
        return [HostSnapshot(
            id: "h1", name: "Rig", status: "up",
            sampledAt: Date(timeIntervalSince1970: TimeInterval(1000 + generation)),
            cpu: Double(10 + generation), memory: 40, disk: 30, bytesPerSecond: 1024, history: []
        )]
    }
}

private actor ProlongedSeriesProvider: OperationalProviding {
    var tick = 0
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        tick += 1
        // Each sample is ten seconds newer than the previous one and stays inside the source window.
        let sampledAt = now.addingTimeInterval(-TimeInterval(150 - tick) * 10)
        let json = #"{"state":"Fresh","age":"0s","pending":\#(tick)}"#
        return OperationalSnapshots.decode(Data(json.utf8), source: source, now: sampledAt)
    }
}

final class RefreshRecoveryLifecycleTests: XCTestCase {
    @MainActor func testHostStorePreservesLastKnownHostsAcrossOfflineOutageAndRecovers() async {
        let provider = HostRecoveryProvider()
        let store = DashboardStore(provider: provider)

        await store.refresh()
        XCTAssertNil(store.error)
        XCTAssertEqual(store.hosts.count, 1)
        let firstSample = store.lastSuccess
        XCTAssertNotNil(firstSample)

        await provider.setFail(true)
        await store.refresh()
        XCTAssertNotNil(store.error)
        XCTAssertEqual(store.hosts.count, 1, "Offline failure must retain last-known hosts")
        XCTAssertEqual(store.lastSuccess, firstSample)

        await provider.setFail(false)
        await store.refresh()
        XCTAssertNil(store.error)
        XCTAssertEqual(store.hosts.count, 1)
        XCTAssertNotEqual(store.lastSuccess, firstSample)
    }

    @MainActor func testProlongedOperationalRefreshesRemainBounded() async throws {
        let provider = ProlongedSeriesProvider()
        let store = OperationalStore(provider: provider)
        var source = OperationalSource.sampleStats
        source.presentation = .timeSeries
        source.staleAfter = 4_000

        for _ in 0..<150 {
            await store.refresh(sources: [source])
        }

        let snapshot = try XCTUnwrap(store.snapshots[source.id])
        guard case .timeSeries(let items) = snapshot.value else {
            XCTFail("Expected timeSeries")
            return
        }
        let counts = items.map(\.points.count)
        XCTAssertEqual(counts.first, 60, "Series retention must stay bounded at 60 points over 150 refreshes: \(counts)")
        XCTAssertTrue(counts.allSatisfy { $0 <= 60 })
    }
}
