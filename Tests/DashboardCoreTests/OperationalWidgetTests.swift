import XCTest
@testable import DashboardCore

final class OperationalWidgetTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1000)
    private func source(_ presentation: OperationalSource.Presentation, fields: [OperationalField]) -> OperationalSource {
        .init(id: "typed", title: "Typed source", presentation: presentation, endpoint: URL(string: "https://example.invalid/status")!, fields: fields, freshness: .init())
    }
    func testExplicitHealthMappingKeepsMissingUnknownAndFreshnessIndependent() throws {
        let source = source(.health, fields: [
            .init(key: "gateway", label: "Gateway", kind: .text, detail: "Service status", healthStates: ["ok": .healthy, "degraded": .warning]),
            .init(key: "connected", label: "Connected", kind: .boolean, healthStates: ["true": .healthy, "false": .critical]),
            .init(key: "missing", label: "Missing", kind: .text, healthStates: ["ok": .healthy])])
        _ = try source.validated()
        let snapshot = OperationalSnapshots.decode(Data(#"{"state":"Fresh","age":"2s","gateway":"degraded","connected":false,"private":"not projected"}"#.utf8), source: source, now: now)
        guard case .health(let items) = snapshot.value else { return XCTFail("Health family lost") }
        XCTAssertEqual(items.map(\.state), [.warning, .critical, .unknown])
        XCTAssertEqual(items.map(\.id), ["gateway", "connected", "missing"])
        XCTAssertEqual(snapshot.sampledAt, now.addingTimeInterval(-2))
        XCTAssertFalse(snapshot.isStale(at: now), "A degraded service can still be a fresh observation")
        let failure = OperationalSnapshots.decode(Data(#"{"state":"Credential required","age":"0s","gateway":"ok","connected":true}"#.utf8), source: source, now: now)
        guard case .health(let unavailable) = failure.value else { return XCTFail() }
        XCTAssertTrue(unavailable.allSatisfy { $0.state == .unknown })
        XCTAssertEqual(failure.issue, .authentication); XCTAssertNil(failure.sampledAt)
        let unknown = OperationalSnapshots.decode(Data(#"{"state":"Fresh","age":"0s","gateway":"unexpected","connected":"true"}"#.utf8), source: source, now: now)
        guard case .health(let unknownItems) = unknown.value else { return XCTFail() }
        XCTAssertTrue(unknownItems.allSatisfy { $0.state == .unknown })
    }
    func testNumericHealthStateKeysMatchIntegersAndFractionsWithoutBreakingUnknown() throws {
        let source = source(.health, fields: [
            .init(key: "zero", label: "Zero", kind: .number, healthStates: ["0": .healthy, "200": .healthy]),
            .init(key: "http", label: "HTTP", kind: .number, healthStates: ["0": .healthy, "200": .healthy]),
            .init(key: "fraction", label: "Fraction", kind: .number, healthStates: ["1.5": .warning]),
            .init(key: "unmapped", label: "Unmapped", kind: .number, healthStates: ["0": .healthy, "200": .healthy])])
        _ = try source.validated()
        let snapshot = OperationalSnapshots.decode(Data(#"{"state":"Fresh","age":"1s","zero":0,"http":200,"fraction":1.5,"unmapped":503}"#.utf8), source: source, now: now)
        guard case .health(let items) = snapshot.value else { return XCTFail("Health family lost") }
        XCTAssertEqual(items.map(\.state), [.healthy, .healthy, .warning, .unknown])
    }
    func testGaugePreservesZeroAndOutOfRangeMeasurementWithoutInventingMissingValues() throws {
        let range = GaugeRange(minimum: 0, maximum: 100)
        let source = source(.gauges, fields: ["zero", "over", "below", "missing", "wrong"].map {
            .init(key: $0, label: $0, kind: .number, unit: "%", range: range)
        })
        _ = try source.validated()
        let snapshot = OperationalSnapshots.decode(Data(#"{"state":"Stale","age":"1s","zero":0,"over":140,"below":-10,"missing":null,"wrong":true}"#.utf8), source: source, now: now)
        guard case .gauges(let items) = snapshot.value else { return XCTFail() }
        XCTAssertEqual(items.map(\.value), [0, 140, -10, nil, nil])
        XCTAssertEqual(items.map(\.fraction), [0, 1, 0, nil, nil])
        XCTAssertTrue(snapshot.isStale(at: now))
        XCTAssertNil(GaugeItem(id: "invalid", title: "Invalid", value: .infinity, unit: "", minimum: 0, maximum: 100).fraction)
        XCTAssertNil(GaugeItem(id: "range", title: "Range", value: 1, unit: "", minimum: 5, maximum: 5).fraction)
        XCTAssertEqual(GaugeItem(id: "middle", title: "Middle", value: 25, unit: "", minimum: 0, maximum: 100).fraction, 0.25)
    }
    func testMalformedPresentationConfigurationIsRejectedAndRoundTrips() throws {
        var gauge = source(.gauges, fields: [.init(key: "used", label: "Used", kind: .number, range: .init(minimum: 0, maximum: 100))])
        let config = DeploymentConfiguration(sources: [gauge])
        XCTAssertEqual(try DeploymentConfiguration.decode(config.encoded()).sources, config.sources)
        gauge.fields[0].range = .init(minimum: 100, maximum: 0)
        XCTAssertThrowsError(try gauge.validated())
        gauge.fields[0].range = .init(minimum: -.greatestFiniteMagnitude, maximum: .greatestFiniteMagnitude)
        XCTAssertThrowsError(try gauge.validated())
        gauge.fields[0].range = nil
        XCTAssertThrowsError(try gauge.validated())
        XCTAssertThrowsError(try source(.health, fields: [.init(key: "status", label: "Status")]).validated())
        XCTAssertThrowsError(try source(.health, fields: [.init(key: "status", label: "Status", healthStates: [:])]).validated())
        let booleanGauge = source(.gauges, fields: [.init(key: "used", label: "Used", kind: .boolean, range: .init(minimum: 0, maximum: 100))])
        XCTAssertThrowsError(try booleanGauge.validated())
    }
    @MainActor func testFirstTransportFailureKeepsNewFamiliesRenderable() async {
        let store = OperationalStore(provider: FailingWidgetProvider())
        let health = source(.health, fields: [.init(key: "status", label: "Status", healthStates: ["ok": .healthy])])
        var gauge = source(.gauges, fields: [.init(key: "used", label: "Used", kind: .number, range: .init(minimum: 0, maximum: 100))]); gauge.id = "gauge"
        await store.refresh(sources: [health, gauge])
        XCTAssertEqual(store.snapshots[health.id]?.value.family, .health)
        XCTAssertEqual(store.snapshots[gauge.id]?.value.family, .gauges)
        XCTAssertEqual(store.snapshots[health.id]?.issue, .unavailable)
        XCTAssertEqual(store.snapshots[gauge.id]?.issue, .unavailable)
    }
}
private struct FailingWidgetProvider: OperationalProviding {
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot { throw DashboardError.unavailable }
}
