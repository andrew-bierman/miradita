import Foundation
import XCTest
@testable import DashboardCore

final class DashboardLayoutDraftTests: XCTestCase {
    func testSectionChoiceLabelsUseActualCardContextAndStableFallbackWithoutChangingNames() throws {
        let cards: [DashboardConfiguration.Card] = [
            .init(id: "a", type: "statistics", title: "Queue", binding: .init(source: "source-a")),
            .init(id: "b", type: "health", title: "Gateway", binding: .init(source: "source-b")),
            .init(id: "c", type: "list", title: "Workers", binding: .init(source: "source-c"))]
        let sections: [DashboardConfiguration.Section] = [
            .init(id: "primary", title: "Primary", cardIDs: []),
            .init(id: "work-a", title: "Work", cardIDs: ["a", "c"]),
            .init(id: "work-b", title: "Work", cardIDs: ["b"]),
            .init(id: "empty-a", title: "Work", cardIDs: []),
            .init(id: "empty-b", title: "Work", cardIDs: [])]
        let configuration = try DashboardConfiguration(title: "Labels", cards: cards, sections: sections).validated()
        let before = try configuration.encoded()
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(configuration.sectionChoiceLabel(sections[0], locale: locale), "Primary")
        XCTAssertEqual(configuration.sectionChoiceLabel(sections[1], locale: locale), "Work • Queue, Workers")
        XCTAssertEqual(configuration.sectionChoiceLabel(sections[2], locale: locale), "Work • Gateway")
        XCTAssertEqual(configuration.sectionChoiceLabel(sections[3], locale: locale), "Work • Empty section • empty-a")
        XCTAssertEqual(configuration.sectionChoiceLabel(sections[4], locale: locale), "Work • Empty section • empty-b")
        XCTAssertEqual(try configuration.encoded(), before, "Readable labels do not rename or rewrite valid duplicate sections")
    }

    func testSectionChoiceLabelsUseStableIdentityWhenPopulatedContextsAreIndistinguishable() throws {
        let first = DashboardConfiguration.Card(id: "a", type: "statistics", title: "Queue", binding: .init(source: "one"))
        let second = DashboardConfiguration.Card(id: "b", type: "statistics", title: "Queue", binding: .init(source: "two"))
        let sections: [DashboardConfiguration.Section] = [
            .init(id: "left", title: "Work", cardIDs: ["a"]), .init(id: "right", title: "Work", cardIDs: ["b"])]
        let configuration = try DashboardConfiguration(title: "Labels", cards: [first, second], sections: sections).validated()
        XCTAssertEqual(configuration.sectionChoiceLabel(sections[0]), "Work • Queue • left")
        XCTAssertEqual(configuration.sectionChoiceLabel(sections[1]), "Work • Queue • right")
    }

    func testPopulatedSectionRemovalRequiresDestinationAndRetainsEveryCard() throws {
        let original = try board()
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertFalse(draft.removeSection(sectionID: "first", destinationSectionID: nil))
        XCTAssertEqual(draft.current, original)
        draft = DashboardLayoutDraft(configuration: original)
        XCTAssertTrue(draft.removeSection(sectionID: "first", destinationSectionID: "second"))
        XCTAssertEqual(draft.current.sections?.map(\.id), ["second"])
        XCTAssertEqual(draft.current.sections?.first?.cardIDs, ["c", "a", "b"])
        XCTAssertEqual(draft.current.cards, original.cards)
        XCTAssertEqual(draft.current.importEvidence, original.importEvidence)
        XCTAssertEqual(draft.original, original)
    }

    func testSectionCreateRenameReorderAndCardMovePreserveStableIDsAndUnknownData() throws {
        let original = try board(sectioned: false)
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertTrue(draft.addSection(id: "new-first", title: "First"))
        XCTAssertEqual(draft.current.sections?.first?.cardIDs, ["a", "b", "c"])
        XCTAssertTrue(draft.addSection(id: "new-second", title: "Second"))
        XCTAssertTrue(draft.renameSection(sectionID: "new-second", title: "My services"))
        XCTAssertTrue(draft.moveSection(sectionID: "new-second", by: -1))
        XCTAssertTrue(draft.updateCard(original.cards[0], sectionID: "new-second"))
        XCTAssertTrue(draft.setTitle("My living room"))
        XCTAssertEqual(draft.current.sections?.map(\.id), ["new-second", "new-first"])
        XCTAssertEqual(draft.current.sections?.map(\.title), ["My services", "First"])
        XCTAssertEqual(draft.current.sections?.map(\.cardIDs), [["a"], ["b", "c"]])
        XCTAssertEqual(draft.current.cards, original.cards)
        XCTAssertEqual(draft.current.importEvidence, original.importEvidence)
        XCTAssertEqual(draft.original, original)
        XCTAssertNoThrow(try draft.current.validated())
    }

    func testFinalSectionRemovalExplicitlyUngroupsInVisibleOrderAndEmptyRemovalIsSafe() throws {
        var draft = DashboardLayoutDraft(configuration: try board())
        XCTAssertTrue(draft.addSection(id: "empty", title: "Empty"))
        XCTAssertFalse(draft.removeSection(sectionID: "empty", destinationSectionID: "absent"))
        XCTAssertTrue(draft.removeSection(sectionID: "empty", destinationSectionID: nil))
        XCTAssertTrue(draft.removeSection(sectionID: "first", destinationSectionID: "second"))
        let before = draft.current
        XCTAssertFalse(draft.removeSection(sectionID: "second", destinationSectionID: "second"))
        XCTAssertEqual(draft.current, before)
        XCTAssertTrue(draft.removeSection(sectionID: "second", destinationSectionID: nil))
        XCTAssertNil(draft.current.sections)
        XCTAssertEqual(draft.current.cards.map(\.id), ["c", "a", "b"])
        XCTAssertEqual(Set(draft.current.cards.map(\.id)), ["a", "b", "c"])
        XCTAssertEqual(draft.current.cards.first { $0.id == "a" }, draft.original.cards[0])
        XCTAssertEqual(draft.current.importEvidence, draft.original.importEvidence)
        var empty = DashboardLayoutDraft(configuration: .init(title: "Empty", cards: [], sections: []))
        XCTAssertTrue(empty.addSection(id: "only", title: "Only"))
        XCTAssertTrue(empty.removeSection(sectionID: "only", destinationSectionID: nil))
        XCTAssertNil(empty.current.sections)
        XCTAssertEqual(empty.current.cards, [])
    }

    func testInvalidSectionAndTitleMutationsAreAtomicAndCannotInterruptMove() throws {
        var draft = DashboardLayoutDraft(configuration: try board())
        let before = draft.current
        XCTAssertFalse(draft.setTitle("  "))
        XCTAssertFalse(draft.setTitle(String(repeating: "x", count: 121)))
        XCTAssertFalse(draft.addSection(id: "first", title: "Duplicate"))
        XCTAssertFalse(draft.addSection(id: "", title: "Invalid"))
        XCTAssertFalse(draft.addSection(id: String(repeating: "x", count: 81), title: "Invalid"))
        XCTAssertFalse(draft.addSection(id: "new", title: ""))
        XCTAssertFalse(draft.renameSection(sectionID: "first", title: String(repeating: "x", count: 121)))
        XCTAssertFalse(draft.renameSection(sectionID: "absent", title: "Title"))
        XCTAssertFalse(draft.moveSection(sectionID: "first", by: -1))
        XCTAssertFalse(draft.moveSection(sectionID: "second", by: 1))
        XCTAssertFalse(draft.moveSection(sectionID: "first", by: Int.max))
        XCTAssertFalse(draft.removeSection(sectionID: "absent", destinationSectionID: nil))
        XCTAssertFalse(draft.removeSection(sectionID: "first", destinationSectionID: "first"))
        XCTAssertEqual(draft.current, before)
        XCTAssertTrue(draft.beginMove(cardID: "a"))
        XCTAssertFalse(draft.setTitle("Changed"))
        XCTAssertFalse(draft.addSection(id: "new", title: "New"))
        XCTAssertFalse(draft.renameSection(sectionID: "first", title: "Changed"))
        XCTAssertFalse(draft.moveSection(sectionID: "first", by: 1))
        XCTAssertFalse(draft.removeSection(sectionID: "first", destinationSectionID: "second"))
        XCTAssertEqual(draft.current, before)
        XCTAssertTrue(draft.cancelMove())
        let sections = (0..<32).map { DashboardConfiguration.Section(id: "s\($0)", title: "Section", cardIDs: []) }
        var full = DashboardLayoutDraft(configuration: .init(title: "Full", cards: [], sections: sections))
        XCTAssertFalse(full.addSection(id: "overflow", title: "Overflow"))
        XCTAssertEqual(full.current.sections?.count, 32)
    }

    @MainActor func testSectionAndTitleCancelSaveReloadPreserveBytesAndSavedLayoutName() throws {
        let suite = "U5Sections-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try board().encoded()))
        let layoutID = store.activeLayoutID
        let layoutName = store.layouts.first?.name
        let keys = [ConfigurationStore.storageKey, ConfigurationStore.collectionStorageKey, ConfigurationStore.activeLayoutStorageKey, ConfigurationStore.legacyBackupStorageKey]
        let before = defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary
        var cancelled = DashboardLayoutDraft(configuration: store.configuration)
        XCTAssertTrue(cancelled.removeSection(sectionID: "first", destinationSectionID: "second"))
        XCTAssertTrue(cancelled.setTitle("Cancelled title"))
        XCTAssertEqual(defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary, before)
        XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).configuration, cancelled.original)
        var saved = DashboardLayoutDraft(configuration: store.configuration)
        XCTAssertTrue(saved.removeSection(sectionID: "first", destinationSectionID: "second"))
        XCTAssertTrue(saved.renameSection(sectionID: "second", title: "Kept section"))
        XCTAssertTrue(saved.setTitle("Personal dashboard"))
        XCTAssertTrue(store.apply(try saved.current.encoded(), expectedLayoutID: layoutID))
        let restored = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(restored.configuration, saved.current)
        XCTAssertEqual(restored.layouts.first?.name, layoutName)
        XCTAssertTrue(restored.renameLayout(id: layoutID, name: "Saved name"))
        XCTAssertEqual(restored.configuration.title, "Personal dashboard")
        XCTAssertEqual(restored.configuration.cards, saved.original.cards)
        XCTAssertEqual(restored.configuration.importEvidence, saved.original.importEvidence)
        XCTAssertEqual(restored.configuration.sections?.first?.cardIDs, ["c", "a", "b"])
    }

    private func board(sectioned: Bool = true) throws -> DashboardConfiguration {
        let preview = try OperationalClient.decodeConfiguredBoardPreview(
            Data(#"[{"name":"Original","services":[],"unknown":{"nested":[0,null,false]}}]"#.utf8), deployment: .empty)
        return DashboardConfiguration(title: "Personal", cards: [
            .init(id: "a", type: "future", binding: .init(source: "future:source", fieldKeys: ["unfamiliar"]), notice: "Retained unknown provider"),
            .init(id: "b", type: "hosts", binding: .init(source: "beszel", hostId: "fixture-host")),
            .init(id: "c", type: "list", binding: .init(source: "demo:services"))
        ], sections: sectioned ? [.init(id: "first", title: "First", cardIDs: ["a", "b"]), .init(id: "second", title: "Second", cardIDs: ["c"])] : nil,
            importEvidence: preview.configuration.importEvidence)
    }

    func testNativeCardUpdateRejectsIncompatibleFamilyWithoutChangingSavedUnknownType() throws {
        let original = try board()
        var draft = DashboardLayoutDraft(configuration: original)
        var changed = original.cards[0]
        changed.type = "statistics"
        changed.binding.source = "configured-statistics"
        XCTAssertFalse(draft.updateCard(changed))
        XCTAssertEqual(draft.current, original)
        var renamed = original.cards[0]
        renamed.title = "My preserved provider"
        XCTAssertTrue(draft.updateCard(renamed))
        XCTAssertEqual(draft.current.cards[0].type, "future")
        XCTAssertEqual(draft.current.cards[0].binding, original.cards[0].binding)
    }

    func testAddUpdateDuplicateAndRemovePreserveRichCardAndAtomicSectionReferences() throws {
        let original = try board()
        var draft = DashboardLayoutDraft(configuration: original)
        let card = DashboardConfiguration.Card(id: "added", type: "statistics", title: "Queue", binding: .init(source: "configured-queue", fieldKeys: ["waiting"], fieldLabels: ["waiting": "Mine"]), density: .detailed, size: .large)
        XCTAssertTrue(draft.addCard(card, sectionID: "second"))
        var renamed = card
        renamed.title = nil
        XCTAssertTrue(draft.updateCard(renamed, sectionID: "first"))
        let copyID = UUID().uuidString
        XCTAssertTrue(draft.duplicateCard(cardID: "added", newID: copyID, sectionID: "second"))
        var expected = renamed; expected.id = copyID
        XCTAssertEqual(draft.current.cards.last, expected)
        XCTAssertEqual(draft.current.sections?.map(\.cardIDs), [["a", "b", "added"], ["c", copyID]])
        XCTAssertTrue(draft.removeCard(cardID: "added"))
        XCTAssertEqual(draft.current.sections?.map(\.cardIDs), [["a", "b"], ["c", copyID]])
        XCTAssertEqual(draft.current.importEvidence, original.importEvidence)
        XCTAssertEqual(draft.current.cards.first, original.cards.first, "Unknown saved card configuration survives native operations")
        XCTAssertEqual(draft.original, original, "Parent cancellation uses the unchanged original")
        XCTAssertNoThrow(try draft.current.validated())
    }

    func testRejectedCardMutationsLeaveWholeDraftUnchangedIncludingMovingState() throws {
        var draft = DashboardLayoutDraft(configuration: try board())
        let before = draft.current
        let card = DashboardConfiguration.Card(id: "added", type: "statistics", binding: .init(source: "configured"))
        XCTAssertFalse(draft.addCard(card, sectionID: "absent"))
        XCTAssertFalse(draft.addCard(before.cards[0]))
        XCTAssertFalse(draft.duplicateCard(cardID: "absent", newID: "copy"))
        XCTAssertFalse(draft.duplicateCard(cardID: "a", newID: "b"))
        XCTAssertFalse(draft.removeCard(cardID: "absent"))
        var invalid = before.cards[0]; invalid.title = String(repeating: "x", count: 121)
        XCTAssertFalse(draft.updateCard(invalid, sectionID: "second"))
        XCTAssertFalse(draft.updateCard(before.cards[0], sectionID: "absent"))
        XCTAssertEqual(draft.current, before)
        XCTAssertTrue(draft.beginMove(cardID: "a"))
        XCTAssertFalse(draft.addCard(card))
        XCTAssertFalse(draft.removeCard(cardID: "a"))
        XCTAssertFalse(draft.updateCard(before.cards[0]))
        XCTAssertFalse(draft.duplicateCard(cardID: "a", newID: "copy"))
        XCTAssertEqual(draft.selectedCardID, "a")
        XCTAssertEqual(draft.current, before)
        XCTAssertTrue(draft.cancelMove())
    }

    func testThirtyThirdNativeCardRejectsWithoutChangingMembershipThenLastRemovalAllowsEmptyBoard() throws {
        let cards = (0..<32).map { DashboardConfiguration.Card(id: "card-\($0)", type: "statistics", binding: .init(source: "configured")) }
        let original = DashboardConfiguration(title: "Mine", cards: cards, sections: [.init(id: "all", title: "All", cardIDs: cards.map(\.id))])
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertFalse(draft.duplicateCard(cardID: "card-0", newID: "copy"))
        XCTAssertFalse(draft.addCard(.init(id: "added", type: "statistics", binding: .init(source: "configured"))))
        XCTAssertEqual(draft.current, original)
        for card in cards { XCTAssertTrue(draft.removeCard(cardID: card.id)) }
        XCTAssertTrue(draft.current.cards.isEmpty)
        XCTAssertEqual(draft.current.sections?.first?.cardIDs, [])
        XCTAssertTrue(draft.addCard(.init(id: "fresh", type: "statistics", binding: .init(source: "configured"))))
        XCTAssertEqual(draft.current.sections?.first?.cardIDs, ["fresh"])
        var flat = DashboardLayoutDraft(configuration: .init(title: "Empty", cards: []))
        XCTAssertFalse(flat.addCard(.init(id: "fresh", type: "statistics", binding: .init(source: "configured")), sectionID: "absent"))
        XCTAssertTrue(flat.addCard(.init(id: "fresh", type: "statistics", binding: .init(source: "configured"))))
        XCTAssertTrue(flat.removeCard(cardID: "fresh"))
        XCTAssertNil(flat.current.sections)
        XCTAssertNoThrow(try flat.current.validated())
    }

    func testFirstAddToExplicitEmptySectionsCreatesValidUngroupedBoard() throws {
        let original = DashboardConfiguration(title: "Empty", cards: [], sections: [])
        XCTAssertNoThrow(try original.validated())
        var draft = DashboardLayoutDraft(configuration: original)
        let card = DashboardConfiguration.Card(id: "fresh", type: "statistics", binding: .init(source: "configured"))
        XCTAssertFalse(draft.addCard(card, sectionID: "absent"))
        XCTAssertEqual(draft.current, original)
        XCTAssertTrue(draft.addCard(card))
        XCTAssertEqual(draft.current.cards, [card])
        XCTAssertNil(draft.current.sections)
        XCTAssertNoThrow(try draft.current.validated())
    }

    func testRenameAndDuplicateRetainUnsupportedAndChartConfiguration() throws {
        var draft = DashboardLayoutDraft(configuration: try board(sectioned: false))
        var unknown = draft.current.cards[0]
        unknown.title = "Personal unavailable widget"
        unknown.capability = "future-capability"
        XCTAssertTrue(draft.updateCard(unknown))
        XCTAssertTrue(draft.duplicateCard(cardID: unknown.id, newID: "unknown-copy"))
        var expectedUnknown = unknown; expectedUnknown.id = "unknown-copy"
        XCTAssertEqual(draft.current.cards.last, expectedUnknown)
        let chart = DashboardConfiguration.Card(id: "chart", type: "hostChart", title: "My memory", binding: .init(source: "beszel", hostId: "configured-host", fieldKeys: ["memory"], fieldLabels: ["memory": "My RAM"]), density: .detailed, chart: .init(seriesID: "memory", style: .area), size: .large)
        XCTAssertTrue(draft.addCard(chart))
        XCTAssertTrue(draft.duplicateCard(cardID: "chart", newID: "chart-copy"))
        var expectedChart = chart; expectedChart.id = "chart-copy"
        XCTAssertEqual(draft.current.cards.last, expectedChart)
        XCTAssertEqual(draft.current.importEvidence, draft.original.importEvidence)
    }

    func testMoveStaysInSectionAndDropPreservesCardsAndEvidence() throws {
        let original = try board()
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertTrue(draft.beginMove(cardID: "a"))
        XCTAssertFalse(draft.beginMove(cardID: "c"))
        XCTAssertFalse(draft.moveSelected(by: -1))
        XCTAssertTrue(draft.moveSelected(by: 1))
        XCTAssertFalse(draft.moveSelected(by: 1), "Cannot cross section boundary")
        XCTAssertEqual(draft.current.sections?.map(\.cardIDs), [["b", "a"], ["c"]])
        XCTAssertEqual(draft.current.cards, original.cards)
        XCTAssertEqual(draft.current.importEvidence, original.importEvidence)
        XCTAssertTrue(draft.drop())
        XCTAssertNil(draft.selectedCardID)
        XCTAssertTrue(draft.hasChanges)
        XCTAssertEqual(draft.original, original)
    }

    func testCancelMoveRestoresPreMoveDraftButKeepsEarlierEdits() throws {
        var draft = DashboardLayoutDraft(configuration: try board(sectioned: false))
        XCTAssertTrue(draft.setSize(.large, cardID: "b"))
        let beforeMove = draft.current
        XCTAssertTrue(draft.beginMove(cardID: "b"))
        XCTAssertTrue(draft.moveSelected(by: -1))
        XCTAssertEqual(draft.current.cards.map(\.id), ["b", "a", "c"])
        XCTAssertFalse(draft.setSize(.small, cardID: "b"))
        XCTAssertFalse(draft.setColumns(4))
        XCTAssertTrue(draft.cancelMove())
        XCTAssertEqual(draft.current, beforeMove)
        XCTAssertNil(draft.current.sections, "Do not materialize synthetic sections in legacy layouts")
        XCTAssertFalse(draft.cancelMove())
    }

    func testInvalidActionsDoNotMutateDraft() throws {
        let original = try board()
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertFalse(draft.beginMove(cardID: "missing"))
        XCTAssertFalse(draft.setSize(.small, cardID: "missing"))
        XCTAssertFalse(draft.setDensity(.compact, cardID: "missing"))
        XCTAssertFalse(draft.setColumns(0))
        XCTAssertFalse(draft.setColumns(5))
        XCTAssertFalse(draft.drop())
        XCTAssertFalse(draft.moveSelected(by: 1))
        XCTAssertTrue(draft.beginMove(cardID: "a"))
        XCTAssertFalse(draft.moveSelected(by: Int.max))
        XCTAssertTrue(draft.cancelMove())
        XCTAssertEqual(draft.current, original)
        XCTAssertFalse(draft.hasChanges)
    }

    @MainActor func testDraftIsIsolatedUntilSaveAndRestoresSizeDensityOrderAndEvidence() throws {
        let suite = "DashboardLayoutDraftTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try board().encoded()))
        let original = store.configuration
        let saved = defaults.data(forKey: ConfigurationStore.storageKey)
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertTrue(draft.setSize(.medium, cardID: "a"))
        XCTAssertTrue(draft.setDensity(.compact, cardID: "a"))
        XCTAssertTrue(draft.setColumns(4))
        XCTAssertTrue(draft.beginMove(cardID: "a"))
        XCTAssertTrue(draft.moveSelected(by: 1))
        XCTAssertTrue(draft.drop())
        XCTAssertEqual(store.configuration, original)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), saved)
        XCTAssertTrue(store.apply(try draft.current.encoded()))
        let restored = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(restored.configuration, draft.current)
        XCTAssertEqual(restored.configuration.importEvidence, original.importEvidence)
        XCTAssertEqual(restored.configuration.cards[0].binding, original.cards[0].binding)
        XCTAssertEqual(restored.configuration.sections?[0].cardIDs, ["b", "a"])
        XCTAssertNotEqual(draft.original, restored.configuration, "Owner can detect a changed store before Save")
    }
    func testUpsertPreservesMembershipAndRejectsInvalidCardAtomically() throws {
        let original = try board()
        var draft = DashboardLayoutDraft(configuration: original)
        var edited = original.cards[1]
        edited.title = "Updated computer"
        XCTAssertTrue(draft.upsertCard(edited))
        XCTAssertEqual(draft.current.cards.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(draft.current.sections, original.sections)
        let added = DashboardConfiguration.Card(id: "new", type: "future", binding: .init(source: "future:new"))
        XCTAssertTrue(draft.upsertCard(added))
        XCTAssertEqual(draft.current.sections?.map(\.cardIDs), [["a", "b", "new"], ["c"]])
        XCTAssertEqual(draft.current.cards.last, added)
        XCTAssertEqual(draft.current.cards[0].binding, original.cards[0].binding)
        XCTAssertEqual(draft.current.importEvidence, original.importEvidence)
        let beforeInvalid = draft.current
        var invalid = added
        invalid.id = "invalid"
        invalid.capability = String(repeating: "x", count: 81)
        XCTAssertFalse(draft.upsertCard(invalid))
        XCTAssertEqual(draft.current, beforeInvalid)
        XCTAssertTrue(draft.beginMove(cardID: "a"))
        XCTAssertFalse(draft.upsertCard(edited))
        XCTAssertTrue(draft.cancelMove())
        XCTAssertEqual(draft.original, original)
    }

    func testUpsertAtCardLimitAndEmptySectionsDoesNotPartiallyAppend() throws {
        let cards = (0..<32).map { DashboardConfiguration.Card(id: "c-\($0)", type: "future", binding: .init(source: "future:source")) }
        let original = DashboardConfiguration(title: "Full", cards: cards,
            sections: [.init(id: "all", title: "All", cardIDs: cards.map(\.id))])
        var draft = DashboardLayoutDraft(configuration: original)
        let added = DashboardConfiguration.Card(id: "extra", type: "future", binding: .init(source: "future:source"))
        XCTAssertFalse(draft.upsertCard(added))
        XCTAssertEqual(draft.current, original)
        var replacement = cards[0]
        replacement.title = "Replacement at capacity"
        XCTAssertTrue(draft.upsertCard(replacement))
        XCTAssertEqual(draft.current.cards.count, 32)
        let empty = DashboardConfiguration(title: "Empty", cards: [], sections: [])
        var emptyDraft = DashboardLayoutDraft(configuration: empty)
        XCTAssertFalse(emptyDraft.upsertCard(added), "A destination section must exist; never invent one implicitly")
        XCTAssertEqual(emptyDraft.current, empty)
        var legacy = DashboardLayoutDraft(configuration: DashboardConfiguration(title: "Legacy", cards: []))
        XCTAssertTrue(legacy.upsertCard(added))
        XCTAssertNil(legacy.current.sections)
        XCTAssertEqual(legacy.current.cards, [added])
    }

    func testSpatialMoveUsesMixedSpanNeighborAndCancelsAtomically() throws {
        let cards = [WidgetSize.large, .small, .small, .medium].enumerated().map { index, size in
            DashboardConfiguration.Card(id: "card-\(index)", type: "list", binding: .init(source: "demo:services"), size: size)
        }
        let original = DashboardConfiguration(title: "Spatial", columns: 4, cards: cards)
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertTrue(draft.beginMove(cardID: "card-0"))
        XCTAssertFalse(draft.moveSelected(toward: .left, columns: 4))
        XCTAssertFalse(draft.moveSelected(toward: .up, columns: 4))
        XCTAssertTrue(draft.moveSelected(toward: .right, columns: 4))
        XCTAssertEqual(draft.current.cards.map(\.id), ["card-1", "card-0", "card-2", "card-3"])
        XCTAssertEqual(draft.selectedCardID, "card-0")
        XCTAssertTrue(draft.cancelMove())
        XCTAssertEqual(draft.current, original)
    }

    func testSpatialMoveHonorsSectionBoundaryAndRejectsInvalidColumns() throws {
        var draft = DashboardLayoutDraft(configuration: try board())
        XCTAssertTrue(draft.beginMove(cardID: "c"))
        let original = draft.current
        XCTAssertFalse(draft.moveSelected(toward: .up, columns: 2))
        XCTAssertFalse(draft.moveSelected(toward: .left, columns: 2))
        XCTAssertFalse(draft.moveSelected(toward: .down, columns: 0))
        XCTAssertEqual(draft.current, original)
        XCTAssertTrue(draft.drop())
        XCTAssertFalse(draft.moveSelected(toward: .right, columns: 2))
    }

    @MainActor func testVisualDensityLegacyDecodeAndNamedLayoutPersistence() throws {
        let original = try board()
        XCTAssertNil(original.visualDensity)
        XCTAssertNil(original.screenPaging)
        XCTAssertFalse(original.usesScreenPaging)
        XCTAssertEqual(try DashboardConfiguration.decode(original.encoded()).resolvedVisualDensity, .standard)
        let suite = "VisualDensity-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try original.encoded()))
        for density in DashboardConfiguration.VisualDensity.allCases {
            var draft = DashboardLayoutDraft(configuration: store.configuration)
            XCTAssertTrue(draft.setVisualDensity(density))
            XCTAssertTrue(draft.setScreenPaging(true))
            XCTAssertTrue(store.apply(try draft.current.encoded()))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.configuration.resolvedVisualDensity, density)
            XCTAssertTrue(restored.configuration.usesScreenPaging)
            XCTAssertEqual(restored.configuration.cards, original.cards)
            XCTAssertEqual(restored.configuration.sections, original.sections)
        }
        let invalid = Data(#"{"version":1,"title":"Unknown","columns":2,"cards":[],"visualDensity":"tiny"}"#.utf8)
        XCTAssertThrowsError(try DashboardConfiguration.decode(invalid))
    }

    func testRecommendationsPreserveSourcesFieldsOrderAndEvidence() throws {
        let original = try board()
        for recommendation in DashboardLayoutDraft.Recommendation.allCases {
            var draft = DashboardLayoutDraft(configuration: original)
            XCTAssertTrue(draft.applyRecommendation(recommendation))
            XCTAssertTrue(draft.current.usesScreenPaging)
            XCTAssertTrue(draft.current.cards.allSatisfy { $0.size == .small })
            XCTAssertEqual(draft.original, original)
            XCTAssertEqual(draft.current.sections, original.sections)
            XCTAssertEqual(draft.current.importEvidence, original.importEvidence)
            XCTAssertEqual(draft.current.cards.map(\.id), original.cards.map(\.id))
            for (changed, saved) in zip(draft.current.cards, original.cards) {
                var restoredPresentation = changed
                restoredPresentation.size = saved.size
                XCTAssertEqual(restoredPresentation, saved)
            }
            XCTAssertEqual(draft.current.columns, recommendation == .overview ? 2 : recommendation == .balanced ? 3 : 4)
            XCTAssertNoThrow(try DashboardConfiguration.decode(draft.current.encoded()))
            XCTAssertTrue(draft.beginMove(cardID: "a"))
            let before = draft.current
            XCTAssertFalse(draft.setVisualDensity(.comfortable))
            XCTAssertFalse(draft.setScreenPaging(false))
            XCTAssertFalse(draft.applyRecommendation(.overview))
            XCTAssertEqual(draft.current, before)
        }
    }

    func testVisualDensityColumnFitUsesLogicalPointsAndAccessibilityOverridesDensity() {
        let compact = DashboardPresentationRules(density: .compact, visualDensity: .compact)
        let comfortable = DashboardPresentationRules(density: .compact, visualDensity: .comfortable)
        XCTAssertLessThan(compact.cardPadding, comfortable.cardPadding)
        XCTAssertLessThan(compact.contentSpacing, comfortable.contentSpacing)
        XCTAssertEqual(compact.columnCount(availableWidth: 1700, requestedColumns: 4), 4)
        XCTAssertEqual(comfortable.columnCount(availableWidth: 1700, requestedColumns: 4), 3)
        XCTAssertEqual(compact.columnCount(availableWidth: 1700, requestedColumns: 4, isAccessibilitySize: true), 1)
    }

    @MainActor func testAppearanceLegacyDecodeAndSavedBoardRestoration() throws {
        let legacy = Data(#"{"version":1,"title":"Legacy","columns":2,"cards":[]}"#.utf8)
        let decoded = try DashboardConfiguration.decode(legacy)
        XCTAssertNil(decoded.appearance)
        XCTAssertEqual(decoded.resolvedAppearance, .standard)

        let suite = "Appearance-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        let original = try board()
        XCTAssertTrue(store.apply(try original.encoded()))
        let beforeEdit = defaults.data(forKey: ConfigurationStore.storageKey)
        var draft = DashboardLayoutDraft(configuration: store.configuration)
        XCTAssertTrue(draft.setAppearance(.init(background: .midnight, accent: .teal)))
        XCTAssertTrue(draft.setVisualDensity(.comfortable))
        XCTAssertEqual(store.configuration, original)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), beforeEdit)
        XCTAssertTrue(store.apply(try draft.current.encoded()))
        let restored = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(restored.configuration, draft.current)
        XCTAssertEqual(restored.configuration.resolvedAppearance, .init(background: .midnight, accent: .teal))
        XCTAssertEqual(restored.configuration.cards, original.cards)
        XCTAssertEqual(restored.configuration.sections, original.sections)
        XCTAssertEqual(restored.configuration.importEvidence, original.importEvidence)
    }

    func testAppearancePresetRoundTripsAndRejectsUnknownValues() throws {
        var configuration = try board()
        let presets = DashboardAppearance.Background.allCases.map { DashboardAppearance(background: $0) }
            + DashboardAppearance.Accent.allCases.map { DashboardAppearance(accent: $0) }
        for preset in presets {
            configuration.appearance = preset
            XCTAssertEqual(try DashboardConfiguration.decode(configuration.encoded()), configuration)
        }
        for appearance in [
            #"{"background":"unknown","accent":"blue"}"#,
            #"{"background":"slate","accent":"unknown"}"#
        ] {
            let data = Data((#"{"version":1,"title":"Invalid","columns":2,"cards":[],"appearance":"# + appearance + "}").utf8)
            XCTAssertThrowsError(try DashboardConfiguration.decode(data))
        }
    }

    func testAppearanceResetPreservesLayoutAndIsBlockedDuringMove() throws {
        var original = try board()
        original.columns = 4
        original.screenPaging = true
        original.cards[0].size = .large
        original.cards[0].density = .detailed
        var draft = DashboardLayoutDraft(configuration: original)
        XCTAssertTrue(draft.setAppearance(.init(background: .slate, accent: .purple)))
        XCTAssertTrue(draft.setVisualDensity(.compact))
        XCTAssertTrue(draft.beginMove(cardID: "a"))
        XCTAssertTrue(draft.moveSelected(by: 1))
        let duringMove = draft.current
        XCTAssertFalse(draft.setAppearance(.standard))
        XCTAssertFalse(draft.resetAppearance())
        XCTAssertEqual(draft.current, duringMove)
        XCTAssertTrue(draft.cancelMove())
        XCTAssertEqual(draft.current.resolvedAppearance, .init(background: .slate, accent: .purple))
        XCTAssertEqual(draft.current.resolvedVisualDensity, .compact)
        XCTAssertTrue(draft.resetAppearance())
        XCTAssertNil(draft.current.appearance)
        XCTAssertNil(draft.current.visualDensity)
        XCTAssertEqual(draft.current, original, "Reset must preserve columns, paging, cards, bindings, sections and retained source evidence")
        XCTAssertEqual(draft.original, original)
        XCTAssertFalse(draft.hasChanges)
    }

}
