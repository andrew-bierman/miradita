import XCTest
@testable import DashboardCore

final class WidgetContractTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_792_065_600)
    func testHealthyDemoIsEntirelySyntheticAndHasSixPopulatedCards() {
        let samples = WidgetFixtures.healthySamples(now: now)
        XCTAssertEqual(samples.count, 6)
        XCTAssertEqual(Set(samples.map(\.id)).count, 6)
        XCTAssertTrue(samples.allSatisfy { $0.config.provenance == .fixture && $0.issue == nil && !$0.isStale(at: now) })
        XCTAssertEqual(Set(samples.map { $0.config.family.rawValue }), ["statistics", "list", "health", "gauges", "timeSeries"])
        guard case .timeSeries(let series) = samples.last?.value else { return XCTFail("Expected demo history") }
        XCTAssertEqual(series.first?.points.count, 6)
    }
    func testFixtureProvenanceSurvivesFailureAndRefresh() {
        let samples = WidgetFixtures.samples(now: now)
        XCTAssertFalse(samples.isEmpty)
        for sample in samples {
            XCTAssertEqual(sample.config.provenance, .fixture)
            XCTAssertEqual(sample.failing(.unavailable).config.provenance, .fixture)
            XCTAssertEqual(sample.refreshed(value: sample.value, sampledAt: now).config.provenance, .fixture)
        }
    }
    func testSourceProvenanceDefaultsLiveAndExplicitFixtureDecodes() throws {
        let source = OperationalSource(id: "test", title: "Test", presentation: .statistics,
            endpoint: URL(string: "https://example.invalid/status")!, fields: [.init(key: "count", label: "Count")])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(source)) as? [String: Any])
        object.removeValue(forKey: "provenance")
        let legacy = try JSONDecoder().decode(OperationalSource.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(legacy.provenance ?? .live, .live)
        object["provenance"] = "fixture"
        let fixture = try JSONDecoder().decode(OperationalSource.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(fixture.provenance, .fixture)
        object["provenance"] = "pretend-live"
        XCTAssertThrowsError(try JSONDecoder().decode(OperationalSource.self, from: JSONSerialization.data(withJSONObject: object)))
    }
    func testHTTPFixtureProjectionAndSessionHistoryKeepProvenance() {
        let source = OperationalSource(id: "synthetic-series", title: "Synthetic", presentation: .timeSeries,
            endpoint: URL(string: "https://example.invalid/status")!,
            fields: [.init(key: "count", label: "Count", kind: .number)], provenance: .fixture)
        let snapshot = OperationalSnapshots.decode(Data(#"{"count":7}"#.utf8), source: source, now: now)
        XCTAssertEqual(snapshot.config.provenance, .fixture)
        var history = ObservedTimeSeries(source: source)
        XCTAssertEqual(history.ingest(snapshot, now: now).config.provenance, .fixture)
        let failed = OperationalSnapshots.decode(Data(), source: source, now: now)
        XCTAssertEqual(failed.config.provenance, .fixture)
        XCTAssertEqual(failed.issue, .unavailable)
    }
    func testStatisticScalarsPreserveMissingAndBoolean() throws {
        let values = try JSONDecoder().decode([StatisticValue].self, from: Data(#"[42,3.5,"ready",true,false,null]"#.utf8))
        XCTAssertEqual(values, [.number(42), .number(3.5), .text("ready"), .boolean(true), .boolean(false), .missing])
        XCTAssertThrowsError(try JSONDecoder().decode(StatisticValue.self, from: Data("{}".utf8)))
        XCTAssertEqual(values.last?.displayText, "Unavailable")
    }
    func testSecondIntegrationUsesSameFamilyWithoutNewViewContract() {
        let samples = WidgetFixtures.samples(now: now)
        let stats = samples.filter { $0.id == "homarr:books" || $0.id == "homarr:media" }
        XCTAssertEqual(stats.count, 2)
        XCTAssertNotEqual(stats[0].config.title, stats[1].config.title)
        for snapshot in stats {
            XCTAssertEqual(snapshot.config.family, .statistics)
            guard case .statistics(let values) = snapshot.value else { return XCTFail("Expected shared statistics family") }
            XCTAssertFalse(values.isEmpty)
            XCTAssertFalse(snapshot.isStale(at: now))
        }
    }
    func testTransportFailureDoesNotReuseAnEarlierFailureResponse() {
        let original = WidgetFixtures.healthySamples(now: now)[0]
        let oldDocument = SourceDocument(data: Data(#"{"error":"old domain failure"}"#.utf8))
        let previous = WidgetSnapshot(config: original.config, value: original.value,
            sampledAt: original.sampledAt, sourceDocument: original.sourceDocument,
            failedResponse: .init(issue: .authentication, reason: "Old domain failure", document: oldDocument,
                receivedAt: now, source: original.config.source))
        let attemptedAt = now.addingTimeInterval(30)
        let failed = previous.failing(.unavailable, receivedAt: attemptedAt)
        XCTAssertEqual(failed.sampledAt, original.sampledAt)
        XCTAssertEqual(failed.sourceDocument, original.sourceDocument)
        XCTAssertEqual(failed.failedResponse?.issue, .unavailable)
        XCTAssertEqual(failed.failedResponse?.receivedAt, attemptedAt)
        XCTAssertNil(failed.failedResponse?.reason)
        XCTAssertNil(failed.failedResponse?.document)
    }

    func testInitialFailureDoesNotInventARetainedSample() {
        let config = WidgetFixtures.healthySamples(now: now)[0].config
        let initial = WidgetSnapshot(config: config, value: .statistics([]), sampledAt: nil)
        let failed = initial.failing(.unavailable, receivedAt: now)
        XCTAssertEqual(failed.issue, .unavailable)
        XCTAssertNil(failed.sampledAt)
        XCTAssertNil(failed.failedResponse)
    }

    func testFailureIsLocalAndRecoveryReplacesTimestampAndClearsIssue() {
        let samples = WidgetFixtures.samples(now: now)
        let original = samples.first { $0.id == "homarr:books" }!
        let failed = original.failing(.authentication, receivedAt: now)
        XCTAssertEqual(failed.issue, .authentication)
        XCTAssertEqual(failed.failedResponse?.issue, .authentication)
        XCTAssertEqual(failed.failedResponse?.receivedAt, now)
        XCTAssertNil(failed.failedResponse?.document)
        XCTAssertEqual(failed.sampledAt, original.sampledAt)
        XCTAssertTrue(failed.isStale(at: now.addingTimeInterval(3601)))
        XCTAssertNil(samples.first { $0.id == "homarr:media" }!.issue)
        let recovered = failed.refreshed(value: .statistics([.init(id: "books", label: "Books", value: .number(129), unit: "count")]), sampledAt: now.addingTimeInterval(3601))
        XCTAssertNil(recovered.issue)
        XCTAssertNil(recovered.failedResponse)
        XCTAssertFalse(recovered.isStale(at: now.addingTimeInterval(3601)))
        XCTAssertEqual(recovered.config.id, original.config.id)
        guard case .statistics(let values) = recovered.value else { return XCTFail("Missing recovered values") }
        XCTAssertEqual(values.first?.value, .number(129))
    }
    func testUnsupportedAndPartialOutageFixtures() {
        let samples = WidgetFixtures.samples(now: now)
        XCTAssertEqual(Set(samples.map(\.id)).count, samples.count)
        XCTAssertEqual(samples.first { $0.id == "outage" }!.issue, .unavailable)
        XCTAssertTrue(samples.first { $0.id == "outage" }!.isStale(at: now))
        XCTAssertEqual(samples.first { $0.id == "revoked" }!.issue, .authentication)
        XCTAssertEqual(samples.first { $0.id == "unknown" }!.value.family, .unsupported)
        guard case .metrics(let hosts) = samples[0].value else { return XCTFail("Missing metrics") }
        XCTAssertEqual(hosts.first?.history.count, 2)
    }
    func testAbsentFutureAndBoundaryTimestamps() {
        let config = WidgetConfig(id: "x", title: "X", family: .list, source: "Fixture", staleAfter: 60)
        XCTAssertTrue(WidgetSnapshot(config: config, value: .list([]), sampledAt: nil).isStale(at: now))
        XCTAssertTrue(WidgetSnapshot(config: config, value: .list([]), sampledAt: now.addingTimeInterval(61)).isStale(at: now))
        XCTAssertTrue(WidgetSnapshot(config: config, value: .list([]), sampledAt: now.addingTimeInterval(-60)).isStale(at: now))
    }
    func testMismatchedFamilyBecomesUnsupported() {
        let snapshot = WidgetSnapshot(config: .init(id: "x", title: "X", family: .list, source: "Fixture"), value: .statistics([]), sampledAt: now)
        XCTAssertEqual(snapshot.issue, .unsupported)
        XCTAssertEqual(snapshot.value.family, .unsupported)
    }
}
