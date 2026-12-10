import XCTest
@testable import DashboardCore

final class BoardImportEvidenceTests: XCTestCase {
    private func preview(extra: String = "") throws -> BoardImportPreview {
        let data = Data("[{\"name\":\"Work\",\"services\":[],\"unknown\":{\"text\":\"unexpected safe text\",\"exact\":123456789012345678901,\"items\":[null,false,0]},\"headers\":{\"X-Custom\":\"secret-marker\"},\"other\":\"https://user:password@example.test/?token=secret-marker\"\(extra)}]".utf8)
        return try OperationalClient.decodeConfiguredBoardPreview(data, deployment: .empty)
    }
    @MainActor func testLegacyStoreLoadsWithoutRewritingSavedBytes() throws {
        let suite = "BoardImportEvidenceTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacy = Data(#"{"version":1,"title":"Personal","columns":1,"cards":[]}"#.utf8)
        defaults.set(legacy, forKey: ConfigurationStore.storageKey)
        do {
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertNil(store.configuration.importEvidence)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), legacy)
        }
    }
    func testImportedEvidenceRoundTripsUnknownValuesOrderAndRedactions() throws {
        let candidate = try preview().configuration
        let encoded = try candidate.encoded()
        let restored = try DashboardConfiguration.decode(encoded)
        let evidence = try XCTUnwrap(restored.importEvidence)
        let document = evidence.sourceDocument
        let prefix: [SourceFieldPath.Component] = [.index(0), .key("unknown")]
        XCTAssertEqual(try SourceFieldPath(components: prefix + [.key("text")]).resolve(in: document), .value(.string("unexpected safe text")))
        XCTAssertEqual(try SourceFieldPath(components: prefix + [.key("exact")]).resolve(in: document), .value(.number("123456789012345678901")))
        XCTAssertEqual(try SourceFieldPath(components: prefix + [.key("items"), .index(0)]).resolve(in: document), .value(.null))
        XCTAssertEqual(try SourceFieldPath(components: [.index(0), .key("headers")]).resolve(in: document), .unavailable(.redacted))
        XCTAssertEqual(try SourceFieldPath(components: [.index(0), .key("other")]).resolve(in: document), .unavailable(.redacted))
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("secret-marker"))
        XCTAssertEqual(restored.importEvidence, candidate.importEvidence)
        if case .array(let groups) = document.root, case .object(let fields) = groups.first {
            XCTAssertEqual(fields.map(\.name), ["name", "services", "unknown", "headers", "other"])
        } else { XCTFail("Expected original ordered group fields") }
        XCTAssertFalse(evidence.entries.isEmpty)
    }
    func testOrdinaryLayoutEditPreservesOriginalImportEvidence() throws {
        var candidate = try preview().configuration
        let original = candidate.importEvidence
        candidate.title = "Personal layout"
        candidate.columns = 3
        candidate.cards[0].density = .compact
        XCTAssertEqual(try DashboardConfiguration.decode(candidate.encoded()).importEvidence, original)
    }
    func testEvidenceOverflowHasExplicitReceiptAndKeepsCandidate() throws {
        let items = Array(repeating: "1234567890abcdef", count: 8_000)
        let json = String(decoding: try JSONEncoder().encode(items), as: UTF8.self)
        let result = try preview(extra: ",\"large\":\(json)")
        XCTAssertNotNil(result.document.root, "Source tree fits the transient network/tree bounds")
        let restored = try DashboardConfiguration.decode(result.configuration.encoded())
        let evidence = try XCTUnwrap(restored.importEvidence)
        XCTAssertNil(evidence.sourceDocument.root, "Typed encoding must use an explicit receipt when over budget")
        XCTAssertTrue(evidence.unavailableReason?.contains("256 KiB") == true)
        XCTAssertEqual(restored.cards, try preview().configuration.cards)
    }
    func testMalformedEvidenceIsRejectedRatherThanDroppingOriginalConfiguration() throws {
        let data = try preview().configuration.encoded()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var evidence = try XCTUnwrap(object["importEvidence"] as? [String: Any])
        evidence["version"] = 99
        object["importEvidence"] = evidence
        XCTAssertThrowsError(try DashboardConfiguration.decode(JSONSerialization.data(withJSONObject: object)))
    }
    func testLargeEvidenceLocalEnvelopeRoundTripsAboveNetworkBudget() throws {
        let text = String(repeating: "a", count: 190_000)
        let result = try preview(extra: ",\"large\":\"\(text)\"")
        var candidate = result.configuration
        // Several lengthy native notices remain below the independent 256 KiB layout budget.
        candidate.cards = (0..<32).map { .init(id: "card-\($0)", type: "statistics", title: String(repeating: "b", count: 120),
            binding: .init(source: String(repeating: "s", count: 120), fieldKeys: (0..<32).map { "field-\($0)-" + String(repeating: "k", count: 100) }), notice: String(repeating: "n", count: 500)) }
        candidate.sections = nil
        let data = try candidate.encoded()
        XCTAssertGreaterThan(data.count, DashboardConfiguration.maximumBytes)
        XCTAssertLessThanOrEqual(data.count, DashboardConfiguration.maximumStoredBytes)
        XCTAssertEqual(try DashboardConfiguration.decode(data), candidate)
        XCTAssertNotNil(try DashboardConfiguration.decode(data).importEvidence?.sourceDocument.root)
    }

    @MainActor func testStoreApplyAndRelaunchPreserveCanonicalEvidence() throws {
        let suite = "BoardImportEvidenceStore-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let candidate = try preview().configuration
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try candidate.encoded()))
        let saved = try XCTUnwrap(defaults.data(forKey: ConfigurationStore.storageKey))
        let restored = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(restored.configuration.importEvidence, candidate.importEvidence)
        XCTAssertEqual(store.configuration, restored.configuration)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), saved)
        let forged = String(decoding: saved, as: UTF8.self).replacingOccurrences(of: "unexpected safe text", with: "https://example.invalid/?token=secret-marker")
        XCTAssertFalse(store.apply(Data(forged.utf8)), "Restored evidence must obey URL redaction")
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), saved)
    }

    @MainActor func testPrettyPrintedEnvelopeOverflowStoresVisibleReceiptConsistently() throws {
        var nested: Any = Array(repeating: "safe", count: 2_000)
        for _ in 0..<20 { nested = [nested] }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: nested), as: UTF8.self)
        let candidate = try preview(extra: ",\"deep\":\(json)").configuration
        XCTAssertNotNil(candidate.importEvidence?.root)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertGreaterThan(try encoder.encode(candidate).count, DashboardConfiguration.maximumStoredBytes)
        let suite = "BoardImportEvidenceOverflow-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try JSONEncoder().encode(candidate)))
        XCTAssertNil(store.configuration.importEvidence?.root)
        XCTAssertTrue(store.configuration.importEvidence?.unavailableReason?.contains("combined local storage budget") == true)
        XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).configuration, store.configuration)
    }

}
