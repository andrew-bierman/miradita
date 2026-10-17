import Foundation
import XCTest
@testable import DashboardCore

final class DashboardImportPersistenceTests: XCTestCase {
    @MainActor func testNewNativeSectionTitleSurvivesExplicitReimportWhileUneditedSectionInherits() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let connection = try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/board")!)
            let queue = DashboardConfiguration.Card(id: "queue", type: "statistics", binding: .init(source: "queue"))
            let service = DashboardConfiguration.Card(id: "service", type: "health", binding: .init(source: "service"))
            let baseline = SourceLayoutBaseline(connection: connection, cards: [
                .init(id: "wire-queue", identity: .binding("queue"), card: queue),
                .init(id: "wire-service", identity: .binding("service"), card: service)
            ], sections: [
                .init(id: "wire-work", identity: .upstream("work"), title: "Work", cardIDs: ["wire-queue"]),
                .init(id: "wire-services", identity: .upstream("services"), title: "Services", cardIDs: ["wire-service"])
            ])
            let configuration = DashboardConfiguration(title: "Dashboard", cards: [queue, service], sections: [
                .init(id: "work", title: "Work", cardIDs: ["queue"]),
                .init(id: "services", title: "Services", cardIDs: ["service"])
            ])
            let seeded = DashboardOwnedLayout(configuration: configuration, ownership: .init(baseline: baseline,
                cardMappings: ["wire-queue": "queue", "wire-service": "service"],
                sectionMappings: ["wire-work": "work", "wire-services": "services"]))
            XCTAssertTrue(store.applyImport(seeded, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            var draft = DashboardLayoutDraft(configuration: store.configuration)
            XCTAssertTrue(draft.addSection(id: "native-monitoring", title: "Monitoring"))
            XCTAssertTrue(draft.removeSection(sectionID: "work", destinationSectionID: "native-monitoring"))
            let edited = try draft.ownedLayout(ownership: store.ownedLayout.ownership)
            XCTAssertTrue(store.applyImport(edited, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.configuration.sections?.first { $0.id == "native-monitoring" }?.title, "Monitoring")
            XCTAssertEqual(restored.ownedLayout.ownership.baseline, baseline)
            var next = baseline
            next.sections?[0].title = "Upstream work renamed"
            next.sections?[1].title = "Upstream services renamed"
            let choices = DashboardLayoutReconciliation.Choices(sections: ["wire-work": "native-monitoring"])
            let resolved = try DashboardLayoutResolver.resolve(.prepare(current: restored.ownedLayout, update: .available(next), choices: choices))
            XCTAssertEqual(resolved.configuration.sections?.first { $0.id == "native-monitoring" }?.title, "Monitoring")
            XCTAssertEqual(resolved.configuration.sections?.first { $0.id == "native-monitoring" }?.cardIDs, ["queue"])
            XCTAssertEqual(resolved.configuration.sections?.first { $0.id == "services" }?.title, "Upstream services renamed", "An unchanged source-owned section must continue inheriting")
            XCTAssertEqual(resolved.configuration.sections?.first { $0.id == "services" }?.cardIDs, ["service"])
            XCTAssertEqual(Set(resolved.configuration.cards.map(\.id)), ["queue", "service"])
            XCTAssertEqual(resolved.ownership.baseline, next, "Native title preservation must not alter source inventory")
            XCTAssertEqual(resolved.ownership.sectionMappings, ["wire-work": "native-monitoring", "wire-services": "services"])
            XCTAssertTrue(restored.applyImport(resolved, confirmation: restored.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).ownedLayout, resolved)
        }
    }

    @MainActor func testNativeTitleSectionsAndFieldsSurviveOwnedSaveReloadAndSourceUpdate() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let connection = try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/board")!)
            let cards: [DashboardConfiguration.Card] = [
                .init(id: "a", type: "statistics", title: "Source A", binding: .init(source: "queue-a"), size: .large),
                .init(id: "b", type: "statistics", title: "Source B", binding: .init(source: "queue-b")),
                .init(id: "c", type: "list", title: "Source C", binding: .init(source: "queue-c")),
                .init(id: "unknown", type: "future", binding: .init(source: "future", fieldKeys: ["unfamiliar"], fieldLabels: ["unfamiliar": "Keep me"]), capability: "future-capability", notice: "Retained unknown provider")
            ]
            let baseline = SourceLayoutBaseline(connection: connection, cards: [
                .init(id: "wire-a", identity: .binding("queue-a"), card: cards[0]),
                .init(id: "wire-b", identity: .binding("queue-b"), card: cards[1]),
                .init(id: "wire-c", identity: .binding("queue-c"), card: cards[2])
            ], sections: [
                .init(id: "wire-left", identity: .upstream("left"), title: "Source left", cardIDs: ["wire-a", "wire-b"]),
                .init(id: "wire-right", identity: .upstream("right"), title: "Source right", cardIDs: ["wire-c"])
            ])
            let evidence = try OperationalClient.decodeConfiguredBoardPreview(Data(#"[{"name":"Source","services":[],"unknown":{"nested":[0,null,false]}}]"#.utf8), deployment: .empty).configuration.importEvidence
            let configuration = DashboardConfiguration(title: "Source board", cards: cards, sections: [
                .init(id: "left", title: "Source left", cardIDs: ["a", "b"]),
                .init(id: "right", title: "Source right", cardIDs: ["c"]),
                .init(id: "personal", title: "Personal", cardIDs: ["unknown"])
            ], importEvidence: evidence)
            let seeded = DashboardOwnedLayout(configuration: configuration, ownership: .init(baseline: baseline,
                cardMappings: ["wire-a": "a", "wire-b": "b", "wire-c": "c"], sectionMappings: ["wire-left": "left", "wire-right": "right"]))
            XCTAssertTrue(store.applyImport(seeded, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let capturedID = store.activeLayoutID
            let layoutName = store.layouts.first?.name
            let fieldDraft = CardFieldSelection(binding: .init(source: "queue-c", fieldKeys: ["absent", "ready"], fieldLabels: ["absent": "My offline", "ready": "My ready"]))
            XCTAssertTrue(store.applyCardFields(fieldDraft, original: cards[2], expectedLayoutID: capturedID))
            var draft = DashboardLayoutDraft(configuration: store.configuration)
            XCTAssertTrue(draft.setTitle("My board"))
            XCTAssertTrue(draft.renameSection(sectionID: "right", title: "My work"))
            XCTAssertTrue(draft.renameSection(sectionID: "personal", title: "My personal"))
            XCTAssertTrue(draft.moveSection(sectionID: "personal", by: -1))
            XCTAssertTrue(draft.removeSection(sectionID: "left", destinationSectionID: "right"))
            XCTAssertTrue(draft.updateCard(cards[0], sectionID: "personal"))
            XCTAssertTrue(draft.removeCard(cardID: "b"))
            let native = try draft.ownedLayout(ownership: store.ownedLayout.ownership)
            XCTAssertEqual(native.configuration.sections?.map(\.id), ["personal", "right"])
            XCTAssertEqual(native.configuration.sections?.map(\.cardIDs), [["unknown", "a"], ["c"]])
            XCTAssertEqual(native.ownership.sectionMappings, ["wire-right": "right"])
            XCTAssertTrue(store.applyImport(native, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.ownedLayout, native)
            XCTAssertEqual(restored.layouts.first?.name, layoutName)
            var next = baseline
            next.cards[0].card.title = "Changed source A"
            next.cards[2].card.binding.fieldLabels = ["ready": "New source label"]
            next.sections?[0].title = "New source left"
            next.sections?[1].title = "New source right"
            let preview = try DashboardLayoutReconciliation.prepare(current: restored.ownedLayout, update: .available(next))
            XCTAssertEqual(preview.conflicts.map(\.reason), [.sectionDestinationRequired])
            let savedBytes = defaults.data(forKey: ConfigurationStore.collectionStorageKey)
            XCTAssertThrowsError(try DashboardLayoutResolver.resolve(preview))
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedBytes)
            let choices = DashboardLayoutReconciliation.Choices(sections: ["wire-left": "personal"])
            let resolved = try DashboardLayoutResolver.resolve(.prepare(current: restored.ownedLayout, update: .available(next), choices: choices))
            XCTAssertEqual(resolved.configuration.title, "My board")
            XCTAssertEqual(resolved.configuration.sections?.map(\.id), ["personal", "right"])
            XCTAssertEqual(resolved.configuration.sections?.map(\.title), ["My personal", "My work"])
            XCTAssertEqual(resolved.configuration.sections?.map(\.cardIDs), [["unknown", "a"], ["c"]])
            XCTAssertEqual(resolved.configuration.cards.first { $0.id == "a" }?.title, "Changed source A")
            XCTAssertEqual(resolved.configuration.cards.first { $0.id == "a" }?.size, .large)
            XCTAssertEqual(resolved.configuration.cards.first { $0.id == "unknown" }, cards[3])
            XCTAssertFalse(resolved.configuration.cards.contains { $0.id == "b" })
            XCTAssertEqual(resolved.configuration.cards.first { $0.id == "c" }?.binding.fieldKeys, ["absent", "ready"])
            XCTAssertEqual(resolved.configuration.cards.first { $0.id == "c" }?.binding.fieldLabels, ["absent": "My offline", "ready": "My ready"])
            XCTAssertEqual(resolved.configuration.importEvidence, evidence)
            XCTAssertEqual(resolved.ownership.baseline, next)
            XCTAssertEqual(resolved.ownership.cardMappings, ["wire-a": "a", "wire-c": "c"])
            XCTAssertEqual(resolved.ownership.sectionMappings, ["wire-left": "personal", "wire-right": "right"])
            XCTAssertTrue(restored.applyImport(resolved, confirmation: restored.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).ownedLayout, resolved)
            XCTAssertEqual(next.cards[2].card.binding.fieldLabels, ["ready": "New source label"])
        }
    }

    @MainActor func testImportOwnershipSurvivesSaveRelaunchNativeEditAndReimport() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertNil(store.layouts.first?.ownership, "Existing boards are native-only")
            let initial = try candidate(store.ownedLayout, occurrence: "wire-one", title: "Upstream")
            XCTAssertTrue(store.applyImport(initial, confirmation: store.importConfirmation(sourceGeneration: 7), sourceGeneration: 7))
            var changed = store.configuration
            let index = try XCTUnwrap(changed.cards.firstIndex(where: { $0.id == "imported-card" }))
            changed.cards[index].title = "My queue"
            changed.cards[index].size = .large
            XCTAssertTrue(store.apply(try changed.encoded()))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.configuration, changed)
            XCTAssertEqual(restored.ownedLayout.ownership.overrides.cards["imported-card"]?.title, .set("My queue"))
            let updated = try candidate(restored.ownedLayout, occurrence: "wire-two", title: "Changed upstream", newImport: false)
            XCTAssertTrue(restored.applyImport(updated, confirmation: restored.importConfirmation(sourceGeneration: 8), sourceGeneration: 8))
            let card = try XCTUnwrap(restored.configuration.cards.first(where: { $0.id == "imported-card" }))
            XCTAssertEqual(card.title, "My queue")
            XCTAssertEqual(card.size, .large)
            XCTAssertEqual(restored.ownedLayout.ownership.cardMappings, ["wire-two": "imported-card"])
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).ownedLayout, restored.ownedLayout)
        }
    }

    @MainActor func testStalePreviewCannotOverwriteAnotherLayoutOrChangedSource() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let originalID = store.activeLayoutID
            let confirmation = store.importConfirmation(sourceGeneration: 1)
            let preview = try candidate(store.ownedLayout, occurrence: "wire", title: "Source")
            XCTAssertTrue(store.duplicateLayout(id: originalID, name: "Same cards"))
            let before = defaults.data(forKey: ConfigurationStore.collectionStorageKey)
            XCTAssertFalse(store.applyImport(preview, confirmation: confirmation, sourceGeneration: 1))
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), before)
            XCTAssertTrue(store.selectLayout(id: originalID))
            let fresh = store.importConfirmation(sourceGeneration: 1)
            XCTAssertFalse(store.applyImport(preview, confirmation: fresh, sourceGeneration: 2))
            XCTAssertNil(store.layouts.first?.ownership)
        }
    }

    @MainActor func testOversizedImportPreservesAllStoredKeys() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [], storageBudgetBytes: 8_000)
            let before = defaults.dictionaryRepresentation()
            var preview = try candidate(store.ownedLayout, occurrence: "wire", title: "Source")
            preview.ownership.baseline?.unsupported = [String(repeating: "x", count: 16_000)]
            XCTAssertFalse(store.applyImport(preview, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before as NSDictionary)
        }
    }

    @MainActor func testChangedAuthorizationRevisionRejectsWithoutWriting() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let preview = try candidate(store.ownedLayout, occurrence: "wire", title: "Source")
            let confirmation = store.importConfirmation(sourceGeneration: 1, authorizationRevision: 4)
            let before = defaults.dictionaryRepresentation()
            XCTAssertFalse(store.applyImport(preview, confirmation: confirmation, sourceGeneration: 1, authorizationRevision: 5))
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before as NSDictionary)
        }
    }

    @MainActor func testDuplicatePreservesOwnershipAndNativePlacementSurvivesReimport() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let first = try candidate(store.ownedLayout, occurrence: "wire", title: "Source")
            XCTAssertTrue(store.applyImport(first, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            var edited = store.configuration
            edited.cards.reverse()
            edited.columns = 4
            edited.cards[0].binding.fieldKeys = ["custom"]
            XCTAssertTrue(store.apply(try edited.encoded()))
            let owned = store.ownedLayout
            XCTAssertTrue(store.duplicateLayout(id: store.activeLayoutID, name: "Kitchen sink"))
            XCTAssertEqual(store.ownedLayout, owned)
            let next = try candidate(store.ownedLayout, occurrence: "wire-next", title: "Next", newImport: false)
            XCTAssertEqual(next.configuration.cards.map(\.id), edited.cards.map(\.id))
            XCTAssertEqual(next.configuration.cards.first?.binding.fieldKeys, ["custom"])
            XCTAssertEqual(next.configuration.columns, 4)
        }
    }

    @MainActor func testCardAndSectionCollisionsPreserveStoredStateThenCorrectedImportSaves() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let first = try candidate(store.ownedLayout, occurrence: "wire", title: "Source")
            XCTAssertTrue(store.applyImport(first, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let before = defaults.dictionaryRepresentation() as NSDictionary
            let current = store.ownedLayout
            var source = try XCTUnwrap(current.ownership.baseline)
            source.cards = [
                .init(id: "one", identity: .binding("one"), card: .init(id: "one", type: "statistics", binding: .init(source: "one"))),
                .init(id: "two", identity: .binding("two"), card: .init(id: "two", type: "statistics", binding: .init(source: "two")))
            ]
            source.sections = [.init(id: "A", identity: nil, title: "A", cardIDs: ["one"]), .init(id: "B", identity: nil, title: "B", cardIDs: ["two"])]
            var choices = DashboardLayoutReconciliation.Choices(cards: ["one": .retain(nativeID: "imported-card"), "two": .retain(nativeID: "imported-card")], sections: ["A": "native-A", "B": "native-B"])
            XCTAssertThrowsError(try DashboardLayoutReconciliation.prepare(current: current, update: .available(source), choices: choices))
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
            choices.cards["two"] = .add(nativeID: "new-native", destinationSectionID: nil)
            choices.sections["B"] = "native-A"
            XCTAssertThrowsError(try DashboardLayoutReconciliation.prepare(current: current, update: .available(source), choices: choices))
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
            choices.sections["B"] = "native-B"
            let accepted = try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(source), choices: choices))
            XCTAssertTrue(store.applyImport(accepted, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(Set(restored.configuration.cards.map(\.id)), ["computers", "imported-card", "new-native"])
            XCTAssertEqual(restored.ownedLayout.ownership.sectionMappings, ["A": "native-A", "B": "native-B"])
        }
    }

    @MainActor func testRemovedSourceAnchorRebasesCustomizedImportedCardAndPersistsWithoutEarlyWrite() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            var seeded = try anchoredCandidate(store.ownedLayout)
            let index = try XCTUnwrap(seeded.configuration.cards.firstIndex { $0.id == "imported-card" })
            seeded.configuration.cards[index].title = "My queue"
            seeded.configuration.cards[index].binding.fieldKeys = ["waiting"]
            seeded.configuration.cards[index].size = .large
            seeded.ownership.overrides.cards["imported-card"]?.title = .set("My queue")
            seeded.ownership.overrides.cards["imported-card"]?.binding = .set(seeded.configuration.cards[index].binding)
            seeded.ownership.overrides.cards["imported-card"]?.size = .set(.large)
            XCTAssertTrue(store.applyImport(seeded, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let original = store.ownedLayout
            let before = defaults.dictionaryRepresentation() as NSDictionary
            var next = try XCTUnwrap(original.ownership.baseline)
            next.cards.removeAll { $0.id == "anchor" }
            next.sections?[0].cardIDs = ["wire"]
            let preview = try DashboardLayoutReconciliation.prepare(current: original, update: .available(next))
            XCTAssertEqual(preview.removedCardIDs, ["source-anchor"])
            XCTAssertTrue(preview.conflicts.isEmpty)
            let resolved = try DashboardLayoutResolver.resolve(preview)
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
            XCTAssertEqual(store.ownedLayout, original, "Resolving a preview must not persist the normalized placement")
            XCTAssertEqual(resolved.configuration.sections?.first?.cardIDs, ["imported-card"])
            XCTAssertEqual(resolved.configuration.sections?.last?.cardIDs, ["computers"])
            XCTAssertEqual(resolved.configuration.cards.map(\.id), ["imported-card", "computers"])
            for card in resolved.configuration.cards {
                XCTAssertEqual(card, original.configuration.cards.first { $0.id == card.id }, "Rebasing preserves card identity, fields and presentation")
            }
            var expectedOverrides = original.ownership.overrides
            expectedOverrides.cards["imported-card"]?.placement = .init(sectionID: "source-group")
            XCTAssertEqual(resolved.ownership.overrides, expectedOverrides)
            XCTAssertEqual(resolved.ownership.baseline, next)
            XCTAssertEqual(resolved.ownership.cardMappings, ["wire": "imported-card"])
            XCTAssertEqual(resolved.ownership.sectionMappings, ["old-group": "source-group"])
            XCTAssertTrue(resolved.ownership.missingSourceCards.isEmpty)
            let reset = try DashboardLayoutResolver.resolve(.prepare(current: original, update: .available(next), choices: .init(resetCardOverrides: ["imported-card"])))
            var inherited = next.cards[0].card
            inherited.id = "imported-card"
            XCTAssertEqual(reset.configuration.cards.first { $0.id == "imported-card" }, inherited)
            XCTAssertNil(reset.ownership.overrides.cards["imported-card"])
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
            XCTAssertEqual(store.ownedLayout, original)
            XCTAssertTrue(store.applyImport(resolved, confirmation: store.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.ownedLayout, resolved)
            let saved = defaults.dictionaryRepresentation() as NSDictionary
            let repeated = try DashboardLayoutResolver.resolve(.prepare(current: restored.ownedLayout, update: .available(next)))
            XCTAssertEqual(repeated, resolved, "The normalized anchor and native customizations must survive relaunch and another reimport")
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, saved)
            XCTAssertEqual(restored.ownedLayout, resolved)
        }
    }

    @MainActor func testCrossSectionAnchorsRejectWholeImportThenExplicitResetRecovers() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let seeded = try anchoredCandidate(store.ownedLayout)
            XCTAssertTrue(store.applyImport(seeded, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let original = store.ownedLayout
            let before = defaults.dictionaryRepresentation() as NSDictionary
            var next = try XCTUnwrap(original.ownership.baseline)
            next.sections = [.init(id: "next-work", identity: .upstream("work"), title: "Work", cardIDs: ["wire"]), .init(id: "next-personal", identity: nil, title: "Other", cardIDs: ["anchor"])]
            var choices = DashboardLayoutReconciliation.Choices(sections: ["next-personal": "personal"])
            XCTAssertThrowsError(try DashboardLayoutResolver.resolve(.prepare(current: original, update: .available(next), choices: choices))) { error in
                XCTAssertEqual(error as? DashboardOwnershipError, .invalidSelection)
            }
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
            XCTAssertEqual(store.ownedLayout, original)
            choices.resetCardOverrides = ["imported-card"]
            let corrected = try DashboardLayoutResolver.resolve(.prepare(current: original, update: .available(next), choices: choices))
            XCTAssertTrue(store.applyImport(corrected, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            XCTAssertEqual(store.configuration.sections?.first?.cardIDs, ["imported-card"])
            XCTAssertEqual(store.configuration.sections?.last?.cardIDs, ["computers", "source-anchor"])
            XCTAssertEqual(store.configuration.cards.map(\.id), ["imported-card", "computers", "source-anchor"])
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).ownedLayout, store.ownedLayout)
        }
    }

    @MainActor private func anchoredCandidate(_ current: DashboardOwnedLayout) throws -> DashboardOwnedLayout {
        var seeded = try candidate(current, occurrence: "wire", title: "Source")
        seeded.configuration.cards.append(.init(id: "source-anchor", type: "statistics", binding: .init(source: "anchor")))
        seeded.configuration.sections = [.init(id: "source-group", title: "Work", cardIDs: ["imported-card", "source-anchor"]), .init(id: "personal", title: "Personal", cardIDs: ["computers"])]
        seeded.ownership.baseline?.cards.append(.init(id: "anchor", identity: .binding("anchor"), card: .init(id: "anchor", type: "statistics", binding: .init(source: "anchor"))))
        seeded.ownership.baseline?.sections = [.init(id: "old-group", identity: .upstream("work"), title: "Work", cardIDs: ["wire", "anchor"])]
        seeded.ownership.cardMappings["anchor"] = "source-anchor"
        seeded.ownership.sectionMappings["old-group"] = "source-group"
        seeded.ownership.overrides.cards["imported-card"] = .init()
        seeded.ownership.overrides.cards["imported-card"]?.placement = .init(sectionID: "source-group", afterCardID: "source-anchor")
        return seeded
    }

    @MainActor func testNativeDuplicateRemoveSaveRelaunchAndReimportNeverResurrectsOriginal() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            var seeded = try candidate(store.ownedLayout, occurrence: "wire-one", title: "Source queue")
            let index = try XCTUnwrap(seeded.configuration.cards.firstIndex { $0.id == "imported-card" })
            seeded.configuration.cards[index].binding.fieldKeys = ["waiting"]
            seeded.configuration.cards[index].binding.fieldLabels = ["waiting": "My waiting"]
            seeded.configuration.cards[index].density = .detailed
            seeded.configuration.cards[index].size = .large
            seeded.configuration.importEvidence = try OperationalClient.decodeConfiguredBoardPreview(Data(#"[{"name":"Work","services":[],"unsupported":{"retained":true}}]"#.utf8), deployment: .empty).configuration.importEvidence
            seeded.ownership = try seeded.ownership.recordingNativeChanges(from: store.configuration, to: seeded.configuration)
            XCTAssertTrue(store.applyImport(seeded, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let original = store.ownedLayout
            let copyID = UUID().uuidString
            var draft = DashboardLayoutDraft(configuration: original.configuration)
            XCTAssertTrue(draft.duplicateCard(cardID: "imported-card", newID: copyID))
            var renamed = try XCTUnwrap(draft.current.cards.first { $0.id == copyID })
            renamed.title = "Personal queue"
            XCTAssertTrue(draft.updateCard(renamed))
            XCTAssertTrue(draft.removeCard(cardID: "imported-card"))
            let native = try draft.ownedLayout(ownership: original.ownership)
            XCTAssertTrue(native.ownership.cardMappings.isEmpty)
            XCTAssertNil(native.ownership.overrides.cards["imported-card"])
            XCTAssertEqual(native.ownership.baseline, original.ownership.baseline)
            XCTAssertEqual(native.configuration.importEvidence, original.configuration.importEvidence)
            XCTAssertTrue(store.applyImport(native, confirmation: store.importConfirmation(sourceGeneration: 0), sourceGeneration: 0))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.ownedLayout, native)
            for occurrence in ["wire-one", "wire-next"] {
                let next = try candidate(restored.ownedLayout, occurrence: occurrence, title: "Changed upstream", newImport: false)
                XCTAssertTrue(next.ownership.cardMappings.isEmpty)
                XCTAssertFalse(next.configuration.cards.contains { $0.id == "imported-card" })
                XCTAssertEqual(next.configuration.cards.first { $0.id == copyID }, renamed)
                XCTAssertEqual(next.configuration.importEvidence, original.configuration.importEvidence)
                XCTAssertEqual(next.ownership.baseline?.cards.map(\.id), [occurrence])
                XCTAssertTrue(restored.applyImport(next, confirmation: restored.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
            }
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).ownedLayout, restored.ownedLayout)
        }
    }

    @MainActor func testMissingNativeCopyDispositionSurvivesStoreRelaunchAndSourceReturn() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            var seeded = try candidate(store.ownedLayout, occurrence: "wire", title: "Source queue")
            let index = try XCTUnwrap(seeded.configuration.cards.firstIndex { $0.id == "imported-card" })
            let original = seeded.configuration
            seeded.configuration.cards[index].title = "My queue"
            seeded.ownership = try seeded.ownership.recordingNativeChanges(from: original, to: seeded.configuration)
            XCTAssertTrue(store.applyImport(seeded, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            var empty = try XCTUnwrap(seeded.ownership.baseline); empty.cards = []
            let gone = try DashboardLayoutResolver.resolve(.prepare(current: store.ownedLayout, update: .available(empty)))
            XCTAssertTrue(store.applyImport(gone, confirmation: store.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
            var draft = DashboardLayoutDraft(configuration: store.configuration)
            XCTAssertTrue(draft.duplicateCard(cardID: "imported-card", newID: "missing-copy"))
            let copied = try draft.ownedLayout(ownership: store.ownedLayout.ownership)
            XCTAssertTrue(store.applyImport(copied, confirmation: store.importConfirmation(sourceGeneration: 0), sourceGeneration: 0))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.ownedLayout, copied)
            let returned = try candidate(restored.ownedLayout, occurrence: "returned", title: "Returned upstream", newImport: false)
            XCTAssertEqual(returned.ownership.cardMappings, ["returned": "imported-card"])
            XCTAssertEqual(returned.ownership.missingSourceCards["missing-copy"]?.recoveryDisposition, .nativePresentationOnly)
            XCTAssertNil(returned.ownership.missingSourceCards["imported-card"])
            XCTAssertEqual(returned.configuration.cards.first { $0.id == "missing-copy" }?.title, "My queue")
            XCTAssertTrue(restored.applyImport(returned, confirmation: restored.importConfirmation(sourceGeneration: 3), sourceGeneration: 3))
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).ownedLayout, returned)
        }
    }

    @MainActor func testMissingCopySameFeedExplicitRebindPersistsAndOnlyOriginalAutoRecovers() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            var seeded = try candidate(store.ownedLayout, occurrence: "wire", title: "Source queue")
            let index = try XCTUnwrap(seeded.configuration.cards.firstIndex { $0.id == "imported-card" })
            let original = seeded.configuration
            seeded.configuration.cards[index].title = "My queue"
            seeded.ownership = try seeded.ownership.recordingNativeChanges(from: original, to: seeded.configuration)
            XCTAssertTrue(store.applyImport(seeded, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            var empty = try XCTUnwrap(seeded.ownership.baseline)
            empty.cards = []
            let gone = try DashboardLayoutResolver.resolve(.prepare(current: store.ownedLayout, update: .available(empty)))
            XCTAssertTrue(store.applyImport(gone, confirmation: store.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
            var draft = DashboardLayoutDraft(configuration: store.configuration)
            XCTAssertTrue(draft.duplicateCard(cardID: "imported-card", newID: "missing-copy"))
            let copied = try draft.ownedLayout(ownership: store.ownedLayout.ownership)
            XCTAssertTrue(store.applyImport(copied, confirmation: store.importConfirmation(sourceGeneration: 0), sourceGeneration: 0))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.ownedLayout, copied)
            let originalMissing = try XCTUnwrap(restored.ownedLayout.ownership.missingSourceCards["imported-card"])
            var renamed = try XCTUnwrap(restored.configuration.cards.first { $0.id == "missing-copy" })
            renamed.title = "Personal queue"
            var renameDraft = DashboardLayoutDraft(configuration: restored.configuration)
            XCTAssertTrue(renameDraft.updateCard(renamed))
            let renamedLayout = try renameDraft.ownedLayout(ownership: restored.ownedLayout.ownership)
            XCTAssertEqual(renamedLayout.ownership.missingSourceCards["missing-copy"]?.recoveryDisposition, .nativePresentationOnly)
            XCTAssertEqual(renamedLayout.ownership.missingSourceCards["imported-card"], originalMissing)
            XCTAssertTrue(restored.applyImport(renamedLayout, confirmation: restored.importConfirmation(sourceGeneration: 0), sourceGeneration: 0))
            let renamedStore = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(renamedStore.ownedLayout, renamedLayout)
            let sources = [OperationalSource(id: "queue", title: "Queue", presentation: .statistics, endpoint: URL(string: "https://example.invalid/status")!, fields: [.init(key: "waiting", label: "Waiting")])]
            let choices = DashboardCardSourceChoice.available(sources: sources, hosts: [], policy: .release, family: renamed.type)
            XCTAssertEqual(choices.count, 1)
            XCTAssertEqual(renamed.binding.source, choices[0].bindingSource)
            var rebindDraft = DashboardLayoutDraft(configuration: renamedStore.configuration)
            XCTAssertTrue(rebindDraft.updateCard(renamed, explicitRebind: true))
            let rebound = try rebindDraft.ownedLayout(ownership: renamedStore.ownedLayout.ownership)
            XCTAssertNil(rebound.ownership.missingSourceCards["missing-copy"])
            XCTAssertEqual(rebound.ownership.missingSourceCards["imported-card"], originalMissing)
            XCTAssertTrue(rebound.ownership.cardMappings.isEmpty)
            XCTAssertEqual(rebound.configuration, renamedLayout.configuration)
            XCTAssertEqual(rebound.ownership.baseline, renamedLayout.ownership.baseline)
            XCTAssertEqual(rebound.configuration.importEvidence, renamedLayout.configuration.importEvidence)
            XCTAssertTrue(renamedStore.applyImport(rebound, confirmation: renamedStore.importConfirmation(sourceGeneration: 0), sourceGeneration: 0))
            let reboundStore = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(reboundStore.ownedLayout, rebound)
            let returned = try candidate(reboundStore.ownedLayout, occurrence: "returned", title: "Returned upstream", newImport: false)
            XCTAssertEqual(returned.ownership.cardMappings, ["returned": "imported-card"])
            XCTAssertTrue(returned.ownership.missingSourceCards.isEmpty)
            XCTAssertEqual(returned.configuration.cards.first { $0.id == "missing-copy" }, renamed)
            XCTAssertTrue(reboundStore.applyImport(returned, confirmation: reboundStore.importConfirmation(sourceGeneration: 3), sourceGeneration: 3))
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).ownedLayout, returned)
        }
    }

    @MainActor func testNativeCardTransactionStaleTargetAndBudgetFailurePreserveCollectionBytes() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let seeded = try candidate(store.ownedLayout, occurrence: "wire", title: "Source")
            XCTAssertTrue(store.applyImport(seeded, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            var draft = DashboardLayoutDraft(configuration: store.configuration)
            XCTAssertTrue(draft.duplicateCard(cardID: "imported-card", newID: "copy"))
            let native = try draft.ownedLayout(ownership: store.ownedLayout.ownership)
            let captured = store.importConfirmation(sourceGeneration: 0)
            XCTAssertTrue(store.duplicateLayout(id: store.activeLayoutID, name: "Equal content"))
            let before = defaults.dictionaryRepresentation() as NSDictionary
            XCTAssertFalse(store.applyImport(native, confirmation: captured, sourceGeneration: 0))
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
            var oversized = native
            oversized.ownership.baseline?.unsupported = [String(repeating: "x", count: DashboardLayoutOwnership.maximumBytes)]
            XCTAssertFalse(store.applyImport(oversized, confirmation: store.importConfirmation(sourceGeneration: 0), sourceGeneration: 0))
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
            XCTAssertEqual(draft.current.cards.map(\.id), ["computers", "imported-card", "copy"], "A failed save leaves the useful draft intact")
        }
    }

    private func candidate(_ current: DashboardOwnedLayout, occurrence: String, title: String, newImport: Bool = true) throws -> DashboardOwnedLayout {
        let source = SourceLayoutBaseline(connection: try .init(provider: "provider", boardURL: URL(string: "https://example.invalid/board")!), cards: [
            .init(id: occurrence, identity: .binding("queue-binding"), card: .init(id: occurrence, type: "statistics", title: title, binding: .init(source: "queue")))
        ])
        let choices = DashboardLayoutReconciliation.Choices(cards: newImport ? [occurrence: .add(nativeID: "imported-card", destinationSectionID: nil)] : [:])
        return try DashboardLayoutResolver.resolve(.prepare(current: current, update: .available(source), choices: choices))
    }
    @MainActor private func isolated(_ operation: (UserDefaults) throws -> Void) throws {
        let name = "DashboardImportPersistenceTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try operation(defaults)
    }
}
