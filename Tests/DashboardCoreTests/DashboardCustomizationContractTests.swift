import Foundation
import XCTest
@testable import DashboardCore

final class DashboardCustomizationContractTests: XCTestCase {
    @MainActor func testDraftEditsRemainIsolatedUntilCommittedAndSurviveRelaunch() throws {
        let suite = "CustomizationContract-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        let initial = try DashboardConfiguration(
            title: "Home",
            columns: 2,
            cards: [
                .init(id: "c1", type: "hosts", title: "Servers", binding: .init(source: "beszel")),
                .init(id: "c2", type: "statistics", title: "Queue", binding: .init(source: "custom:queue")),
            ],
            sections: [.init(id: "s1", title: "Main", cardIDs: ["c1", "c2"])]
        ).validated()
        XCTAssertTrue(store.apply(try initial.encoded()))

        var draft = DashboardLayoutDraft(configuration: store.configuration)
        XCTAssertTrue(draft.setTitle("Studio"))
        XCTAssertTrue(draft.setColumns(3))
        XCTAssertTrue(draft.setVisualDensity(.compact))
        XCTAssertTrue(draft.renameSection(sectionID: "s1", title: "Monitoring"))
        XCTAssertTrue(draft.beginMove(cardID: "c2"))
        XCTAssertTrue(draft.moveSelected(by: -1))
        XCTAssertTrue(draft.drop())
        XCTAssertTrue(draft.setSize(.large, cardID: "c1"))

        // Uncommitted draft must not mutate persisted store
        XCTAssertEqual(store.configuration.title, "Home")
        XCTAssertEqual(store.configuration.columns, 2)
        XCTAssertEqual(store.configuration.cards.map(\.id), ["c1", "c2"])

        // Commit draft and verify relaunch persistence
        XCTAssertTrue(store.apply(try draft.current.encoded()))

        let relaunched = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        XCTAssertEqual(relaunched.configuration.title, "Studio")
        XCTAssertEqual(relaunched.configuration.columns, 3)
        XCTAssertEqual(relaunched.configuration.resolvedVisualDensity, .compact)
        XCTAssertEqual(relaunched.configuration.sections?.first?.title, "Monitoring")
        XCTAssertEqual(relaunched.configuration.sections?.first?.cardIDs, ["c2", "c1"])
        XCTAssertEqual(relaunched.configuration.cards.first(where: { $0.id == "c1" })?.size, .large)
    }

    @MainActor func testDisabledCapabilityDoesNotSilentlyDropSavedConfiguration() throws {
        let suite = "CustomizationCapability-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fullStore = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        let saved = try DashboardConfiguration(
            title: "Lab",
            columns: 2,
            cards: [
                .init(id: "hosts", type: "hosts", title: "Servers", binding: .init(source: "beszel")),
                .init(id: "stats", type: "statistics", title: "Queue", binding: .init(source: "custom:queue")),
            ]
        ).validated()
        XCTAssertTrue(fullStore.apply(try saved.encoded()))

        let restrictedPolicy = try CapabilityPolicy(enabled: [.homepage])
        let restrictedStore = ConfigurationStore(defaults: defaults, arguments: [], policy: restrictedPolicy)
        XCTAssertEqual(restrictedStore.configuration.cards.map(\.id), ["hosts", "stats"])
    }
}
