import XCTest
@testable import DashboardCore

final class ConfigurationTests: XCTestCase {
    func testRoundTripAndUnknownRenderer() throws {
        let config = DashboardConfiguration(version: 1, title: "Home", columns: 3, cards: [.init(id: "a", type: "future", binding: .init(source: "future"))])
        XCTAssertEqual(try DashboardConfiguration.decode(config.encoded()), config)
    }
    func testRejectInvalidAndOversizedConfiguration() throws {
        for config in [DashboardConfiguration(version: 2, title: "Home", columns: 2, cards: []), DashboardConfiguration(version: 1, title: "Home", columns: 5, cards: []), DashboardConfiguration(version: 1, title: "Home", columns: 2, cards: [.init(id: "a", type: "hosts", binding: .init(source: "beszel")), .init(id: "a", type: "hosts", binding: .init(source: "beszel"))])] {
            XCTAssertThrowsError(try config.validated())
        }
        XCTAssertThrowsError(try DashboardConfiguration.decode(Data(repeating: 32, count: 262145)))
    }
    @MainActor func testLastKnownGoodAndCanonicalPersistence() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = ConfigurationStore(defaults: defaults)
        let input = """
        {"version":1,"title":"My board","columns":1,"cards":[],"password":"must not persist"}
        """
        XCTAssertTrue(store.apply(Data(input.utf8)))
        let canonical = defaults.data(forKey: ConfigurationStore.storageKey)
        for rejected in ["{", "broken", #"{"version":2,"title":"Rejected","columns":1,"cards":[]}"#] {
            XCTAssertFalse(store.apply(Data(rejected.utf8)))
            XCTAssertEqual(store.error, ConfigurationError.invalid.localizedDescription)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), canonical)
            XCTAssertEqual(ConfigurationStore(defaults: defaults).configuration.title, "My board")
        }
        XCTAssertEqual(store.configuration.title, "My board")
        XCTAssertEqual(ConfigurationStore(defaults: defaults).configuration.title, "My board")
        XCTAssertFalse(String(data: defaults.data(forKey: ConfigurationStore.storageKey)!, encoding: .utf8)!.contains("password"))
    }
    func testStatisticSelectionLabelsAndMissingValues() throws {
        let card = DashboardConfiguration.Card(id: "s", type: "statistics", binding: .init(source: "demo:jellyfin", fieldKeys: ["missing", "sessions"], fieldLabels: ["sessions": "Playing now"]))
        let values = card.selectStatistics([.init(id: "sessions", label: "Sessions", value: .number(3), unit: "count")])
        XCTAssertEqual(values.map(\.id), ["missing", "sessions"])
        XCTAssertEqual(values[0].value, .missing)
        XCTAssertEqual(values[1].label, "Playing now")
        var config = DashboardConfiguration(title: "Home", cards: [card])
        config.cards[0].binding.fieldKeys = ["sessions", "sessions"]
        XCTAssertThrowsError(try config.validated())
        config.cards[0].binding.fieldKeys = ["other"]
        XCTAssertThrowsError(try config.validated())
    }
    @MainActor func testUnreadableSavedBoardWarnsWithoutOverwritingOriginal() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(ConfigurationStore(defaults: defaults, arguments: []).error)
        for text in ["not JSON", #"{"version":2,"title":"Future board","columns":2,"cards":[]}"#] {
            let original = Data(text.utf8)
            defaults.removeObject(forKey: ConfigurationStore.collectionStorageKey)
            defaults.removeObject(forKey: ConfigurationStore.activeLayoutStorageKey)
            defaults.set(original, forKey: ConfigurationStore.storageKey)
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(store.configuration, .standard)
            XCTAssertNotNil(store.error)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), original)
            XCTAssertFalse(store.apply(Data("invalid".utf8)))
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), original)
            XCTAssertTrue(store.apply(try DashboardConfiguration.standard.encoded()))
            XCTAssertNil(store.error)
            XCTAssertNil(ConfigurationStore(defaults: defaults, arguments: []).error)
        }
    }
    @MainActor func testCanonicalExpansionCannotReplaceRestorableBoard() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = ConfigurationStore(defaults: defaults)
        let fields = (0..<32).map { "field-\($0)-" + String(repeating: "x", count: 70) }
        let labels = Dictionary(uniqueKeysWithValues: fields.map { ($0, String(repeating: "y", count: 80)) })
        let cards = (0..<32).map { DashboardConfiguration.Card(id: "card-\($0)", type: "statistics", binding: .init(source: "test", fieldKeys: fields, fieldLabels: labels)) }
        let candidate = DashboardConfiguration(title: "Large", cards: cards)
        XCTAssertThrowsError(try candidate.encoded())
        let data = try JSONEncoder().encode(candidate)
        XCTAssertLessThan(data.count, DashboardConfiguration.maximumBytes)
        XCTAssertFalse(store.apply(data))
        XCTAssertEqual(store.error, ConfigurationError.tooLarge.localizedDescription)
        XCTAssertEqual(ConfigurationStore(defaults: defaults).configuration, .standard)
    }
    @MainActor func testPublicDownloadRejectsUnsafeURLWithoutReplacingSavedBoard() async throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults)
        let saved = DashboardConfiguration(title: "Keep this board", cards: [])
        XCTAssertTrue(store.apply(try saved.encoded()))
        await store.load(from: "http://example.invalid/config.json")
        XCTAssertFalse(store.loading)
        XCTAssertEqual(store.error, ConfigurationError.download.localizedDescription)
        XCTAssertEqual(store.configuration, saved)
        XCTAssertEqual(ConfigurationStore(defaults: defaults).configuration, saved)
    }
    func testUnfilteredStatisticsPreserveProviderOrderAndApplyLabelOverrides() throws {
        let card = DashboardConfiguration.Card(id: "all", type: "statistics", binding: .init(source: "fixture", fieldLabels: ["b": "Renamed"]))
        XCTAssertNoThrow(try DashboardConfiguration(title: "Board", cards: [card]).validated())
        let values = card.selectStatistics([.init(id: "b", label: "Second", value: .number(0), unit: "count"), .init(id: "a", label: "First", value: .missing, unit: "")])
        XCTAssertEqual(values.map(\.id), ["b", "a"])
        XCTAssertEqual(values.map(\.label), ["Renamed", "First"])
        XCTAssertEqual(values.map(\.value), [.number(0), .missing])
    }
    @MainActor func testPreviewCanBeDiscardedWithoutReplacingSavedBoard() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try DashboardConfiguration.standard.encoded()))
        let original = defaults.data(forKey: ConfigurationStore.storageKey)
        let candidate = try ConfigurationStore.preview(try DashboardConfiguration.showcase.encoded())
        XCTAssertEqual(candidate, .showcase)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), original)
        XCTAssertEqual(store.configuration, .standard)
        XCTAssertTrue(store.apply(try candidate.encoded()))
        XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).configuration, .showcase)
    }
    func testConfigURLPolicy() {
        XCTAssertNotNil(ConfigurationStore.allowedURL("https://example.com/config.json"))
        for url in ["http://example.com", "https://user:pass@example.com", "https://example.com?token=secret", "file:///tmp/test", "https://example.com/#secret"] {
            XCTAssertNil(ConfigurationStore.allowedURL(url))
        }
    }
    @MainActor func testSectionConservationAndLegacyStoragePreservation() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = Data(#"{"version":1,"title":"Legacy","columns":2,"cards":[{"id":"a","type":"future","binding":{"source":"future"},"compact":true},{"id":"b","type":"hosts","binding":{"source":"beszel"}}]}"#.utf8)
        defaults.set(original, forKey: ConfigurationStore.storageKey)
        let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        XCTAssertEqual(store.configuration.orderedSections.flatMap(\.cardIDs), ["a", "b"])
        XCTAssertEqual(store.configuration.cards[0].presentationDensity, .compact)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), original)
        var sectioned = store.configuration
        sectioned.sections = [.init(id: "second", title: "Second", cardIDs: ["b"]), .init(id: "first", title: "First", cardIDs: ["a"])]
        sectioned.cards[0].capability = "futureFeature"
        sectioned.cards[0].notice = "Retained source item"
        XCTAssertEqual(try DashboardConfiguration.decode(sectioned.encoded()), sectioned)
        XCTAssertTrue(store.apply(try sectioned.encoded()))
        let saved = defaults.data(forKey: ConfigurationStore.storageKey)
        let invalidSections: [[DashboardConfiguration.Section]] = [
            [], [.init(id: "s", title: "Missing", cardIDs: ["a"])],
            [.init(id: "s", title: "Duplicate", cardIDs: ["a", "a", "b"])],
            [.init(id: "s", title: "Unknown", cardIDs: ["a", "b", "c"])],
            [.init(id: "s", title: "One", cardIDs: ["a"]), .init(id: "s", title: "Two", cardIDs: ["b"])],
            [.init(id: "s", title: String(repeating: "x", count: 121), cardIDs: ["a", "b"])]
        ]
        for sections in invalidSections {
            var invalid = sectioned; invalid.sections = sections
            XCTAssertFalse(store.apply(try JSONEncoder().encode(invalid)))
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), saved)
        }
        XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: [], policy: .release).configuration, sectioned)
        var oversized = sectioned; oversized.cards[0].notice = String(repeating: "x", count: 501)
        XCTAssertThrowsError(try oversized.validated())
        oversized = sectioned; oversized.cards[0].capability = String(repeating: "x", count: 81)
        XCTAssertThrowsError(try oversized.validated())
    }

}
