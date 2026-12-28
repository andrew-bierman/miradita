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

    @MainActor func testHostMetricsLabelsCardOrderSectionsAndChartsSurviveReloadAndRelaunch() async throws {
        try await isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            let board = DashboardConfiguration(
                title: "Living Room",
                columns: 4,
                cards: [
                    .init(
                        id: "queue",
                        type: "statistics",
                        title: "Queue",
                        binding: .init(source: "configured:queue", fieldKeys: ["waiting", "running"], fieldLabels: ["waiting": "Queued"]),
                        density: .compact,
                        size: .small
                    ),
                    .init(
                        id: "computers",
                        type: "hosts",
                        title: "Servers",
                        binding: .init(source: "beszel", hostId: "host-a", fieldKeys: ["cpu", "load", "memory"], fieldLabels: ["memory": "RAM"]),
                        density: .detailed,
                        size: .large
                    ),
                    .init(
                        id: "chart",
                        type: "hostChart",
                        title: "CPU history",
                        binding: .init(source: "beszel", hostId: "host-a"),
                        chart: .init(seriesID: "cpu", style: .area),
                        size: .medium
                    )
                ],
                sections: [
                    .init(id: "apps", title: "Apps", cardIDs: ["queue"]),
                    .init(id: "infra", title: "Infrastructure", cardIDs: ["chart", "computers"])
                ],
                visualDensity: .comfortable,
                screenPaging: true,
                appearance: .init(background: .midnight, accent: .teal)
            )
            XCTAssertTrue(store.apply(try board.encoded()))
            let savedCollection = defaults.data(forKey: ConfigurationStore.collectionStorageKey)
            let savedConfiguration = defaults.data(forKey: ConfigurationStore.storageKey)
            XCTAssertNotNil(savedCollection)
            XCTAssertNotNil(savedConfiguration)

            // Dismissing Settings / reloading the stored collection must not rewrite or lose selections.
            XCTAssertTrue(store.reloadSavedLayouts())
            XCTAssertEqual(store.configuration, board)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollection)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfiguration)

            // A fresh store models background termination and relaunch from the same device storage.
            let relaunched = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            XCTAssertEqual(relaunched.configuration, board)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollection)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfiguration)
            XCTAssertEqual(relaunched.configuration.cards.map(\.id), ["queue", "computers", "chart"])
            XCTAssertEqual(relaunched.configuration.sections?.map(\.id), ["apps", "infra"])
            XCTAssertEqual(relaunched.configuration.sections?.map(\.cardIDs), [["queue"], ["chart", "computers"]])
            XCTAssertEqual(relaunched.configuration.cards[0].binding.fieldKeys, ["waiting", "running"])
            XCTAssertEqual(relaunched.configuration.cards[0].binding.fieldLabels, ["waiting": "Queued"])
            XCTAssertEqual(relaunched.configuration.cards[1].binding.hostId, "host-a")
            XCTAssertEqual(relaunched.configuration.cards[1].binding.fieldKeys, ["cpu", "load", "memory"])
            XCTAssertEqual(relaunched.configuration.cards[1].binding.fieldLabels, ["memory": "RAM"])
            XCTAssertEqual(relaunched.configuration.cards[1].size, .large)
            XCTAssertEqual(relaunched.configuration.cards[1].presentationDensity, .detailed)
            XCTAssertEqual(relaunched.configuration.cards[2].chart, .init(seriesID: "cpu", style: .area))
            XCTAssertEqual(relaunched.configuration.columns, 4)
            XCTAssertEqual(relaunched.configuration.resolvedVisualDensity, .comfortable)
            XCTAssertEqual(relaunched.configuration.resolvedAppearance, .init(background: .midnight, accent: .teal))
            XCTAssertTrue(relaunched.configuration.usesScreenPaging)
        }
    }

    @MainActor func testUnavailableStaleAndCrossObjectInvalidSourceUpdatesPreserveCustomization() async throws {
        try await isolated { defaults in
            let boardURL = try XCTUnwrap(URL(string: "https://example.invalid/board"))
            let connection = try SourceLayoutConnection(provider: "homepage", boardURL: boardURL)
            let sourceEntity = SourceLayoutBaseline.Card(
                id: "wire-queue",
                identity: .binding("queue"),
                card: .init(id: "wire-queue", type: "statistics", title: "Queue", binding: .init(source: "configured:queue"))
            )
            let baseline = SourceLayoutBaseline(connection: connection, cards: [sourceEntity])
            let nativeCard = DashboardConfiguration.Card(
                id: "native-queue",
                type: "statistics",
                title: "My Queue",
                binding: .init(source: "configured:queue", fieldKeys: ["waiting"], fieldLabels: ["waiting": "Queued"]),
                density: .compact,
                size: .large
            )
            let configuration = DashboardConfiguration(
                title: "Personal",
                columns: 3,
                cards: [nativeCard],
                sections: [.init(id: "main", title: "My Main", cardIDs: ["native-queue"])]
            )
            var ownership = DashboardLayoutOwnership(baseline: baseline, cardMappings: ["wire-queue": "native-queue"])
            ownership.overrides.title = .set("Personal")
            ownership.overrides.sectionTitles["main"] = "My Main"
            ownership.overrides.cards["native-queue"] = .init()
            ownership.overrides.cards["native-queue"]?.title = .set("My Queue")
            ownership.overrides.cards["native-queue"]?.binding = .set(nativeCard.binding)
            ownership.overrides.cards["native-queue"]?.size = .set(.large)
            ownership.overrides.cards["native-queue"]?.density = .set(.compact)
            let owned = DashboardOwnedLayout(configuration: configuration, ownership: ownership)

            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            XCTAssertTrue(store.applyImport(owned, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
            let savedCollection = defaults.data(forKey: ConfigurationStore.collectionStorageKey)
            let savedConfiguration = defaults.data(forKey: ConfigurationStore.storageKey)

            // An unavailable source must not advance the baseline or remove imported/customized content.
            XCTAssertThrowsError(try DashboardLayoutReconciliation.prepare(current: store.ownedLayout, update: .unavailable)) { error in
                XCTAssertEqual(error as? DashboardOwnershipError, .unavailableSource)
            }
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollection)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfiguration)

            let renamedEntity = SourceLayoutBaseline.Card(
                id: "wire-queue-2",
                identity: .binding("queue"),
                card: .init(id: "wire-queue-2", type: "statistics", title: "Queue renamed", binding: .init(source: "configured:queue"))
            )
            let updatedBaseline = SourceLayoutBaseline(connection: connection, cards: [renamedEntity])
            let preview = try DashboardLayoutReconciliation.prepare(current: store.ownedLayout, update: .available(updatedBaseline))
            XCTAssertTrue(preview.conflicts.isEmpty)
            let resolved = try DashboardLayoutResolver.resolve(preview)
            XCTAssertEqual(resolved.configuration.title, "Personal")
            XCTAssertEqual(resolved.configuration.columns, 3)
            XCTAssertEqual(resolved.configuration.cards, [nativeCard])
            XCTAssertEqual(resolved.configuration.sections, [.init(id: "main", title: "My Main", cardIDs: ["native-queue"])])
            XCTAssertEqual(resolved.ownership.baseline?.cards.map(\.id), ["wire-queue-2"])

            // A stale preview confirmation cannot commit and leaves every saved byte intact.
            let previewed = store.importConfirmation(sourceGeneration: 2, authorizationRevision: 4)
            XCTAssertFalse(store.applyImport(resolved, confirmation: previewed, sourceGeneration: 2, authorizationRevision: 5))
            XCTAssertEqual(store.error, DashboardOwnershipError.stalePreview.localizedDescription)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollection)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfiguration)

            // A structurally invalid ownership candidate is rejected before any write.
            var orphaned = store.ownedLayout
            orphaned.ownership.missingSourceCards["orphan"] = .init(connection: connection, card: renamedEntity)
            XCTAssertFalse(store.applyImport(orphaned, confirmation: store.importConfirmation(sourceGeneration: 2, authorizationRevision: 4),
                                             sourceGeneration: 2, authorizationRevision: 4))
            XCTAssertEqual(store.error, DashboardOwnershipError.invalid.localizedDescription)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollection)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfiguration)

            XCTAssertTrue(store.applyImport(resolved, confirmation: previewed, sourceGeneration: 2, authorizationRevision: 4))
            let relaunched = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            XCTAssertEqual(relaunched.configuration, resolved.configuration)
            XCTAssertEqual(relaunched.ownedLayout, resolved)
            XCTAssertEqual(relaunched.ownedLayout.ownership.baseline?.cards.map(\.id), ["wire-queue-2"])
        }
    }

    @MainActor func testStaleResetCannotDiscardCustomizationAndConfirmedResetReplacesOnlyActiveLayout() async throws {
        try await isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            let customized = DashboardConfiguration(
                title: "Customized",
                columns: 4,
                cards: [
                    .init(id: "computers", type: "hosts", title: "Servers",
                          binding: .init(source: "beszel", fieldKeys: ["cpu", "memory"], fieldLabels: ["memory": "RAM"]),
                          density: .detailed, size: .large),
                    .init(id: "queue", type: "statistics", title: "Queue",
                          binding: .init(source: "configured:queue", fieldKeys: ["waiting"], fieldLabels: ["waiting": "Queued"]),
                          density: .compact, size: .small)
                ],
                sections: [.init(id: "main", title: "Main", cardIDs: ["computers", "queue"])],
                visualDensity: .comfortable,
                screenPaging: true,
                appearance: .init(background: .slate, accent: .purple)
            )
            XCTAssertTrue(store.apply(try customized.encoded()))
            var appearanceDraft = DashboardLayoutDraft(configuration: store.configuration)
            XCTAssertTrue(appearanceDraft.resetAppearance())
            XCTAssertNil(appearanceDraft.current.appearance)
            XCTAssertNil(appearanceDraft.current.visualDensity)
            XCTAssertEqual(appearanceDraft.current.cards, customized.cards)
            XCTAssertEqual(appearanceDraft.current.sections, customized.sections)
            XCTAssertEqual(appearanceDraft.current.columns, customized.columns)
            XCTAssertTrue(appearanceDraft.current.usesScreenPaging)
            let activeID = store.activeLayoutID
            let secondary = DashboardConfiguration(
                title: "Secondary",
                columns: 1,
                cards: [.init(id: "secondary", type: "list", binding: .init(source: "secondary"))]
            )
            XCTAssertTrue(store.createLayout(name: "Secondary", configuration: secondary))
            let secondaryID = store.activeLayoutID
            XCTAssertNotEqual(activeID, secondaryID)
            XCTAssertTrue(store.selectLayout(id: activeID))

            let staleReset = store.importConfirmation(sourceGeneration: 10, authorizationRevision: 3)
            let reset = try DashboardLayoutOwnership.migrateNative(.standard)
            var edited = store.configuration
            edited.title = "Customized Again"
            XCTAssertTrue(store.apply(try edited.encoded(), expectedLayoutID: activeID))
            let editedCollection = defaults.data(forKey: ConfigurationStore.collectionStorageKey)
            let editedConfiguration = defaults.data(forKey: ConfigurationStore.storageKey)

            XCTAssertFalse(store.applyImport(reset, confirmation: staleReset, sourceGeneration: 10, authorizationRevision: 3))
            XCTAssertEqual(store.error, DashboardOwnershipError.stalePreview.localizedDescription)
            XCTAssertEqual(store.configuration, edited)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), editedCollection)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), editedConfiguration)

            let confirmedReset = store.importConfirmation(sourceGeneration: 11, authorizationRevision: 4)
            XCTAssertTrue(store.applyImport(reset, confirmation: confirmedReset, sourceGeneration: 11, authorizationRevision: 4))
            XCTAssertEqual(store.configuration, .standard)
            let relaunched = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            XCTAssertEqual(relaunched.activeLayoutID, activeID)
            XCTAssertEqual(relaunched.configuration, .standard)
            XCTAssertEqual(relaunched.layouts.first { $0.id == secondaryID }?.configuration, secondary)
        }
    }

    @MainActor func testDisabledHomarrImportAndKitchenSinkPreserveSavedCustomizationBytes() async throws {
        try await isolated { defaults in
            let fullStore = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
            let homarrCard = DashboardConfiguration.Card(
                id: "homarr-books",
                type: "statistics",
                title: "Books",
                binding: .init(source: "homarr:books", fieldKeys: ["loans"], fieldLabels: ["loans": "Checked out"]),
                density: .compact,
                capability: "homarrImport",
                size: .small
            )
            let board = DashboardConfiguration(
                title: "Preserved",
                columns: 3,
                cards: [
                    .init(id: "computers", type: "hosts", title: "Servers",
                          binding: .init(source: "beszel", fieldKeys: ["cpu", "memory"], fieldLabels: ["memory": "RAM"]),
                          density: .detailed, size: .large),
                    homarrCard
                ],
                sections: [.init(id: "main", title: "Main", cardIDs: ["computers", "homarr-books"])],
                appearance: .init(background: .midnight, accent: .teal)
            )
            XCTAssertTrue(fullStore.apply(try board.encoded()))

            let restrictedPolicy = try CapabilityPolicy(enabled: [.beszel])
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: restrictedPolicy)
            XCTAssertEqual(store.configuration, board)
            let keys = [ConfigurationStore.storageKey, ConfigurationStore.collectionStorageKey,
                        ConfigurationStore.activeLayoutStorageKey, ConfigurationStore.legacyBackupStorageKey]
            let before = defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary

            XCTAssertFalse(store.apply(Data(#"{"name":"Homarr","layouts":[],"items":[]}"#.utf8)))
            XCTAssertEqual(store.error, ConfigurationError.featureUnavailable("Homarr import is unavailable in this build. Existing native configurations are preserved.").localizedDescription)
            XCTAssertFalse(store.createKitchenSinkLayout())
            XCTAssertEqual(store.error, ConfigurationError.featureUnavailable("Kitchen Sink layout is unavailable in this build. Existing native configurations are preserved.").localizedDescription)

            let after = defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary
            XCTAssertTrue(before.isEqual(to: after))
            XCTAssertEqual(store.configuration, board)
            XCTAssertEqual(store.layouts.map(\.configuration), [board])
            let reason = try XCTUnwrap(restrictedPolicy.resolve(card: homarrCard, source: nil))
            XCTAssertTrue(reason.contains("Homarr import"))
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: [], policy: restrictedPolicy).configuration, board)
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
