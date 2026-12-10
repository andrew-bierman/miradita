import XCTest
@testable import DashboardCore

final class OperationalFieldPathTests: XCTestCase {
    private func source() throws -> OperationalSource {
        let path = try SourceFieldPath(components: [.key("unknown"), .key("items"), .index(0), .key("value")])
        return OperationalSource(id: "nested", title: "Nested", presentation: .statistics,
            endpoint: URL(string: "https://example.invalid/status")!,
            fields: [.init(key: "chosen", label: "Chosen", kind: .number, path: path)])
    }
    private func value(_ snapshot: WidgetSnapshot) -> StatisticValue? {
        guard case .statistics(let values) = snapshot.value else { return nil }
        return values.first?.value
    }
    func testDiscoveredNestedScalarProjectsWithoutTopLevelScalarsAndSurvivesPersistence() throws {
        let bytes = Data(#"{"unknown":{"items":[{"value":0}]}}"#.utf8)
        let original = try source()
        let restored = try DeploymentConfiguration.decode(DeploymentConfiguration(sources: [original]).encoded())
        XCTAssertEqual(restored.sources, [original])
        let snapshot = OperationalSnapshots.decode(bytes, source: restored.sources[0], now: Date())
        XCTAssertNil(snapshot.issue)
        XCTAssertEqual(value(snapshot), .number(0))
        XCTAssertEqual(snapshot.sourceDocument, SourceDocument(data: bytes))
        XCTAssertTrue(snapshot.fieldNotices.isEmpty)
    }
    func testMissingNullTypeChangeAndAmbiguityHaveDistinctReasons() throws {
        let source = try source()
        var reasons = Set<String>()
        for body in [#"{"unknown":{"items":[]}}"#, #"{"unknown":{"items":[{"value":null}]}}"#,
                     #"{"unknown":{"items":[{"value":"0"}]}}"#, #"{"unknown":{"items":[{"value":1,"value":2}]}}"#] {
            let snapshot = OperationalSnapshots.decode(Data(body.utf8), source: source, now: Date())
            XCTAssertEqual(value(snapshot), .missing)
            reasons.insert(try XCTUnwrap(snapshot.fieldNotices["chosen"]))
        }
        XCTAssertEqual(reasons.count, 4)
    }
    func testRestoredSecretPathIsRejectedAndNeverProjected() throws {
        var source = try source()
        source.fields[0].path = try SourceFieldPath(components: [.key("password")])
        XCTAssertThrowsError(try source.validated())
        let snapshot = OperationalSnapshots.decode(Data(#"{"password":"private"}"#.utf8), source: source, now: Date())
        XCTAssertEqual(value(snapshot), .missing)
        XCTAssertNotNil(snapshot.fieldNotices["chosen"])
    }
    func testLegacyFlatFieldRoundTripAndUnknownUnitsStayUnchanged() throws {
        let data = try JSONEncoder().encode(OperationalField(key: "count", label: "Count", kind: .count))
        let decoded = try JSONDecoder().decode(OperationalField.self, from: data)
        XCTAssertNil(decoded.path)
        XCTAssertEqual(decoded.unit, "")
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("path"))
    }
    func testImpreciseNumericProjectionHasReasonRatherThanRoundedValue() throws {
        let source = try source()
        let snapshot = OperationalSnapshots.decode(Data(#"{"unknown":{"items":[{"value":9007199254740993}]}}"#.utf8), source: source, now: Date())
        XCTAssertEqual(value(snapshot), .missing)
        XCTAssertNotNil(snapshot.fieldNotices["chosen"])
    }
    func testUnderflowAndLongPrecisionRemainExactOnlyInRetainedDocument() throws {
        let source = try source()
        for token in ["1e-400", "0.12345678901234567890123456789012345678901234567890"] {
            let body = "{\"unknown\":{\"items\":[{\"value\":" + token + "}]}}"
            let snapshot = OperationalSnapshots.decode(Data(body.utf8), source: source, now: Date())
            XCTAssertEqual(value(snapshot), .missing)
            XCTAssertNotNil(snapshot.fieldNotices["chosen"])
            XCTAssertEqual(snapshot.sourceDocument, SourceDocument(data: Data(body.utf8)))
        }
    }

    func testEquivalentNumericSpellingsAndLargeNativeExponentRemainUsable() throws {
        let source = try source()
        for (token, expected) in [("1.000e2", 100.0), ("-0.0", -0.0), ("1e200", 1e200), ("0.12500", 0.125)] {
            let body = "{\"unknown\":{\"items\":[{\"value\":" + token + "}]}}"
            let snapshot = OperationalSnapshots.decode(Data(body.utf8), source: source, now: Date())
            XCTAssertEqual(value(snapshot), .number(expected))
            XCTAssertTrue(snapshot.fieldNotices.isEmpty)
        }
    }

}
