import Foundation
import XCTest
@testable import DashboardCore

final class DashboardLayoutResolverTests: XCTestCase {
    @MainActor func testSourceRemovalRebasesAddedNativeCardPlacementToStart() throws {
        try sourceRemovalPreservesAddedNativeCards(withSurvivingPredecessor: false)
    }

    @MainActor func testSourceRemovalRebasesAddedNativeCardPlacementToSurvivingPredecessor() throws {
        try sourceRemovalPreservesAddedNativeCards(withSurvivingPredecessor: true)
    }

    @MainActor func testSourceRemovalRebasesToPredecessorReturningToNativeDestination() throws {
        let suite = "ReturningNativePredecessor-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let predecessor = DashboardConfiguration.Card(id: "a-moved", type: "statistics", binding: .init(source: "feed"))
        var initialBaseline = try baseline([entity("wire-p", key: "predecessor")])
        initialBaseline.sections = [
            .init(id: "wire-first", identity: .upstream("first"), title: "First", cardIDs: []),
            .init(id: "wire-second", identity: .upstream("second"), title: "Second", cardIDs: ["wire-p"])
        ]
        let initial = DashboardOwnedLayout(configuration: .init(title: "Personal", cards: [predecessor], sections: [
            .init(id: "first", title: "First", cardIDs: []),
            .init(id: "second", title: "Second", cardIDs: [predecessor.id])
        ]), ownership: .init(baseline: initialBaseline, cardMappings: ["wire-p": predecessor.id],
                            sectionMappings: ["wire-first": "first", "wire-second": "second"]))
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.applyImport(initial, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
        var moveDraft = DashboardLayoutDraft(configuration: store.configuration)
        XCTAssertTrue(moveDraft.updateCard(predecessor, sectionID: "first"))
        let moved = try moveDraft.ownedLayout(ownership: store.ownedLayout.ownership)
        XCTAssertTrue(store.applyImport(moved, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))

        // Add A only after moving P, so A remains uncustomized and can be removed by its source.
        var withAnchor = initialBaseline
        withAnchor.cards.append(entity("wire-a", key: "anchor"))
        withAnchor.sections?[0].cardIDs = ["wire-a"]
        let addAnchor = DashboardLayoutReconciliation.Choices(cards: ["wire-a": .add(nativeID: "imported-anchor", destinationSectionID: nil)])
        let anchored = try DashboardLayoutResolver.resolve(.prepare(current: store.ownedLayout, update: .available(withAnchor), choices: addAnchor))
        XCTAssertEqual(anchored.configuration.sections?.first?.cardIDs, [predecessor.id, "imported-anchor"])
        XCTAssertNil(anchored.ownership.overrides.cards["imported-anchor"])
        XCTAssertTrue(store.applyImport(anchored, confirmation: store.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
        var addDraft = DashboardLayoutDraft(configuration: store.configuration)
        let native = DashboardConfiguration.Card(id: "z-native", type: "statistics", title: "My card", binding: .init(source: "personal"), size: .large)
        XCTAssertTrue(addDraft.addCard(native, sectionID: "first"))
        let edited = try addDraft.ownedLayout(ownership: store.ownedLayout.ownership)
        XCTAssertEqual(edited.ownership.overrides.cards[predecessor.id]?.placement, .init(sectionID: "first"))
        XCTAssertEqual(edited.ownership.overrides.cards[native.id]?.placement, .init(sectionID: "first", afterCardID: "imported-anchor"))
        XCTAssertNil(edited.ownership.overrides.cards["imported-anchor"])
        XCTAssertTrue(store.applyImport(edited, confirmation: store.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))

        let restored = ConfigurationStore(defaults: defaults, arguments: [])
        let preview = try DashboardLayoutReconciliation.prepare(current: restored.ownedLayout, update: .available(initialBaseline))
        XCTAssertTrue(preview.conflicts.isEmpty)
        XCTAssertEqual(preview.removedCardIDs, ["imported-anchor"])
        let resolved = try DashboardLayoutResolver.resolve(preview)
        XCTAssertEqual(resolved.configuration.sections?.first?.cardIDs, [predecessor.id, native.id],
                       "P's pending native placement returns it to First before N's rebased placement is applied")
        XCTAssertEqual(resolved.configuration.sections?.last?.cardIDs, [])
        XCTAssertEqual(resolved.configuration.cards.map(\.id), [predecessor.id, native.id])
        XCTAssertEqual(resolved.configuration.cards.first { $0.id == native.id }, native)
        XCTAssertEqual(resolved.ownership.overrides.cards[native.id]?.placement, .init(sectionID: "first", afterCardID: predecessor.id))
        XCTAssertTrue(resolved.ownership.missingSourceCards.isEmpty)
        XCTAssertTrue(restored.applyImport(resolved, confirmation: restored.importConfirmation(sourceGeneration: 3), sourceGeneration: 3))
        let reloaded = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(reloaded.ownedLayout, resolved)
        let repeated = try DashboardLayoutResolver.resolve(.prepare(current: reloaded.ownedLayout, update: .available(initialBaseline)))
        XCTAssertEqual(repeated.configuration.sections?.first?.cardIDs, [predecessor.id, native.id])
        XCTAssertEqual(repeated, resolved, "The repaired native order and anchor must survive another source refresh")
    }

    func testReimportPreservesOverridesNativeOnlyCardAndExplicitResetIsSelective() throws {
        var current = try imported()
        current.configuration.cards.append(.init(id: "personal", type: "future", binding: .init(source: "personal")))
        current.configuration.cards[0].title = "My CPU"
        current.configuration.cards[0].size = .large
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.title = .set("My CPU")
        current.ownership.overrides.cards["native"]?.size = .set(.large)
        current.ownership.overrides.columns = .set(4)
        let next = try baseline([entity("new", key: "key", title: "Changed upstream")])
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next)))
        XCTAssertEqual(result.configuration.cards.map(\.id), ["native", "personal"])
        XCTAssertEqual(result.configuration.cards[0].title, "My CPU")
        XCTAssertEqual(result.configuration.cards[0].size, .large)
        XCTAssertEqual(result.configuration.columns, 4)
        let reset = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), choices: .init(resetCardOverrides: ["native"])))
        XCTAssertEqual(reset.configuration.cards[0].title, "Changed upstream")
        XCTAssertNil(reset.configuration.cards[0].size)
        XCTAssertEqual(reset.configuration.columns, 4)
    }

    func testRemovedCustomizedCardPersistsMissingThenReappearsWithSameNativeIdentity() throws {
        var current = try imported()
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.title = .set("Mine")
        let removed = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(baseline([]))))
        XCTAssertEqual(removed.configuration.cards.map(\.id), ["native"])
        XCTAssertEqual(Set(removed.ownership.missingSourceCards.keys), ["native"])
        let persisted = try DashboardLayoutOwnership.decode(removed.ownership.encoded())
        let restored = DashboardOwnedLayout(configuration: removed.configuration, ownership: persisted)
        let returned = try DashboardLayoutResolver.resolve(.prepare(current: restored, update: .available(baseline([entity("returned", key: "key")]))))
        XCTAssertEqual(returned.configuration.cards.map(\.id), ["native"])
        XCTAssertTrue(returned.ownership.missingSourceCards.isEmpty)
        XCTAssertEqual(returned.configuration.cards[0].title, "Mine")
    }

    func testDataOnlyKeepsArrangementAndNewItemsUnselectedUntilChosenDestination() throws {
        var current = try imported()
        current.configuration.sections = [.init(id: "personal-section", title: "Mine", cardIDs: ["native"])]
        current.configuration.cards[0].size = .large
        current.configuration.appearance = .init(background: .slate, accent: .purple)
        current.configuration.screenPaging = true
        let next = try baseline([entity("updated", key: "key"), entity("addition", key: "new")])
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next), mode: .dataOnly)
        XCTAssertEqual(preview.unselectedCardIDs, ["addition"])
        let unchanged = try DashboardLayoutResolver.resolve(preview)
        XCTAssertEqual(unchanged.configuration, current.configuration)
        let choices = DashboardLayoutReconciliation.Choices(cards: ["addition": .add(nativeID: "selected", destinationSectionID: "personal-section")])
        let selected = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly, choices: choices))
        XCTAssertEqual(selected.configuration.cards.map(\.id), ["native", "selected"])
        XCTAssertEqual(selected.configuration.sections?.first?.cardIDs, ["native", "selected"])
        XCTAssertEqual(selected.configuration.cards[0], current.configuration.cards[0])
        XCTAssertEqual(selected.configuration.appearance, current.configuration.appearance)
        XCTAssertTrue(selected.configuration.usesScreenPaging)
        XCTAssertEqual(selected.ownership.cardMappings.count, 2)
    }

    func testThirtyThirdCardRejectsWholeCandidateWithoutTruncatingInventory() throws {
        let cards = (0..<33).map { entity("source-\($0)", key: "key-\($0)") }
        let source = try baseline(cards)
        XCTAssertNoThrow(try source.validated(), "Source inventory is not capped to rendered card count")
        let choices = DashboardLayoutReconciliation.Choices(cards: Dictionary(uniqueKeysWithValues: cards.map { ($0.id, .add(nativeID: "native-\($0.id)", destinationSectionID: nil)) }))
        let current = try DashboardLayoutOwnership.migrateNative(DashboardConfiguration(title: "Empty", cards: []))
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(source), mode: .sourceLayout, choices: choices)
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(preview))
        XCTAssertTrue(current.configuration.cards.isEmpty)
        var thirtyTwo = choices
        thirtyTwo.cards["source-32"] = .skip
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(source), mode: .sourceLayout, choices: thirtyTwo))
        XCTAssertEqual(result.configuration.cards.count, 32)
        XCTAssertEqual(result.ownership.baseline?.cards.count, 33)
    }

    func testExplicitPlacementAndInheritedSourceOrderRemainIndependent() throws {
        var current = try imported()
        current.configuration.cards.append(.init(id: "native-b", type: "statistics", binding: .init(source: "feed-b")))
        current.ownership.baseline?.cards.append(entity("old-b", key: "b"))
        current.ownership.cardMappings["old-b"] = "native-b"
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.placement = .init(sectionID: nil, afterCardID: "native-b")
        let next = try baseline([entity("new", key: "key"), entity("new-b", key: "b")])
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next)))
        XCTAssertEqual(result.configuration.cards.map(\.id), ["native-b", "native"])
        XCTAssertEqual(try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next))).ownership, result.ownership)
    }

    func testSourceReorderPreservesNativeSlotsWithoutDuplicatingImportedCards() throws {
        var current = try imported()
        current.configuration.cards += [.init(id: "personal", type: "future", binding: .init(source: "personal")), .init(id: "native-b", type: "statistics", binding: .init(source: "feed"))]
        current.configuration.sections = [.init(id: "group", title: "Group", cardIDs: ["native", "personal", "native-b"])]
        current.ownership.baseline?.cards.append(entity("old-b", key: "b"))
        current.ownership.baseline?.sections = [.init(id: "old-section", identity: .upstream("section"), title: "Group", cardIDs: ["old", "old-b"])]
        current.ownership.cardMappings["old-b"] = "native-b"
        current.ownership.sectionMappings = ["old-section": "group"]
        var next = try baseline([entity("new-b", key: "b"), entity("new-a", key: "key")])
        next.sections = [.init(id: "new-section", identity: .upstream("section"), title: "Group", cardIDs: ["new-b", "new-a"])]
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next)))
        XCTAssertEqual(result.configuration.sections?.first?.cardIDs, ["native-b", "personal", "native"])
        XCTAssertEqual(Set(result.configuration.cards.map(\.id)), ["native", "native-b", "personal"])
    }

    func testSourceSectionOrderUpdatesInheritedGroups() throws {
        var current = try imported()
        current.configuration.cards.append(.init(id: "native-b", type: "statistics", binding: .init(source: "feed")))
        current.ownership.baseline?.cards.append(entity("old-b", key: "b"))
        current.ownership.cardMappings["old-b"] = "native-b"
        current.configuration.sections = [.init(id: "A", title: "A", cardIDs: ["native"]), .init(id: "B", title: "B", cardIDs: ["native-b"])]
        current.ownership.baseline?.sections = [.init(id: "old-A", identity: .upstream("A"), title: "A", cardIDs: ["old"]), .init(id: "old-B", identity: .upstream("B"), title: "B", cardIDs: ["old-b"])]
        current.ownership.sectionMappings = ["old-A": "A", "old-B": "B"]
        var next = try baseline([entity("new-a", key: "key"), entity("new-b", key: "b")])
        next.sections = [.init(id: "new-B", identity: .upstream("B"), title: "B", cardIDs: ["new-b"]), .init(id: "new-A", identity: .upstream("A"), title: "A", cardIDs: ["new-a"])]
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next)))
        XCTAssertEqual(result.configuration.sections?.map(\.id), ["B", "A"])
    }

    func testDataOnlyDoesNotAdoptReversedSourceCardOrder() throws {
        var current = try imported()
        current.configuration.cards.append(.init(id: "native-b", type: "statistics", binding: .init(source: "feed")))
        current.ownership.baseline?.cards.append(entity("old-b", key: "b"))
        current.ownership.cardMappings["old-b"] = "native-b"
        let next = try baseline([entity("new-b", key: "b"), entity("new-a", key: "key")])
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly))
        XCTAssertEqual(result.configuration.cards.map(\.id), ["native", "native-b"])
    }

    func testDataOnlyDoesNotMatchSectionProvenanceBySnapshotOrdinal() throws {
        var current = try imported()
        current.configuration.sections = [.init(id: "native-group", title: "Native", cardIDs: ["native"])]
        current.ownership.baseline?.sections = [.init(id: "snapshot-zero", identity: .upstream("old-group"), title: "Old", cardIDs: ["old"])]
        current.ownership.sectionMappings = ["snapshot-zero": "native-group"]
        var next = try baseline([entity("next", key: "key")])
        next.sections = [.init(id: "snapshot-zero", identity: .upstream("different-group"), title: "Different", cardIDs: ["next"])]
        let changed = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly))
        XCTAssertTrue(changed.ownership.sectionMappings.isEmpty, "Same snapshot position is not source identity")
        next.sections?[0].id = "snapshot-renamed"
        next.sections?[0].identity = .upstream("old-group")
        let matched = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly))
        XCTAssertEqual(matched.ownership.sectionMappings, ["snapshot-renamed": "native-group"])
        XCTAssertEqual(matched.configuration.sections, current.configuration.sections)
    }

    func testDataOnlyAdditionsFollowExplicitSelectionOrder() throws {
        let current = try DashboardLayoutOwnership.migrateNative(DashboardConfiguration(title: "Mine", cards: []))
        let next = try baseline([entity("a", key: "a"), entity("b", key: "b")])
        let choices = DashboardLayoutReconciliation.Choices(cards: ["a": .add(nativeID: "native-a", destinationSectionID: nil), "b": .add(nativeID: "native-b", destinationSectionID: nil)], additionOrder: ["b", "a"])
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly, choices: choices))
        XCTAssertEqual(result.configuration.cards.map(\.id), ["native-b", "native-a"])
    }

    func testFlatPlacementRequiresExplicitResetBeforeAdoptingGroups() throws {
        var current = try imported()
        current.configuration.cards[0].title = "My queue"
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.title = .set("My queue")
        current.ownership.overrides.cards["native"]?.placement = .init(sectionID: nil)
        var next = try baseline([entity("next", key: "key", title: "Source queue")])
        next.sections = [.init(id: "source-group", identity: .upstream("group"), title: "Work", cardIDs: ["next"])]
        let choices = DashboardLayoutReconciliation.Choices(sections: ["source-group": "new-native-group"])
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next), mode: .reimport, choices: choices)
        XCTAssertTrue(preview.conflicts.contains { $0.sourceID == "native" }, "The precise native-placement conflict must be visible before Apply, not an opaque resolver failure")
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(preview))
        var resolvedChoices = choices
        resolvedChoices.resetCardOverrides = ["native"]
        let resolved = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .reimport, choices: resolvedChoices))
        XCTAssertEqual(resolved.configuration.cards.map(\.id), ["native"])
        XCTAssertEqual(resolved.configuration.sections?.first?.cardIDs, ["native"])
        XCTAssertEqual(resolved.configuration.cards.first?.title, "Source queue", "Reset is explicit and clears this card's chosen overrides")
        let dataOnly = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly))
        XCTAssertEqual(dataOnly.configuration, current.configuration)
        XCTAssertEqual(dataOnly.ownership.overrides, current.ownership.overrides)
    }

    func testDataOnlyIgnoresResetChoicesAndPreservesNativeOverrideIntent() throws {
        var current = try imported()
        current.configuration.cards[0].title = "Mine"
        current.configuration.columns = 4
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.title = .set("Mine")
        current.ownership.overrides.columns = .set(4)
        var next = try baseline([entity("next", key: "key", title: "Upstream")])
        next.hints.columns = 1
        let choices = DashboardLayoutReconciliation.Choices(resetCardOverrides: ["native"], resetBoardOverrides: true)
        let dataOnly = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly, choices: choices))
        XCTAssertEqual(dataOnly.configuration, current.configuration)
        XCTAssertEqual(dataOnly.ownership.overrides, current.ownership.overrides, "Hidden reset choices must not change future reimport behavior")
        let reimport = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .reimport, choices: choices))
        XCTAssertEqual(reimport.configuration.columns, 1)
        XCTAssertEqual(reimport.configuration.cards[0].title, "Upstream", "The unchanged draft reset choices still work when returning to reimport")
    }

    func testExplicitRebindChangesTransportWhilePreservingCustomFieldSelection() throws {
        var current = try imported()
        let customized = DashboardConfiguration.Binding(source: "feed", fieldKeys: ["mine"], fieldLabels: ["mine": "My field"])
        current.configuration.cards[0].binding = customized
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.binding = .set(customized)
        var next = try baseline([entity("next", key: "different-widget")])
        next.cards[0].card.binding.source = "new-feed"
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly, choices: .init(cards: ["next": .retain(nativeID: "native")])))
        XCTAssertEqual(result.configuration.cards[0].binding.source, "new-feed")
        XCTAssertEqual(result.configuration.cards[0].binding.fieldKeys, ["mine"])
        XCTAssertEqual(result.configuration.cards[0].binding.fieldLabels, ["mine": "My field"])
        XCTAssertTrue(result.ownership.missingSourceCards.isEmpty)
        let again = try DashboardLayoutResolver.resolve(.prepare(current: result, update: .available(next), mode: .reimport))
        XCTAssertEqual(again.configuration.cards[0].binding.source, "new-feed", "Future reimport cannot undo the explicit rebind")
    }

    func testPlacementDependencyChainIsDeterministicAndCyclesNeverApply() throws {
        var current = try imported()
        current.configuration.cards += [.init(id: "b", type: "statistics", binding: .init(source: "feed")), .init(id: "c", type: "statistics", binding: .init(source: "feed"))]
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.placement = .init(sectionID: nil, afterCardID: "b")
        current.ownership.overrides.cards["b"] = .init()
        current.ownership.overrides.cards["b"]?.placement = .init(sectionID: nil, afterCardID: "c")
        let next = try baseline([entity("next", key: "key")])
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next)))
        XCTAssertEqual(result.configuration.cards.map(\.id), ["c", "b", "native"])
        XCTAssertEqual(try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next))), result)
        current.ownership.overrides.cards["b"]?.placement?.afterCardID = "native"
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next))))
        current.ownership.overrides.cards["b"]?.placement?.afterCardID = "b"
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next))))
        XCTAssertEqual(current.configuration.cards.map(\.id), ["native", "b", "c"])
    }

    func testBoardResetUsesAvailableHintsButPreservesAbsentHintsNativeCardsAndUnrelatedOverrides() throws {
        var current = try imported()
        current.configuration.title = "My board"
        current.configuration.columns = 4
        current.configuration.cards.append(.init(id: "personal", type: "future", title: "Personal", binding: .init(source: "personal")))
        current.configuration.cards[0].title = "My CPU"
        current.ownership.overrides.title = .set("My board")
        current.ownership.overrides.columns = .set(4)
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.title = .set("My CPU")
        var next = try baseline([entity("next", key: "key", title: "Source CPU")])
        next.hints.columns = 1
        let result = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), choices: .init(resetBoardOverrides: true)))
        XCTAssertEqual(result.configuration.title, "My board", "Missing source title is unavailable, not an invented reset default")
        XCTAssertEqual(result.configuration.columns, 1)
        XCTAssertEqual(result.configuration.cards.map(\.id), ["native", "personal"])
        XCTAssertEqual(result.configuration.cards[0].title, "My CPU")
        XCTAssertEqual(result.ownership.overrides.cards, current.ownership.overrides.cards)
        XCTAssertEqual(result.ownership.baseline?.connection, current.ownership.baseline?.connection)
    }

    func testProposedTotalIncludesNativeCardsAndSelectionCorrectionRecovers() throws {
        let current = try DashboardLayoutOwnership.migrateNative(.standard)
        let entities = (0..<32).map { entity("source-\($0)", key: "key-\($0)") }
        let next = try baseline(entities)
        var choices = DashboardLayoutReconciliation.Choices(cards: Dictionary(uniqueKeysWithValues: entities.map { ($0.id, .add(nativeID: "chosen-" + $0.id, destinationSectionID: nil)) }))
        let oversized = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next), mode: .dataOnly, choices: choices)
        XCTAssertEqual(oversized.cardMappings.count, 32)
        XCTAssertEqual(oversized.proposedCardCount, 33)
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(oversized))
        choices.cards["source-31"] = .skip
        let corrected = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next), mode: .dataOnly, choices: choices)
        XCTAssertEqual(corrected.proposedCardCount, 32)
        let saved = try DashboardLayoutResolver.resolve(corrected)
        XCTAssertEqual(saved.configuration.cards.count, 32)
        XCTAssertEqual(saved.configuration.cards.first?.id, "computers", "Existing native-only card is never dropped to make room")
    }

    func testMissingRemovalCanBeSelectedThenUndoneWithinTheSameReview() throws {
        var current = try imported()
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.title = .set("Mine")
        let empty = try baseline([])
        let initial = try DashboardLayoutReconciliation.prepare(current: current, update: .available(empty))
        let removal = try DashboardLayoutReconciliation.prepare(current: current, update: .available(empty), choices: .init(removedCardIDs: ["native"]))
        XCTAssertEqual(initial.removalReviewCardIDs, ["native"])
        XCTAssertEqual(removal.removalReviewCardIDs, ["native"], "The checked removal control must remain available to undo")
        XCTAssertEqual(removal.proposedCardCount, 0)
        let undone = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(empty)))
        XCTAssertEqual(undone.configuration.cards.map(\.id), ["native"])
        XCTAssertNotNil(undone.ownership.missingSourceCards["native"])
    }

    func testFirstDataOnlyAdoptionRetainsNativeIntentOnLaterReimport() throws {
        let native = DashboardConfiguration(title: "My board", columns: 4, cards: [
            .init(id: "native", type: "statistics", title: "My queue", binding: .init(source: "old-feed", fieldKeys: ["mine"]), size: .large),
            .init(id: "personal", type: "future", binding: .init(source: "personal"))
        ])
        let current = try DashboardLayoutOwnership.migrateNative(native)
        var next = try baseline([entity("source", key: "queue", title: "Source queue")])
        next.cards[0].card.binding.source = "new-feed"
        next.cards[0].card.size = .small
        next.hints = .init(title: "Source board", columns: 1)
        let adopted = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly, choices: .init(cards: ["source": .retain(nativeID: "native")])))
        let reimported = try DashboardLayoutResolver.resolve(.prepare(current: adopted, update: .available(next)))
        XCTAssertEqual(reimported.configuration.title, "My board")
        XCTAssertEqual(reimported.configuration.columns, 4)
        XCTAssertEqual(reimported.configuration.cards.map(\.id), ["native", "personal"])
        XCTAssertEqual(reimported.configuration.cards[0].title, "My queue")
        XCTAssertEqual(reimported.configuration.cards[0].size, .large)
        XCTAssertEqual(reimported.configuration.cards[0].binding.source, "new-feed")
        XCTAssertEqual(reimported.configuration.cards[0].binding.fieldKeys, ["mine"])
    }

    func testSourceGroupingPreservesUnrelatedNativeFlatPlacementAndOverrides() throws {
        let old = try imported()
        let personal = DashboardConfiguration.Card(id: "personal", type: "statistics", title: "My personal card", binding: .init(source: "personal"), size: .small)
        let edited = DashboardConfiguration(title: "Native board", cards: [personal])
        let ownership = try old.ownership.recordingNativeChanges(from: old.configuration, to: edited)
        let current = DashboardOwnedLayout(configuration: edited, ownership: ownership)
        XCTAssertNotNil(current.ownership.overrides.cards["personal"]?.placement)
        var next = try baseline([entity("queue", key: "queue", title: "Queue")])
        next.sections = [.init(id: "source-work", identity: .upstream("work"), title: "Work", cardIDs: ["queue"])]
        let choices = DashboardLayoutReconciliation.Choices(cards: ["queue": .add(nativeID: "native-queue", destinationSectionID: nil)], sections: ["source-work": "native-work"])
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next), mode: .sourceLayout, choices: choices)
        XCTAssertTrue(preview.conflicts.isEmpty, "Grouping an added source must not demand resetting an unrelated native-only card")
        let result = try DashboardLayoutResolver.resolve(preview)
        XCTAssertEqual(result.configuration.cards.first, personal)
        XCTAssertEqual(result.configuration.sections?.first?.cardIDs, ["personal"])
        XCTAssertEqual(result.configuration.sections?.last?.cardIDs, ["native-queue"])
        XCTAssertEqual(result.ownership.overrides, current.ownership.overrides)
        let repeated = try DashboardLayoutResolver.resolve(.prepare(current: result, update: .available(next)))
        XCTAssertEqual(repeated, result, "A later reimport also preserves the native-only flat metadata")
        let adoption = DashboardLayoutReconciliation.Choices(cards: ["queue": .retain(nativeID: "personal")], sections: ["source-work": "native-work"])
        let adopted = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next), mode: .sourceLayout, choices: adoption)
        XCTAssertTrue(adopted.conflicts.contains { $0.sourceID == "personal" && $0.reason == .placementDestinationRequired }, "Explicit adoption gives source ownership and must resolve the flat-placement intent")
        var reset = adoption; reset.resetCardOverrides = ["personal"]
        let resolved = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .sourceLayout, choices: reset))
        XCTAssertEqual(resolved.configuration.sections?.last?.cardIDs, ["personal"])
        let dataOnly = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .dataOnly, choices: .init(cards: ["queue": .retain(nativeID: "personal")])))
        XCTAssertEqual(dataOnly.configuration.cards.map(\.id), ["personal"])
        XCTAssertEqual(dataOnly.configuration.cards[0].size, .small)
        XCTAssertNil(dataOnly.configuration.sections)
    }

    func testNativeFlatPlacementGraphStillRejectsCyclesAndDeletedAnchorsAfterGrouping() throws {
        var current = try DashboardLayoutResolver.resolve(.prepare(current: imported(), update: .available(baseline([])), mode: .dataOnly))
        current.configuration.cards = [.init(id: "a", type: "future", binding: .init(source: "a")), .init(id: "b", type: "future", binding: .init(source: "b"))]
        current.ownership.cardMappings = [:]; current.ownership.missingSourceCards = [:]
        current.ownership.overrides.cards = ["a": .init(), "b": .init()]
        current.ownership.overrides.cards["a"]?.placement = .init(sectionID: nil, afterCardID: "b")
        current.ownership.overrides.cards["b"]?.placement = .init(sectionID: nil, afterCardID: "a")
        var next = try baseline([entity("queue", key: "queue")])
        next.sections = [.init(id: "source-work", identity: nil, title: "Work", cardIDs: ["queue"])]
        let choices = DashboardLayoutReconciliation.Choices(cards: ["queue": .add(nativeID: "queue", destinationSectionID: nil)], sections: ["source-work": "work"])
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .sourceLayout, choices: choices)))
        current.ownership.overrides.cards["b"]?.placement = nil
        current.ownership.overrides.cards["a"]?.placement?.afterCardID = "deleted"
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .sourceLayout, choices: choices)))
        current.ownership.overrides.cards["a"]?.placement?.afterCardID = "a"
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(next), mode: .sourceLayout, choices: choices)))
        XCTAssertEqual(current.configuration.cards.map(\.id), ["a", "b"])
    }

    func testMissingCopyRetainsGenuineDescriptorButOnlyOriginalAutomaticallyRecovers() throws {
        var current = try imported()
        current.configuration.cards[0].title = "My queue"
        current.configuration.cards[0].binding.fieldKeys = ["waiting"]
        current.configuration.cards[0].binding.fieldLabels = ["waiting": "My waiting"]
        current.configuration.cards[0].size = .large
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.title = .set("My queue")
        current.ownership.overrides.cards["native"]?.binding = .set(current.configuration.cards[0].binding)
        current.ownership.overrides.cards["native"]?.size = .set(.large)
        let gone = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(baseline([]))))
        var draft = DashboardLayoutDraft(configuration: gone.configuration)
        let copyID = UUID().uuidString
        XCTAssertTrue(draft.duplicateCard(cardID: "native", newID: copyID))
        let copied = try draft.ownedLayout(ownership: gone.ownership)
        XCTAssertTrue(copied.ownership.cardMappings.isEmpty)
        XCTAssertEqual(copied.ownership.missingSourceCards[copyID]?.card, gone.ownership.missingSourceCards["native"]?.card)
        XCTAssertEqual(copied.ownership.missingSourceCards[copyID]?.recoveryDisposition, .nativePresentationOnly)
        let reloaded = DashboardOwnedLayout(configuration: try .decode(copied.configuration.encoded()), ownership: try .decode(copied.ownership.encoded()))
        let stillGone = try DashboardLayoutReconciliation.prepare(current: reloaded, update: .available(baseline([])))
        XCTAssertEqual(stillGone.removalReviewCardIDs, ["native"])
        XCTAssertFalse(stillGone.changes.contains { $0.nativeID == copyID })
        let next = try baseline([entity("returned", key: "key", title: "Returned upstream")])
        let preview = try DashboardLayoutReconciliation.prepare(current: reloaded, update: .available(next))
        XCTAssertTrue(preview.conflicts.isEmpty, "The missing native copy cannot create a competing identity match")
        XCTAssertEqual(preview.cardMappings, ["returned": "native"])
        let result = try DashboardLayoutResolver.resolve(preview)
        XCTAssertNil(result.ownership.missingSourceCards["native"])
        XCTAssertEqual(result.ownership.missingSourceCards[copyID], copied.ownership.missingSourceCards[copyID])
        XCTAssertEqual(result.configuration.cards.first { $0.id == copyID }, copied.configuration.cards.first { $0.id == copyID })
        XCTAssertEqual(result.configuration.cards.first { $0.id == "native" }?.title, "My queue")
        XCTAssertEqual(result.ownership.baseline, next)
    }

    func testExplicitAdoptionOfMissingNativeCopyPreservesPresentationAndClearsUnavailableAssociation() throws {
        for mode in [DashboardLayoutReconciliation.Mode.dataOnly, .reimport] {
            var current = try imported()
            current.configuration.cards[0].title = "Personal queue"
            current.configuration.cards[0].size = .large
            current.configuration.cards[0].binding.fieldKeys = ["waiting"]
            current.configuration.cards[0].binding.fieldLabels = ["waiting": "Personal waiting"]
            current.ownership.overrides.cards["native"] = .init()
            current.ownership.overrides.cards["native"]?.title = .set("Personal queue")
            let gone = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(baseline([]))))
            var draft = DashboardLayoutDraft(configuration: gone.configuration)
            XCTAssertTrue(draft.duplicateCard(cardID: "native", newID: "copy"))
            XCTAssertTrue(draft.removeCard(cardID: "native"))
            let copied = try draft.ownedLayout(ownership: gone.ownership)
            var next = try baseline([entity("adopted", key: "key", title: "Upstream")])
            next.cards[0].card.binding.source = "new-configured-queue"
            next.cards[0].card.size = .small
            let choices = DashboardLayoutReconciliation.Choices(cards: ["adopted": .retain(nativeID: "copy")])
            let adopted = try DashboardLayoutResolver.resolve(.prepare(current: copied, update: .available(next), mode: mode, choices: choices))
            XCTAssertEqual(adopted.ownership.cardMappings, ["adopted": "copy"])
            XCTAssertTrue(adopted.ownership.missingSourceCards.isEmpty)
            let later = try DashboardLayoutResolver.resolve(.prepare(current: adopted, update: .available(next)))
            XCTAssertEqual(later.configuration.cards.map(\.id), ["copy"])
            XCTAssertEqual(later.configuration.cards[0].title, "Personal queue")
            XCTAssertEqual(later.configuration.cards[0].size, .large)
            XCTAssertEqual(later.configuration.cards[0].binding.source, "new-configured-queue")
            XCTAssertEqual(later.configuration.cards[0].binding.fieldKeys, ["waiting"])
            XCTAssertEqual(later.configuration.cards[0].binding.fieldLabels, ["waiting": "Personal waiting"])
        }
    }

    func testNativeRebindClearsMissingAssociationAndCannotRecoverOldSourceEvenAfterRevertingTransport() throws {
        var current = try imported()
        current.ownership.overrides.cards["native"] = .init()
        current.ownership.overrides.cards["native"]?.title = .set("Mine")
        let gone = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(baseline([]))))
        var draft = DashboardLayoutDraft(configuration: gone.configuration)
        var rebound = draft.current.cards[0]
        rebound.binding.source = "second-configured-queue"
        rebound.binding.fieldKeys = ["waiting"]
        XCTAssertTrue(draft.updateCard(rebound))
        // An explicit choice remains native even if the user chooses the old transport again.
        rebound.binding.source = "feed"
        XCTAssertTrue(draft.updateCard(rebound))
        XCTAssertTrue(draft.duplicateCard(cardID: "native", newID: "copy"))
        let native = try draft.ownedLayout(ownership: gone.ownership)
        XCTAssertTrue(native.ownership.cardMappings.isEmpty)
        XCTAssertTrue(native.ownership.missingSourceCards.isEmpty)
        let next = try baseline([entity("returned", key: "key")])
        let preview = try DashboardLayoutReconciliation.prepare(current: native, update: .available(next))
        XCTAssertTrue(preview.cardMappings.isEmpty)
        XCTAssertEqual(preview.unselectedCardIDs, ["returned"])
        let result = try DashboardLayoutResolver.resolve(preview)
        XCTAssertEqual(result.configuration, native.configuration)
        XCTAssertTrue(result.ownership.missingSourceCards.isEmpty)
    }

    @MainActor private func sourceRemovalPreservesAddedNativeCards(withSurvivingPredecessor: Bool) throws {
        let suite = "RemovedSourcePlacement-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var original = try imported()
        let predecessor = DashboardConfiguration.Card(id: "predecessor", type: "statistics", binding: .init(source: "personal-predecessor"))
        if withSurvivingPredecessor { original.configuration.cards.insert(predecessor, at: 0) }
        original.configuration.sections = [.init(id: "native-group", title: "Work", cardIDs: original.configuration.cards.map(\.id))]
        original.ownership.baseline?.sections = [.init(id: "source-group", identity: .upstream("group"), title: "Work", cardIDs: ["old"])]
        original.ownership.sectionMappings = ["source-group": "native-group"]
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.applyImport(original, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
        var draft = DashboardLayoutDraft(configuration: store.configuration)
        let native = DashboardConfiguration.Card(id: "personal", type: "statistics", title: "My queue",
            binding: .init(source: "personal-feed", fieldKeys: ["waiting"], fieldLabels: ["waiting": "My waiting"]), size: .large)
        let following = DashboardConfiguration.Card(id: "following", type: "statistics", binding: .init(source: "personal-following"))
        XCTAssertTrue(draft.addCard(native, sectionID: "native-group"))
        XCTAssertTrue(draft.addCard(following, sectionID: "native-group"))
        let edited = try draft.ownedLayout(ownership: store.ownedLayout.ownership)
        XCTAssertNil(edited.ownership.overrides.cards["native"], "The disappearing imported card is uncustomized")
        XCTAssertEqual(edited.ownership.overrides.cards[native.id]?.placement, .init(sectionID: "native-group", afterCardID: "native"))
        XCTAssertTrue(store.applyImport(edited, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
        let restored = ConfigurationStore(defaults: defaults, arguments: [])
        let empty = try baseline([])
        let preview = try DashboardLayoutReconciliation.prepare(current: restored.ownedLayout, update: .available(empty), mode: .reimport)
        XCTAssertTrue(preview.conflicts.isEmpty)
        XCTAssertEqual(preview.removedCardIDs, ["native"])
        let resolved = try DashboardLayoutResolver.resolve(preview)
        let expectedIDs = (withSurvivingPredecessor ? [predecessor.id] : []) + [native.id, following.id]
        XCTAssertEqual(resolved.configuration.cards.map(\.id), expectedIDs)
        XCTAssertEqual(resolved.configuration.sections?.first?.cardIDs, expectedIDs)
        XCTAssertEqual(resolved.configuration.cards.first { $0.id == native.id }, native)
        XCTAssertEqual(resolved.configuration.cards.first { $0.id == following.id }, following)
        XCTAssertEqual(resolved.ownership.overrides.cards[native.id]?.placement,
                       .init(sectionID: "native-group", afterCardID: withSurvivingPredecessor ? predecessor.id : nil))
        XCTAssertEqual(resolved.ownership.overrides.cards[following.id]?.placement, .init(sectionID: "native-group", afterCardID: native.id))
        XCTAssertTrue(resolved.ownership.cardMappings.isEmpty)
        XCTAssertTrue(resolved.ownership.missingSourceCards.isEmpty)
        XCTAssertTrue(restored.applyImport(resolved, confirmation: restored.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
        let reloaded = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(reloaded.ownedLayout, resolved)
        let repeated = try DashboardLayoutResolver.resolve(.prepare(current: reloaded.ownedLayout, update: .available(empty), mode: .reimport))
        XCTAssertEqual(repeated, resolved, "Rebased ownership must survive storage and another source refresh")
    }

    private func entity(_ id: String, key: String, title: String = "CPU") -> SourceLayoutBaseline.Card {
        .init(id: id, identity: .binding(key), card: .init(id: id, type: "statistics", title: title, binding: .init(source: "feed")))
    }
    private func baseline(_ cards: [SourceLayoutBaseline.Card]) throws -> SourceLayoutBaseline {
        .init(connection: try .init(provider: "provider", boardURL: URL(string: "https://example.invalid/board")!), cards: cards)
    }
    private func imported() throws -> DashboardOwnedLayout {
        .init(configuration: .init(title: "Personal", cards: [.init(id: "native", type: "statistics", title: "CPU", binding: .init(source: "feed"))]),
              ownership: .init(baseline: try baseline([entity("old", key: "key")]), cardMappings: ["old": "native"]))
    }
}
