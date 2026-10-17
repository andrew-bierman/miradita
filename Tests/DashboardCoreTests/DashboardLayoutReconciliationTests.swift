import Foundation
import XCTest
@testable import DashboardCore

final class DashboardLayoutReconciliationTests: XCTestCase {
    @MainActor func testAutomaticBindingRenamePreservesSavedFieldsInDataOnlyAndLaterReimport() throws {
        try automaticBindingRenamePreservesSavedFields(mode: .dataOnly)
    }

    @MainActor func testAutomaticBindingRenamePreservesSavedFieldsInReimportAndLaterReimport() throws {
        try automaticBindingRenamePreservesSavedFields(mode: .reimport)
    }

    func testStableBindingSurvivesSnapshotRenameButAmbiguityRequiresExplicitResolution() throws {
        let current = try imported()
        let next = try baseline([entity("new-occurrence", key: "stable", title: "Upstream renamed")])
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next))
        XCTAssertTrue(preview.conflicts.isEmpty)
        XCTAssertEqual(preview.cardMappings, ["new-occurrence": "native"])
        XCTAssertTrue(preview.changes.contains { $0.kind == .renamed })
        let duplicate = try baseline([entity("one", key: "stable"), entity("two", key: "stable")])
        let ambiguous = try DashboardLayoutReconciliation.prepare(current: current, update: .available(duplicate))
        XCTAssertEqual(ambiguous.conflicts.count, 2)
        XCTAssertThrowsError(try DashboardLayoutResolver.resolve(ambiguous))
        let resolved = try DashboardLayoutReconciliation.prepare(current: current, update: .available(duplicate), choices: .init(cards: ["one": .retain(nativeID: "native"), "two": .skip]))
        XCTAssertTrue(resolved.conflicts.isEmpty)
        XCTAssertEqual(resolved.cardMappings, ["one": "native"])
    }

    func testDifferentConnectionNeverAutomaticallyMatchesSameProviderAndKey() throws {
        let current = try imported()
        let other = try SourceLayoutConnection(provider: "provider", boardURL: URL(string: "https://other.invalid/board")!)
        let next = SourceLayoutBaseline(connection: other, cards: [entity("new", key: "stable")])
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next))
        XCTAssertTrue(preview.cardMappings.isEmpty)
        XCTAssertEqual(preview.unselectedCardIDs, ["new"])
    }

    func testUnavailableSourceCannotAdvanceBaselineWhileValidEmptySourceShowsRemoval() throws {
        let current = try imported()
        XCTAssertThrowsError(try DashboardLayoutReconciliation.prepare(current: current, update: .unavailable))
        let empty = try DashboardLayoutReconciliation.prepare(current: current, update: .available(baseline([])))
        XCTAssertTrue(empty.changes.contains { $0.kind == .removed && $0.nativeID == "native" })
        XCTAssertEqual(current.ownership.baseline?.cards.count, 1)
    }

    func testSnapshotPositionAndLabelNeverEstablishIdentity() throws {
        let current = try imported()
        let next = try baseline([.init(id: "old", identity: nil, card: .init(id: "old", type: "statistics", title: "Upstream", binding: .init(source: "feed")))])
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next))
        XCTAssertTrue(preview.cardMappings.isEmpty)
        XCTAssertEqual(preview.conflicts.count, 1)
    }

    func testSourceSectionIdentityKeepsNativeSectionAcrossSnapshotRename() throws {
        var current = try imported()
        current.configuration.sections = [.init(id: "native-group", title: "My group", cardIDs: ["native"])]
        current.ownership.baseline?.sections = [.init(id: "old-group", identity: .upstream("group-key"), title: "Old", cardIDs: ["old"])]
        current.ownership.sectionMappings = ["old-group": "native-group"]
        current.ownership.overrides.sectionTitles = ["native-group": "My group"]
        var next = try baseline([entity("new", key: "stable")])
        next.sections = [.init(id: "new-group", identity: .upstream("group-key"), title: "New", cardIDs: ["new"])]
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next))
        let result = try DashboardLayoutResolver.resolve(preview)
        XCTAssertEqual(result.configuration.sections?.first?.id, "native-group")
        XCTAssertEqual(result.configuration.sections?.first?.title, "My group")
    }

    func testNativePresentationOnlyMissingDescriptorIsNotAutomaticRecoveryOrRemoval() throws {
        var current = try imported()
        let descriptor = DashboardLayoutOwnership.MissingSource(connection: try XCTUnwrap(current.ownership.baseline?.connection), card: try XCTUnwrap(current.ownership.baseline?.cards.first))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(descriptor)) as? [String: Any])
        json["recoveryDisposition"] = "nativePresentationOnly"
        let decoded = try JSONDecoder().decode(DashboardLayoutOwnership.MissingSource.self, from: JSONSerialization.data(withJSONObject: json))
        current.ownership.cardMappings = [:]
        current.ownership.baseline?.cards = []
        current.ownership.missingSourceCards = ["native": decoded]
        let next = try baseline([entity("returned", key: "stable")])
        let preview = try DashboardLayoutReconciliation.prepare(current: current, update: .available(next))
        XCTAssertTrue(preview.cardMappings.isEmpty)
        XCTAssertEqual(preview.unselectedCardIDs, ["returned"])
        XCTAssertTrue(preview.removalReviewCardIDs.isEmpty)
        XCTAssertTrue(preview.changes.allSatisfy { $0.nativeID != "native" })
        let result = try DashboardLayoutResolver.resolve(preview)
        XCTAssertEqual(result.configuration, current.configuration)
        XCTAssertEqual(result.ownership.missingSourceCards, current.ownership.missingSourceCards)
    }

    @MainActor private func automaticBindingRenamePreservesSavedFields(mode: DashboardLayoutReconciliation.Mode) throws {
        let suite = "AutomaticBindingRename-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let boardURL = try XCTUnwrap(URL(string: "https://example.invalid/board"))
        let endpoint = try XCTUnwrap(URL(string: "https://example.invalid/widget"))
        let source = OperationalSource(id: "old-feed", title: "Queue", presentation: .statistics,
            endpoint: endpoint, fields: [.init(key: "pending", label: "Pending", kind: .count),
                                         .init(key: "done", label: "Done", kind: .count)],
            homepage: .init(group: "Work", service: "Queue"))
        let data = Data(#"[{"name":"Work","services":[{"name":"Queue","widgets":[{"type":"customapi","index":0,"service_group":"Work","service_name":"Queue"}]}]}]"#.utf8)
        let deployment = DeploymentConfiguration(boardURL: boardURL, sources: [source])
        let inventory = try HomepageLayoutInventory.decode(data, deployment: deployment)
        let originalBaseline = try inventory.baseline(deployment: deployment)
        var card = try XCTUnwrap(inventory.cards.first)
        card.id = "native"
        let sourceSectionID = try XCTUnwrap(originalBaseline.sections?.first?.id)
        let configuration = DashboardConfiguration(title: "Personal", cards: [card],
            sections: [.init(id: "native-group", title: "Work", cardIDs: [card.id])])
        let original = DashboardOwnedLayout(configuration: configuration, ownership: .init(baseline: originalBaseline,
            cardMappings: [source.id: card.id], sectionMappings: [sourceSectionID: "native-group"]))
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.applyImport(original, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
        var draft = DashboardLayoutDraft(configuration: store.configuration)
        var edited = try XCTUnwrap(draft.current.cards.first)
        edited.binding.fieldKeys = ["done", "pending"]
        edited.binding.fieldLabels = ["pending": "My pending"]
        XCTAssertTrue(draft.updateCard(edited))
        let customized = try draft.ownedLayout(ownership: store.ownedLayout.ownership)
        XCTAssertTrue(store.applyImport(customized, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
        let restored = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(restored.ownedLayout.ownership.overrides.cards[card.id]?.binding, .set(edited.binding))

        var renamedSource = source
        renamedSource.id = "new-feed"
        let renamedDeployment = DeploymentConfiguration(boardURL: boardURL, sources: [renamedSource])
        let nextInventory = try HomepageLayoutInventory.decode(data, deployment: renamedDeployment)
        let next = try nextInventory.baseline(deployment: renamedDeployment)
        XCTAssertEqual(next.connection, originalBaseline.connection)
        XCTAssertEqual(next.cards.first?.identity, originalBaseline.cards.first?.identity,
                       "Configured source IDs do not change the verified transport identity")
        let choices = DashboardLayoutReconciliation.Choices(sections: [sourceSectionID: "native-group"])
        let preview = try DashboardLayoutReconciliation.prepare(current: restored.ownedLayout, update: .available(next), mode: mode, choices: choices)
        XCTAssertTrue(preview.conflicts.isEmpty)
        XCTAssertEqual(preview.cardMappings, [renamedSource.id: card.id], "No explicit card retain choice is supplied")
        let resolved = try DashboardLayoutResolver.resolve(preview)
        XCTAssertEqual(resolved.configuration.cards.first?.binding.source, renamedSource.id)
        XCTAssertEqual(resolved.configuration.cards.first?.binding.fieldKeys, edited.binding.fieldKeys)
        XCTAssertEqual(resolved.configuration.cards.first?.binding.fieldLabels, edited.binding.fieldLabels)
        XCTAssertTrue(restored.applyImport(resolved, confirmation: restored.importConfirmation(sourceGeneration: 2), sourceGeneration: 2))
        let reloaded = ConfigurationStore(defaults: defaults, arguments: [])
        let repeated = try DashboardLayoutResolver.resolve(.prepare(current: reloaded.ownedLayout, update: .available(next), mode: .reimport, choices: choices))
        XCTAssertEqual(repeated.configuration.cards.first?.id, card.id)
        XCTAssertEqual(repeated.configuration.cards.first?.binding.source, renamedSource.id)
        XCTAssertEqual(repeated.configuration.cards.first?.binding.fieldKeys, edited.binding.fieldKeys)
        XCTAssertEqual(repeated.configuration.cards.first?.binding.fieldLabels, edited.binding.fieldLabels)
        XCTAssertEqual(repeated.ownership.cardMappings, [renamedSource.id: card.id])
        XCTAssertTrue(repeated.ownership.missingSourceCards.isEmpty)
        XCTAssertTrue(reloaded.applyImport(repeated, confirmation: reloaded.importConfirmation(sourceGeneration: 3), sourceGeneration: 3))
        XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).ownedLayout, repeated)
    }

    private func entity(_ id: String, key: String, title: String = "Upstream") -> SourceLayoutBaseline.Card {
        .init(id: id, identity: .binding(key), card: .init(id: id, type: "statistics", title: title, binding: .init(source: "feed")))
    }
    private func baseline(_ cards: [SourceLayoutBaseline.Card]) throws -> SourceLayoutBaseline {
        .init(connection: try .init(provider: "provider", boardURL: URL(string: "https://example.invalid/board")!), cards: cards)
    }
    private func imported() throws -> DashboardOwnedLayout {
        .init(configuration: .init(title: "Personal", cards: [.init(id: "native", type: "statistics", title: "Upstream", binding: .init(source: "feed"))]),
              ownership: .init(baseline: try baseline([entity("old", key: "stable")]), cardMappings: ["old": "native"]))
    }
}
