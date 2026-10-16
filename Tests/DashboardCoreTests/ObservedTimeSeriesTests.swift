import XCTest
@testable import DashboardCore

final class ObservedTimeSeriesTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 10000)
    private var source: OperationalSource {
        .init(id: "observed", title: "Observed", presentation: .timeSeries,
              endpoint: URL(string: "https://example.invalid/status")!,
              fields: [.init(key: "used", label: "Used", kind: .number, unit: "%")], freshness: .init())
    }
    private func sample(_ offset: Double, value: Double? = 25, stale: Bool = false, issue: WidgetIssue? = nil) -> WidgetSnapshot {
        let points = value.map { [TimeSeriesPoint(date: origin.addingTimeInterval(offset), value: $0)] } ?? []
        return .init(config: .init(id: source.id, title: source.title, family: .timeSeries, source: "fixture"), value: .timeSeries([.init(id: "used", title: "Used", unit: "%", points: points)]), sampledAt: origin.addingTimeInterval(offset), issue: issue, sourceIsStale: stale)
    }
    private func points(_ snapshot: WidgetSnapshot) -> [TimeSeriesPoint] {
        guard case .timeSeries(let values) = snapshot.value else { XCTFail("Expected series"); return [] }
        return values.first?.points ?? []
    }
    func testOnlyActualOrderedObservationsWithAgeJitterDedupeAndNoPrefill() {
        var history = ObservedTimeSeries(source: source)
        XCTAssertEqual(points(history.ingest(sample(0), now: origin)).map(\.value), [25])
        for offset in [0.0, 1.5, -10] { XCTAssertEqual(points(history.ingest(sample(offset), now: origin.addingTimeInterval(2))).count, 1) }
        let next = history.ingest(sample(30, value: 0), now: origin.addingTimeInterval(30))
        XCTAssertEqual(points(next).map(\.date), [origin, origin.addingTimeInterval(30)])
        XCTAssertEqual(points(next).map(\.value), [25, 0])
    }
    func testGapsAndBadObservationsBreakSegmentsWithoutReplacingLastGoodHistory() {
        var history = ObservedTimeSeries(source: source)
        _ = history.ingest(sample(0), now: origin)
        let stale = history.ingest(sample(30, value: 99, stale: true), now: origin.addingTimeInterval(30))
        XCTAssertEqual(points(stale).map(\.value), [25]); XCTAssertTrue(stale.isStale(at: origin.addingTimeInterval(30)))
        let resumed = history.ingest(sample(60, value: 30), now: origin.addingTimeInterval(60))
        XCTAssertEqual(points(resumed).map(\.segment), [0, 1])
        _ = history.ingest(sample(90, value: nil), now: origin.addingTimeInterval(90))
        let missingRecovery = history.ingest(sample(120, value: 31), now: origin.addingTimeInterval(120))
        XCTAssertEqual(points(missingRecovery).last?.segment, 2)
        let gap = history.ingest(sample(240, value: 32), now: origin.addingTimeInterval(240))
        XCTAssertEqual(points(gap).last?.segment, 3)
        for invalid in [sample(270, issue: .authentication), sample(270, value: .infinity), sample(600)] {
            XCTAssertEqual(points(history.ingest(invalid, now: origin.addingTimeInterval(270))).count, 4)
        }
    }
    func testRetentionIsBoundedByCountAndTimeEvenDuringFailures() {
        var history = ObservedTimeSeries(source: source)
        var last = sample(0)
        for i in 0..<100 { last = history.ingest(sample(Double(i * 10)), now: origin.addingTimeInterval(Double(i * 10))) }
        XCTAssertEqual(points(last).count, 60)
        XCTAssertEqual(points(last).first?.date, origin.addingTimeInterval(400))
        let expired = history.ingest(sample(3000, issue: .unavailable), now: origin.addingTimeInterval(3000))
        XCTAssertTrue(points(expired).isEmpty); XCTAssertEqual(expired.issue, .unavailable)
    }
    func testExplicitTimestampIsSourceTimeAndMissingTimestampNeverFallsBackToNow() throws {
        var configured = source
        configured.freshness?.timestampKey = "checked_at"
        _ = try configured.validated()
        let data = Data(#"{"state":"Fresh","age":"0s","checked_at":"2026-01-01T00:00:00Z","used":42}"#.utf8)
        let decoded = OperationalSnapshots.decode(data, source: configured, now: origin)
        XCTAssertEqual(points(decoded).first?.date, PBDate.parse("2026-01-01T00:00:00Z"))
        let missing = OperationalSnapshots.decode(Data(#"{"state":"Fresh","age":"0s","used":42}"#.utf8), source: configured, now: origin)
        XCTAssertNil(missing.sampledAt); XCTAssertTrue(points(missing).isEmpty)
        configured.fields[0].kind = .text
        XCTAssertThrowsError(try configured.validated())
        configured = source; configured.freshness?.timestampKey = ""
        XCTAssertThrowsError(try configured.validated())
    }
    @MainActor func testSourceIdentityChangeAndResetDiscardObservedHistory() async throws {
        let provider = SeriesProvider()
        let store = OperationalStore(provider: provider)
        await store.refresh(sources: [source])
        XCTAssertEqual(points(try XCTUnwrap(store.snapshots[source.id])).count, 1)
        var replacement = source; replacement.endpoint = URL(string: "https://other.example.invalid/status")!
        await store.refresh(sources: [replacement])
        XCTAssertEqual(points(try XCTUnwrap(store.snapshots[source.id])).count, 1)
        store.reset(); XCTAssertTrue(store.snapshots.isEmpty)
        await store.refresh(sources: [replacement])
        XCTAssertEqual(points(try XCTUnwrap(store.snapshots[source.id])).count, 1)
        await store.refresh(sources: [])
        XCTAssertNil(store.snapshots[source.id])
    }
}
private actor SeriesProvider: OperationalProviding {
    private var calls = 0
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        calls += 1
        return .init(config: .init(id: source.id, title: source.title, family: .timeSeries, source: "fixture"), value: .timeSeries([.init(id: "used", title: "Used", unit: "%", points: [.init(date: now, value: Double(calls))])]), sampledAt: now)
    }
}
