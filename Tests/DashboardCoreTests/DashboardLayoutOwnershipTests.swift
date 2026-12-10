import Foundation
import XCTest
@testable import DashboardCore

final class DashboardLayoutOwnershipTests: XCTestCase {
    func testNativeSectionAndTitleEditsRecordOverridesWithoutChangingSourceInventory() throws {
        let connection = try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/board")!)
        let first = DashboardConfiguration.Card(id: "a", type: "statistics", binding: .init(source: "queue"))
        let second = DashboardConfiguration.Card(id: "b", type: "future", binding: .init(source: "unknown", fieldKeys: ["retained"]), notice: "Unsupported saved provider")
        let baseline = SourceLayoutBaseline(connection: connection, cards: [
            .init(id: "wire-a", identity: .binding("queue"), card: first),
            .init(id: "wire-b", identity: .binding("unknown"), card: second)
        ], sections: [.init(id: "wire-left", identity: .upstream("left"), title: "Left", cardIDs: ["wire-a"]),
                      .init(id: "wire-right", identity: .upstream("right"), title: "Right", cardIDs: ["wire-b"])])
        let original = DashboardConfiguration(title: "Source title", cards: [first, second], sections: [
            .init(id: "left", title: "Left", cardIDs: ["a"]), .init(id: "right", title: "Right", cardIDs: ["b"])
        ])
        let ownership = DashboardLayoutOwnership(baseline: baseline, cardMappings: ["wire-a": "a", "wire-b": "b"], sectionMappings: ["wire-left": "left", "wire-right": "right"])
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertTrue(draft.setTitle("Personal title"))
        XCTAssertTrue(draft.renameSection(sectionID: "right", title: "My section"))
        XCTAssertTrue(draft.removeSection(sectionID: "left", destinationSectionID: "right"))
        let owned = try draft.ownedLayout(ownership: ownership)
        XCTAssertEqual(owned.ownership.baseline, baseline)
        XCTAssertEqual(owned.ownership.cardMappings, ["wire-a": "a", "wire-b": "b"])
        XCTAssertEqual(owned.ownership.sectionMappings, ["wire-right": "right"])
        XCTAssertEqual(owned.ownership.overrides.title, .set("Personal title"))
        XCTAssertEqual(owned.ownership.overrides.sectionTitles, ["right": "My section"])
        XCTAssertEqual(owned.ownership.overrides.sectionOrder, ["right"])
        XCTAssertEqual(owned.ownership.overrides.cards["a"]?.placement, .init(sectionID: "right", afterCardID: "b"))
        XCTAssertEqual(owned.configuration.cards, [first, second])
        XCTAssertEqual(try DashboardLayoutOwnership.decode(owned.ownership.encoded()), owned.ownership)
        XCTAssertEqual(draft.original, original)
    }

    func testNativeMigrationPreservesRichConfigurationWithoutInventingBaseline() throws {
        let original = DashboardConfiguration(title: "Everyday", columns: 3, cards: [
            .init(id: "chart", type: "hostChart", title: "My RAM", binding: .init(source: "beszel", hostId: "host", fieldKeys: ["memory"], fieldLabels: ["memory": "RAM"]), density: .detailed, chart: .init(seriesID: "memory", style: .area), size: .large)
        ], sections: [.init(id: "mine", title: "Personal", cardIDs: ["chart"])], visualDensity: .comfortable, screenPaging: true, appearance: .init(background: .slate, accent: .teal))
        let bytes = try original.encoded()
        let migrated = try DashboardLayoutOwnership.migrateNative(original)
        XCTAssertEqual(migrated.configuration, original)
        XCTAssertEqual(try migrated.configuration.encoded(), bytes)
        XCTAssertNil(migrated.ownership.baseline)
        XCTAssertTrue(migrated.ownership.cardMappings.isEmpty)
        XCTAssertEqual(try DashboardLayoutOwnership.decode(migrated.ownership.encoded()), migrated.ownership)
    }

    func testNativeTransportRebindDetachesImportedRecoveryWithoutLosingFieldChoices() throws {
        let connection = try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/board")!)
        let card = DashboardConfiguration.Card(id: "native", type: "statistics", title: "Mine", binding: .init(source: "queue", fieldKeys: ["waiting"], fieldLabels: ["waiting": "My queue"]), size: .large)
        let source = SourceLayoutBaseline(connection: connection, cards: [.init(id: "old", identity: .binding("queue"), card: card)])
        let original = DashboardConfiguration(title: "Mine", cards: [card])
        let ownership = DashboardLayoutOwnership(baseline: source, cardMappings: ["old": "native"])
        var edited = original
        edited.cards[0].binding.source = "second-configured-queue"
        let result = try ownership.recordingNativeChanges(from: original, to: edited)
        XCTAssertTrue(result.cardMappings.isEmpty, "A native transport rebind must no longer auto-recover the old imported source")
        XCTAssertTrue(result.missingSourceCards.isEmpty)
        XCTAssertEqual(result.baseline, source)
        XCTAssertEqual(edited.cards[0].binding.fieldKeys, ["waiting"])
        XCTAssertEqual(edited.cards[0].binding.fieldLabels, ["waiting": "My queue"])
    }

    func testMissingRecoveryDispositionIsBackwardCompatibleAndRejectsUnknownValues() throws {
        let connection = try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/board")!)
        let card = SourceLayoutBaseline.Card(id: "source", identity: .binding("queue"), card: .init(id: "source", type: "statistics", binding: .init(source: "queue")))
        let missing = DashboardLayoutOwnership.MissingSource(connection: connection, card: card, recoveryDisposition: .nativePresentationOnly)
        let ownership = DashboardLayoutOwnership(baseline: .init(connection: connection, cards: []), missingSourceCards: ["copy": missing])
        XCTAssertEqual(try DashboardLayoutOwnership.decode(ownership.encoded()), ownership)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: ownership.encoded()) as? [String: Any])
        var descriptors = try XCTUnwrap(json["missingSourceCards"] as? [String: [String: Any]])
        descriptors["copy"]?.removeValue(forKey: "recoveryDisposition")
        json["missingSourceCards"] = descriptors
        let legacy = try DashboardLayoutOwnership.decode(JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(legacy.missingSourceCards["copy"]?.recoveryDisposition, .sourceRecoverable)
        descriptors["copy"]?["recoveryDisposition"] = "guessByName"
        json["missingSourceCards"] = descriptors
        XCTAssertThrowsError(try DashboardLayoutOwnership.decode(JSONSerialization.data(withJSONObject: json)))
        XCTAssertEqual(ownership.missingSourceCards["copy"]?.recoveryDisposition, .nativePresentationOnly)
    }

    func testFieldOnlyEditAndRejectedRebindPreserveOriginalSourceOwnership() throws {
        let connection = try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/board")!)
        let card = DashboardConfiguration.Card(id: "native", type: "statistics", binding: .init(source: "queue"))
        let source = SourceLayoutBaseline(connection: connection, cards: [.init(id: "old", identity: .binding("queue"), card: card)])
        let ownership = DashboardLayoutOwnership(baseline: source, cardMappings: ["old": "native"])
        var draft = DashboardLayoutDraft(configuration: .init(title: "Mine", cards: [card]))
        var edited = card
        edited.binding.fieldKeys = ["waiting"]
        edited.binding.fieldLabels = ["waiting": "My waiting"]
        XCTAssertTrue(draft.updateCard(edited))
        let before = try draft.ownedLayout(ownership: ownership)
        XCTAssertEqual(before.ownership.cardMappings, ["old": "native"], "Field presentation is not a transport rebind")
        edited.binding.source = "second-configured-queue"
        edited.title = String(repeating: "x", count: 121)
        XCTAssertFalse(draft.updateCard(edited))
        XCTAssertEqual(try draft.ownedLayout(ownership: ownership), before, "A rejected value cannot detach its original mapping")
        edited.title = nil
        edited.binding.source = "queue"
        edited.binding.hostId = "second-host"
        XCTAssertTrue(draft.updateCard(edited))
        let rebound = try draft.ownedLayout(ownership: ownership)
        XCTAssertTrue(rebound.ownership.cardMappings.isEmpty, "Host identity is part of transport rebinding")
        XCTAssertEqual(rebound.configuration.cards[0].binding.fieldKeys, ["waiting"])
    }

    func testClearingOptionalValueIsNotInheritance() throws {
        let inherited = NativeLayoutOverrides.Card()
        var cleared = inherited
        cleared.title = .set(nil)
        cleared.chart = .set(nil)
        XCTAssertNotEqual(cleared, inherited)
        XCTAssertTrue(cleared.isCustomized)
        XCTAssertEqual(try JSONDecoder().decode(NativeLayoutOverrides.Card.self, from: JSONEncoder().encode(cleared)), cleared)
        var boardOnly = NativeLayoutOverrides()
        boardOnly.columns = .set(4)
        XCTAssertTrue(boardOnly.cards.isEmpty, "A board column change does not customize every source card")
    }

    func testOwnershipRejectsDuplicateNativeMappingUnknownVersionAndOversize() throws {
        let connection = try SourceLayoutConnection(provider: "provider", boardURL: URL(string: "https://example.invalid/api/services")!)
        let baseline = SourceLayoutBaseline(connection: connection, cards: [
            .init(id: "one", identity: .binding("first"), card: .init(id: "one", type: "statistics", binding: .init(source: "one"))),
            .init(id: "two", identity: .binding("second"), card: .init(id: "two", type: "statistics", binding: .init(source: "two")))
        ])
        var ownership = DashboardLayoutOwnership(baseline: baseline, cardMappings: ["one": "native", "two": "native"])
        XCTAssertThrowsError(try ownership.encoded())
        ownership.cardMappings = ["one": "native-one", "two": "native-two"]
        XCTAssertNoThrow(try ownership.encoded())
        ownership.version = 99
        XCTAssertThrowsError(try ownership.encoded())
        ownership.version = 1
        ownership.baseline?.unsupported = [String(repeating: "x", count: 300_000)]
        XCTAssertThrowsError(try ownership.encoded())
    }
}
