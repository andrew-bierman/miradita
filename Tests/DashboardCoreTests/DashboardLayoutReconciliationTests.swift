import Foundation
import XCTest
@testable import DashboardCore

final class DashboardLayoutReconciliationTests: XCTestCase {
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
