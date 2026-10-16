import XCTest
@testable import DashboardCore

final class CapabilityPolicyTests: XCTestCase {
    func testPresetsDependenciesAndUnknownRequests() throws {
        XCTAssertEqual(CapabilityPolicy.release.enabled, [.homepage, .beszel, .healthyDemo])
        XCTAssertEqual(CapabilityPolicy.development.enabled, Set(Capability.allCases))
        XCTAssertThrowsError(try CapabilityPolicy(enabled: [.scenarioGallery]))
        XCTAssertThrowsError(try CapabilityPolicy(enabled: [.agentActivity]))
        XCTAssertThrowsError(try CapabilityPolicy(enabledNames: ["homepage", "unknown"]))
        XCTAssertNoThrow(try CapabilityPolicy(enabled: [.healthyDemo, .scenarioGallery]))
        #if DEBUG
        XCTAssertEqual(CapabilityPolicy.current, .development)
        #else
        XCTAssertEqual(CapabilityPolicy.current, .release)
        #endif
    }
    func testResolutionPreservesUnknownAndDisabledCards() throws {
        let legacy = DashboardConfiguration.Card(id: "books", type: "statistics", binding: .init(source: "homarr:books"))
        XCTAssertNotNil(CapabilityPolicy.release.resolve(card: legacy, source: nil))
        XCTAssertNil(CapabilityPolicy.development.resolve(card: legacy, source: nil))
        var unknown = legacy; unknown.capability = "futureFeature"
        XCTAssertTrue(try XCTUnwrap(CapabilityPolicy.development.resolve(card: unknown, source: nil)).contains("Unknown"))
        let noFeatures = try CapabilityPolicy(enabled: [])
        XCTAssertNotNil(noFeatures.resolve(card: DashboardConfiguration.standard.cards[0], source: nil))
        var source = OperationalSource(id: "ops", title: "Operations", presentation: .statistics, endpoint: URL(string: "https://example.com/status")!, fields: [])
        let card = DashboardConfiguration.Card(id: "ops", type: "statistics", binding: .init(source: "ops"))
        XCTAssertNil(CapabilityPolicy.release.resolve(card: card, source: source))
        XCTAssertNotNil(noFeatures.resolve(card: card, source: source))
        source.activity = .init(host: "host", provider: .codex)
        XCTAssertNotNil(CapabilityPolicy.release.resolve(card: card, source: source))
        XCTAssertNil(CapabilityPolicy.development.resolve(card: card, source: source))
        var explicit = card; explicit.capability = "scenarioGallery"
        XCTAssertNotNil(CapabilityPolicy.release.resolve(card: explicit, source: nil))
        XCTAssertNil(CapabilityPolicy.development.resolve(card: explicit, source: nil))
    }
    @MainActor func testRawHomarrGateAndNativePreservation() throws {
        let data = Data(#"{"name":"Offline","layouts":[{"id":"base","role":"base","columnCount":2}],"items":[]}"#.utf8)
        XCTAssertThrowsError(try ConfigurationStore.preview(data, policy: .release)) { error in
            guard case ConfigurationError.featureUnavailable = error else { return XCTFail("Expected capability diagnostic, got \(error)") }
        }
        XCTAssertEqual(try ConfigurationStore.preview(data, policy: .development).title, "Offline")
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        XCTAssertTrue(store.apply(try DashboardConfiguration.standard.encoded()))
        let saved = defaults.data(forKey: ConfigurationStore.storageKey)
        XCTAssertFalse(store.apply(data))
        XCTAssertTrue(try XCTUnwrap(store.error).contains("Homarr import"))
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), saved)
        let native = DashboardConfiguration(title: "Saved", cards: [.init(id: "x", type: "statistics", binding: .init(source: "homarr:x"), capability: "homarrImport")])
        XCTAssertEqual(try ConfigurationStore.preview(native.encoded(), policy: .release), native)
    }
}
