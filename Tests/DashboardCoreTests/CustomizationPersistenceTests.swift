import Foundation
import XCTest
@testable import DashboardCore

final class CustomizationPersistenceTests: XCTestCase {
    @MainActor private func isolated(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
        let suite = "CustomizationPersistenceTests-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await body(defaults)
    }

    @MainActor func testFullCustomizationAndCollectionBytesPreservedAcrossFailedImports() async throws {
        try await isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            let evidence = try OperationalClient.decodeConfiguredBoardPreview(
                Data(#"[{"name":"Media","services":[{"name":"Queue","widget":{"type":"future"}}]}]"#.utf8),
                deployment: .empty
            ).configuration.importEvidence

            let customized = DashboardConfiguration(
                title: "Living Room",
                columns: 3,
                cards: [
                    .init(
                        id: "computers",
                        type: "hosts",
                        title: "Servers",
                        binding: .init(source: "beszel", fieldKeys: ["cpu", "memory"], fieldLabels: ["memory": "RAM"]),
                        density: .detailed,
                        size: .large
                    ),
                    .init(
                        id: "queue",
                        type: "statistics",
                        title: "Downloads",
                        binding: .init(source: "configured-queue", fieldKeys: ["waiting"], fieldLabels: ["waiting": "Queued"]),
                        density: .compact,
                        size: .small
                    )
                ],
                sections: [
                    .init(id: "infra", title: "Infrastructure", cardIDs: ["computers"]),
                    .init(id: "apps", title: "Services", cardIDs: ["queue"])
                ],
                importEvidence: evidence,
                visualDensity: .comfortable,
                screenPaging: true,
                appearance: .init(background: .slate, accent: .teal)
            )
            XCTAssertTrue(store.apply(try customized.encoded()))

            let savedCollection = try XCTUnwrap(defaults.data(forKey: ConfigurationStore.collectionStorageKey))
            let savedConfig = try XCTUnwrap(defaults.data(forKey: ConfigurationStore.storageKey))

            let invalidPayloads: [Data] = [
                Data("{".utf8),
                Data(#"{"version":2,"title":"Bad","columns":2,"cards":[]}"#.utf8),
                Data(#"{"version":1,"title":"Bad","columns":5,"cards":[]}"#.utf8),
                Data(#"{"version":1,"title":"Bad","columns":2,"cards":[{"id":"a","type":"hosts","density":"huge","binding":{"source":"beszel"}}]}"#.utf8),
                Data(#"{"version":1,"title":"Bad","columns":2,"cards":[{"id":"a","type":"hosts","binding":{"source":"beszel"}}],"sections":[{"id":"s","title":"Missing","cardIDs":[]}]}"#.utf8),
                Data(#"{"name":"Homarr","layouts":[{"id":"base","role":"base","columnCount":2}],"items":[]}"#.utf8),
                Data(repeating: 32, count: DashboardConfiguration.maximumStoredBytes + 1)
            ]

            for payload in invalidPayloads {
                XCTAssertFalse(store.apply(payload))
                XCTAssertNotNil(store.error)
                XCTAssertEqual(store.configuration, customized)
                XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollection)
                XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfig)
            }

            let staleConfirmation = store.importConfirmation(sourceGeneration: 1, authorizationRevision: 1)
            let replacement = try DashboardLayoutOwnership.migrateNative(.standard)
            XCTAssertFalse(store.applyImport(replacement, confirmation: staleConfirmation, sourceGeneration: 2, authorizationRevision: 1))
            XCTAssertNotNil(store.error)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollection)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfig)

            let downloaded = await store.load(from: "http://example.invalid/board.json")
            XCTAssertNil(downloaded)
            XCTAssertNotNil(store.error)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollection)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfig)

            let relaunched = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            XCTAssertEqual(relaunched.configuration, customized)
        }
    }

    @MainActor func testDisabledFeatureCardsPreservedAcrossUnrelatedNativeEditsAndReload() async throws {
        try await isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            let homarrCard = DashboardConfiguration.Card(
                id: "homarr-books",
                type: "statistics",
                title: "Books",
                binding: .init(source: "homarr:books", fieldKeys: ["loans"], fieldLabels: ["loans": "Checked out"]),
                density: .compact,
                capability: "homarrImport",
                notice: "Homarr import disabled",
                size: .small
            )
            let activityCard = DashboardConfiguration.Card(
                id: "agent-ops",
                type: "list",
                title: "Agents",
                binding: .init(source: "ops", fieldKeys: ["active"]),
                density: .standard,
                capability: "agentActivity"
            )
            let unknownCard = DashboardConfiguration.Card(
                id: "future-widget",
                type: "future",
                title: "Future",
                binding: .init(source: "future:v2"),
                capability: "futureFeature",
                notice: "Requires newer release"
            )
            let initial = DashboardConfiguration(
                title: "Mixed Board",
                columns: 2,
                cards: [
                    .init(id: "computers", type: "hosts", binding: .init(source: "beszel")),
                    homarrCard,
                    activityCard,
                    unknownCard
                ]
            )
            XCTAssertTrue(store.apply(try initial.encoded()))

            var draft = DashboardLayoutDraft(configuration: store.configuration)
            XCTAssertTrue(draft.setTitle("Updated Mixed Board"))
            XCTAssertTrue(draft.setColumns(3))
            XCTAssertTrue(draft.setVisualDensity(.compact))
            XCTAssertTrue(draft.setAppearance(.init(background: .midnight, accent: .purple)))
            XCTAssertTrue(draft.setScreenPaging(true))
            XCTAssertTrue(draft.setDensity(.detailed, cardID: "computers"))
            XCTAssertTrue(draft.addSection(id: "primary", title: "Primary"))
            XCTAssertTrue(store.apply(try draft.current.encoded()))

            let relaunched = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            XCTAssertEqual(relaunched.configuration.title, "Updated Mixed Board")
            XCTAssertEqual(relaunched.configuration.columns, 3)
            XCTAssertEqual(relaunched.configuration.resolvedVisualDensity, .compact)
            XCTAssertEqual(relaunched.configuration.resolvedAppearance, .init(background: .midnight, accent: .purple))
            XCTAssertTrue(relaunched.configuration.usesScreenPaging)
            XCTAssertEqual(relaunched.configuration.cards.first { $0.id == "computers" }?.presentationDensity, .detailed)
            XCTAssertEqual(relaunched.configuration.cards.first { $0.id == "homarr-books" }, homarrCard)
            XCTAssertEqual(relaunched.configuration.cards.first { $0.id == "agent-ops" }, activityCard)
            XCTAssertEqual(relaunched.configuration.cards.first { $0.id == "future-widget" }, unknownCard)

            XCTAssertNotNil(CapabilityPolicy.release.resolve(card: homarrCard, source: nil))
            XCTAssertNotNil(CapabilityPolicy.release.resolve(card: activityCard, source: nil))
            XCTAssertNotNil(CapabilityPolicy.release.resolve(card: unknownCard, source: nil))
        }
    }

    @MainActor func testDensityAppearancePagingAndFieldSelectionSurviveRelaunch() async throws {
        try await isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            var config = store.configuration
            config.columns = 4
            config.visualDensity = .compact
            config.appearance = .init(background: .slate, accent: .blue)
            config.screenPaging = true
            config.cards[0].density = .detailed
            config.cards[0].binding.fieldKeys = ["cpu", "memory"]
            config.cards[0].binding.fieldLabels = ["memory": "RAM"]
            config.sections = [.init(id: "main", title: "Main", cardIDs: ["computers"])]

            XCTAssertTrue(store.apply(try config.encoded()))

            let relaunched = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(relaunched.configuration, config)
            XCTAssertEqual(relaunched.configuration.columns, 4)
            XCTAssertEqual(relaunched.configuration.resolvedVisualDensity, .compact)
            XCTAssertEqual(relaunched.configuration.resolvedAppearance, .init(background: .slate, accent: .blue))
            XCTAssertTrue(relaunched.configuration.usesScreenPaging)
            XCTAssertEqual(relaunched.configuration.cards[0].presentationDensity, .detailed)
            XCTAssertEqual(relaunched.configuration.cards[0].binding.fieldKeys, ["cpu", "memory"])
            XCTAssertEqual(relaunched.configuration.cards[0].binding.fieldLabels, ["memory": "RAM"])
            XCTAssertEqual(relaunched.configuration.sections?.map(\.title), ["Main"])
        }
    }
}
