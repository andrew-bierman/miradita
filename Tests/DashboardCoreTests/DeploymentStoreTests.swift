import XCTest
@testable import DashboardCore

final class DeploymentStoreTests: XCTestCase {
    @MainActor func testValidImportPersistsAndInvalidImportRetainsPriorGeneration() throws {
        let suite = "deployment-\(UUID().uuidString)", defaults: UserDefaults
        defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.configuration.sources.isEmpty)
        XCTAssertEqual(store.generation, 0)
        XCTAssertTrue(store.apply(try DeploymentConfiguration.sample.encoded()))
        XCTAssertEqual(store.generation, 1)
        XCTAssertFalse(store.apply(Data("private invalid response".utf8)))
        XCTAssertEqual(store.generation, 1)
        XCTAssertNotNil(store.error)
        XCTAssertFalse(store.error!.contains("private"))
        XCTAssertEqual(store.configuration.sources, DeploymentConfiguration.sample.sources)
        XCTAssertEqual(DeploymentStore(defaults: defaults, arguments: []).configuration.sources, store.configuration.sources)
        store.reset()
        XCTAssertEqual(store.generation, 2)
        XCTAssertNil(store.error)
        XCTAssertNil(defaults.data(forKey: DeploymentStore.storageKey))
        XCTAssertTrue(DeploymentStore(defaults: defaults, arguments: []).configuration.sources.isEmpty)
    }
    @MainActor func testMalformedSavedDataFallsBackAndCanonicalSaveDropsUnknownKeys() throws {
        let suite = "deployment-\(UUID().uuidString)", defaults: UserDefaults
        defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("invalid".utf8), forKey: DeploymentStore.storageKey)
        let store = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.configuration.sources.isEmpty)
        XCTAssertNotNil(store.error)
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), Data("invalid".utf8))
        XCTAssertTrue(store.apply(Data(#"{"version":1,"sources":[],"password":"not persisted"}"#.utf8)))
        let saved = try XCTUnwrap(defaults.data(forKey: DeploymentStore.storageKey))
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("password"))
    }
    @MainActor func testUnusableChartsAndAmbiguousFreshnessCannotReplaceSavedSources() throws {
        let suite = "deployment-validation-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeploymentStore(defaults: defaults, arguments: [])
        let original = try DeploymentConfiguration.sample.encoded()
        XCTAssertTrue(store.apply(original))
        let saved = defaults.data(forKey: DeploymentStore.storageKey)
        let chart = OperationalSource(id: "chart", title: "Capacity", presentation: .timeSeries,
            endpoint: URL(string: "https://example.invalid/status")!,
            fields: [.init(key: "used", label: "Used", kind: .number)], freshness: .init())
        var noFreshness = chart; noFreshness.freshness = nil
        var immediateExpiry = chart; immediateExpiry.staleAfter = 0
        var freshAuth = chart; freshAuth.freshness?.freshValue = "Credential required"
        var staleAuth = chart; staleAuth.freshness?.staleValue = "Credential required"
        var freshStale = chart; freshStale.freshness?.staleValue = "Fresh"
        for invalid in [noFreshness, immediateExpiry, freshAuth, staleAuth, freshStale] {
            let data = try JSONEncoder().encode(DeploymentConfiguration(sources: [invalid]))
            XCTAssertFalse(store.apply(data))
            XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), saved)
            XCTAssertEqual(store.generation, 1)
            XCTAssertEqual(store.configuration.sources, DeploymentConfiguration.sample.sources)
        }
        var custom = chart
        custom.freshness?.freshValue = "ready"
        custom.freshness?.staleValue = "old"
        custom.freshness?.authenticationValue = "locked"
        custom.freshness?.timestampKey = "sampled_at"
        XCTAssertTrue(store.apply(try DeploymentConfiguration(sources: [custom]).encoded()))
        XCTAssertEqual(DeploymentStore(defaults: defaults, arguments: []).configuration.sources, [custom])
        var instantaneousGauge = chart
        instantaneousGauge.presentation = .statistics
        instantaneousGauge.staleAfter = 0
        instantaneousGauge.freshness = nil
        XCTAssertNoThrow(try instantaneousGauge.validated())
    }
    @MainActor func testFutureSavedSourcesWarnAndRetainBytesUntilExplicitReset() throws {
        let suite = "deployment-future-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = Data(#"{"version":2,"sources":[]}"#.utf8)
        defaults.set(original, forKey: DeploymentStore.storageKey)
        let store = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.configuration.sources.isEmpty)
        XCTAssertNotNil(store.error)
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), original)
        XCTAssertFalse(store.apply(Data("invalid".utf8)))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), original)
        XCTAssertFalse(store.saveBoardURL("https://board.example.invalid/services"))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), original)
        store.reset()
        XCTAssertNil(store.error)
        XCTAssertNil(defaults.data(forKey: DeploymentStore.storageKey))
    }
    @MainActor func testBoardURLChangePreservesSourcesAndInvalidEditPreservesSavedBytes() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try DeploymentConfiguration.sample.encoded()))
        XCTAssertTrue(store.saveBoardURL("https://board.example.invalid/api/services"))
        XCTAssertEqual(store.configuration.sources, DeploymentConfiguration.sample.sources)
        XCTAssertEqual(store.configuration.boardURL?.absoluteString, "https://board.example.invalid/api/services")
        let saved = defaults.data(forKey: DeploymentStore.storageKey)
        let generation = store.generation
        XCTAssertFalse(store.saveBoardURL("https://user:secret@example.invalid"))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), saved)
        XCTAssertEqual(store.generation, generation)
        XCTAssertFalse(store.error?.contains("secret") ?? true)
        XCTAssertTrue(store.saveBoardURL(""))
        XCTAssertNil(store.configuration.boardURL)
        XCTAssertEqual(store.configuration.sources, DeploymentConfiguration.sample.sources)
    }
    #if DEBUG
    @MainActor func testDebugLaunchImportAndMissingArgument() throws {
        let suite = "deployment-\(UUID().uuidString)", defaults: UserDefaults
        defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let json = String(decoding: try DeploymentConfiguration.sample.encoded(), as: UTF8.self)
        let store = DeploymentStore(defaults: defaults, arguments: ["app", "--deployment-json", json])
        XCTAssertEqual(store.configuration.sources, DeploymentConfiguration.sample.sources)
        XCTAssertEqual(store.generation, 1)
        XCTAssertNil(store.error)
        let missing = DeploymentStore(defaults: defaults, arguments: ["app", "--deployment-json"])
        XCTAssertNotNil(missing.error)
        XCTAssertEqual(missing.configuration.sources, store.configuration.sources)
    }
    #endif
}
