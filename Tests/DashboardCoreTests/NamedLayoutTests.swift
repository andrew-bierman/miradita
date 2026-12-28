import XCTest
@testable import DashboardCore

final class NamedLayoutTests: XCTestCase {
    @MainActor func testCardFieldsRejectEqualContentOtherLayoutWithoutWriting() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let card = DashboardConfiguration.Card(id: "queue", type: "statistics", binding: .init(source: "configured", fieldKeys: ["waiting"]))
            XCTAssertTrue(store.apply(try DashboardConfiguration(title: "A", cards: [card]).encoded()))
            let capturedID = store.activeLayoutID
            let selection = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["waiting"], fieldLabels: ["waiting": "My queue"]))
            XCTAssertTrue(store.duplicateLayout(id: capturedID, name: "Equal B"))
            let before = defaults.dictionaryRepresentation() as NSDictionary
            XCTAssertFalse(store.applyCardFields(selection, original: card, expectedLayoutID: capturedID))
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
            XCTAssertEqual(store.layouts.map { $0.configuration.cards[0].binding.fieldLabels }, [nil, nil])
            XCTAssertTrue(store.selectLayout(id: capturedID))
            XCTAssertTrue(store.applyCardFields(selection, original: card, expectedLayoutID: capturedID))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.configuration.cards[0].binding.fieldLabels, ["waiting": "My queue"])
            XCTAssertNil(restored.layouts.first { $0.id != capturedID }?.configuration.cards[0].binding.fieldLabels)
        }
    }

    @MainActor func testCardFieldsMergeUnrelatedCardChangesAndRejectChangedOrMissingTarget() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let card = DashboardConfiguration.Card(id: "target", type: "list", binding: .init(source: "configured"))
            let other = DashboardConfiguration.Card(id: "other", type: "list", binding: .init(source: "configured"))
            XCTAssertTrue(store.apply(try DashboardConfiguration(title: "Board", cards: [card, other]).encoded()))
            let capturedID = store.activeLayoutID
            let selection = CardFieldSelection(binding: .init(source: "configured", fieldLabels: ["row": "My row"]))
            var changed = store.configuration
            changed.cards[1].title = "Unrelated edit"
            changed.title = "Unrelated board title"
            XCTAssertTrue(store.apply(try changed.encoded()))
            // A live snapshot is deliberately not part of the commit contract.
            XCTAssertTrue(store.applyCardFields(selection, original: card, expectedLayoutID: capturedID))
            XCTAssertEqual(store.configuration.cards[1].title, "Unrelated edit")
            XCTAssertEqual(store.configuration.title, "Unrelated board title")
            XCTAssertNil(store.configuration.cards[0].binding.fieldKeys)
            XCTAssertEqual(store.configuration.cards[0].binding.fieldLabels, ["row": "My row"])
            XCTAssertNil(store.configuration.cards[1].binding.fieldLabels)
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.configuration, store.configuration)
            let keys = [ConfigurationStore.storageKey, ConfigurationStore.collectionStorageKey, ConfigurationStore.activeLayoutStorageKey, ConfigurationStore.legacyBackupStorageKey]
            let before = defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary
            XCTAssertFalse(store.applyCardFields(selection, original: card, expectedLayoutID: capturedID))
            XCTAssertEqual(defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary, before)
            var missing = card; missing.id = "missing"
            XCTAssertFalse(store.applyCardFields(selection, original: missing, expectedLayoutID: capturedID))
            XCTAssertEqual(defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary, before)
            var wrongSource = store.configuration.cards[0]; wrongSource.binding.source = "changed-source"
            XCTAssertFalse(store.applyCardFields(selection, original: wrongSource, expectedLayoutID: capturedID))
            XCTAssertEqual(defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary, before)
        }
    }

    @MainActor func testCardFieldsInvalidSelectionAndStorageFailurePreserveAllSavedBytes() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [], storageBudgetBytes: 128 * 1_024)
            let card = DashboardConfiguration.Card(id: "target", type: "statistics", binding: .init(source: "configured"))
            XCTAssertTrue(store.apply(try DashboardConfiguration(title: "Board", cards: [card]).encoded()))
            let keys = [ConfigurationStore.storageKey, ConfigurationStore.collectionStorageKey, ConfigurationStore.activeLayoutStorageKey, ConfigurationStore.legacyBackupStorageKey]
            let before = defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary
            let invalid = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["a", "a"]))
            XCTAssertFalse(store.applyCardFields(invalid, original: card, expectedLayoutID: store.activeLayoutID))
            XCTAssertEqual(defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary, before)
            defaults.set(Data(repeating: 1, count: 160 * 1_024), forKey: "retained-other-settings")
            let valid = CardFieldSelection(binding: .init(source: "configured", fieldKeys: [], fieldLabels: nil))
            XCTAssertFalse(store.applyCardFields(valid, original: card, expectedLayoutID: store.activeLayoutID))
            XCTAssertEqual(store.configuration.cards, [card])
            XCTAssertEqual(defaults.dictionaryRepresentation().filter { keys.contains($0.key) } as NSDictionary, before)
            XCTAssertEqual(valid.fieldKeys, [], "Failed save preserves the useful field draft")
            XCTAssertNotNil(store.error)
        }
    }

    @MainActor func testLiveSnapshotRefreshDoesNotInvalidateInheritedCardLabelSave() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let card = DashboardConfiguration.Card(id: "target", type: "statistics", binding: .init(source: "dynamic"))
            XCTAssertTrue(store.apply(try DashboardConfiguration(title: "Board", cards: [card]).encoded()))
            let capturedID = store.activeLayoutID
            let config = WidgetConfig(id: "dynamic", title: "Source", family: .statistics, source: "fixture", provenance: .fixture)
            let before = WidgetSnapshot(config: config, value: .statistics([.init(id: "old", label: "Old source", value: .number(0), unit: "jobs")]), sampledAt: Date(timeIntervalSince1970: 1))
            let options = try XCTUnwrap(CardFieldSelection.catalog(card: card, source: nil, snapshot: before))
            var draft = CardFieldSelection(binding: card.binding)
            XCTAssertTrue(draft.setLabel("My label", for: "old", options: options))
            let after = WidgetSnapshot(config: config, value: .statistics([.init(id: "new", label: "New source", value: .number(8), unit: "jobs")]), sampledAt: Date(timeIntervalSince1970: 2))
            var editingCard = card; editingCard.binding.fieldLabels = draft.fieldLabels
            let refreshed = try XCTUnwrap(CardFieldSelection.catalog(card: editingCard, source: nil, snapshot: after))
            XCTAssertEqual(refreshed.map(\.id), ["new", "old"])
            XCTAssertEqual(refreshed.map(\.isAvailable), [true, false])
            XCTAssertTrue(store.applyCardFields(draft, original: card, expectedLayoutID: capturedID))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertNil(restored.configuration.cards[0].binding.fieldKeys)
            XCTAssertEqual(restored.configuration.cards[0].binding.fieldLabels, ["old": "My label"])
            guard case .statistics(let rows) = CardFieldSelection(binding: restored.configuration.cards[0].binding).project(after.value, locale: Locale(identifier: "en_US")) else { return XCTFail("Expected statistics") }
            XCTAssertEqual(rows.map(\.id), ["new"])
            XCTAssertEqual(rows.map(\.label), ["New source"])
            XCTAssertEqual(rows.map(\.value), [.number(8)])
            guard case .statistics(let originalRows) = before.value else { return XCTFail("Expected statistics") }
            XCTAssertEqual(originalRows.map(\.label), ["Old source"])
        }
    }

    @MainActor private func isolated(_ body: (UserDefaults) throws -> Void) rethrows {
        let suite = "NamedLayoutTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @MainActor func testMigrationKeepsOriginalBytesAndEvidenceAndIdentity() throws {
        try isolated { defaults in
            let original = Data(#"{ "version":1, "title":"Legacy", "columns":2, "cards":[] }"#.utf8)
            defaults.set(original, forKey: ConfigurationStore.storageKey)
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(store.layouts.count, 1)
            XCTAssertEqual(store.layouts.first?.name, "Everyday")
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), original)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.legacyBackupStorageKey), original)
            let next = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(next.activeLayoutID, store.activeLayoutID)
            XCTAssertEqual(next.configuration, store.configuration)
            XCTAssertTrue(store.renameLayout(id: store.activeLayoutID, name: "My room"))
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.legacyBackupStorageKey), original)
            let collection = try DashboardLayoutCollection.decode(XCTUnwrap(defaults.data(forKey: ConfigurationStore.collectionStorageKey)))
            XCTAssertEqual(collection.layouts.first?.name, "My room")
        }
    }

    @MainActor func testCRUDIsolationSelectionAndLastLayoutSafety() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let everyday = store.activeLayoutID
            let board = DashboardConfiguration(title: "Provider board", cards: [.init(id: "provider", type: "statistics", binding: .init(source: "connection-id"))])
            XCTAssertTrue(store.apply(try board.encoded()))
            XCTAssertTrue(store.duplicateLayout(id: everyday, name: "Kitchen Sink"))
            let kitchen = store.activeLayoutID
            XCTAssertNotEqual(kitchen, everyday)
            XCTAssertEqual(store.configuration.cards.first?.binding.source, "connection-id")
            var modified = store.configuration
            modified.title = "Tests"
            XCTAssertTrue(store.apply(try modified.encoded(), expectedLayoutID: kitchen))
            XCTAssertTrue(store.selectLayout(id: everyday))
            XCTAssertEqual(store.configuration, board)
            XCTAssertFalse(store.apply(try modified.encoded(), expectedLayoutID: kitchen))
            XCTAssertEqual(store.configuration, board)
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).activeLayoutID, everyday)
            XCTAssertTrue(store.renameLayout(id: kitchen, name: "Acceptance"))
            XCTAssertFalse(store.renameLayout(id: kitchen, name: "everyday"))
            XCTAssertTrue(store.deleteLayout(id: everyday))
            XCTAssertEqual(store.activeLayoutID, kitchen)
            XCTAssertEqual(store.configuration, modified)
            XCTAssertFalse(store.deleteLayout(id: kitchen))
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).layouts.count, 1)
        }
    }

    @MainActor func testImportedEvidenceSurvivesMigrationDuplicationAndRelaunch() throws {
        try isolated { defaults in
            let source = Data(#"[{"name":"Services","services":[{"name":"Unknown service","widget":{"type":"future","nested":[1,2,3]}}]}]"#.utf8)
            let board = try OperationalClient.decodeConfiguredBoardPreview(source, deployment: .empty).configuration
            XCTAssertNotNil(board.importEvidence)
            let original = try board.encoded()
            defaults.set(original, forKey: ConfigurationStore.storageKey)
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertTrue(store.duplicateLayout(id: store.activeLayoutID, name: "Inspection"))
            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.layouts.map(\.configuration.importEvidence), [board.importEvidence, board.importEvidence])
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.legacyBackupStorageKey), original)
        }
    }

    @MainActor func testConflictReloadThenFreshEditPreservesNewerLayout() throws {
        try isolated { defaults in
            let first = ConfigurationStore(defaults: defaults, arguments: [])
            let stale = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertTrue(first.createLayout(name: "Newer"))
            XCTAssertFalse(stale.apply(try DashboardConfiguration.showcase.encoded()))
            XCTAssertTrue(stale.reloadSavedLayouts())
            XCTAssertEqual(stale.activeLayoutID, first.activeLayoutID)
            XCTAssertTrue(stale.renameLayout(id: stale.activeLayoutID, name: "Recovered"))
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).layouts.map(\.name), ["Everyday", "Recovered"])
        }
    }

    @MainActor func testCorruptCollectionPreservedAndCannotBeOverwritten() throws {
        try isolated { defaults in
            let original = Data(#"{"version":99,"layouts":[]}"#.utf8)
            defaults.set(original, forKey: ConfigurationStore.collectionStorageKey)
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertNotNil(store.error)
            XCTAssertFalse(store.apply(try DashboardConfiguration.showcase.encoded()))
            XCTAssertFalse(store.createLayout(name: "New"))
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), original)
            XCTAssertNotNil(ConfigurationStore(defaults: defaults, arguments: []).error)
        }
    }

    @MainActor func testConcurrentStoreCannotOverwriteCollectionOrActiveLayout() throws {
        try isolated { defaults in
            let first = ConfigurationStore(defaults: defaults, arguments: [])
            let stale = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertTrue(first.createLayout(name: "Second"))
            let saved = defaults.data(forKey: ConfigurationStore.collectionStorageKey)
            XCTAssertFalse(stale.apply(try DashboardConfiguration.showcase.encoded()))
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), saved)
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).activeLayoutID, first.activeLayoutID)
        }
    }

    @MainActor func testExplicitCollectionLimitsAndUnknownSelection() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            for index in 1..<DashboardLayoutCollection.maximumLayouts {
                XCTAssertTrue(store.createLayout(name: "Layout \(index)"))
            }
            let saved = defaults.data(forKey: ConfigurationStore.collectionStorageKey)
            XCTAssertFalse(store.createLayout(name: "Overflow"))
            XCTAssertFalse(store.renameLayout(id: store.activeLayoutID, name: " "))
            XCTAssertFalse(store.selectLayout(id: "missing"))
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), saved)
            XCTAssertThrowsError(try DashboardLayoutCollection.decode(Data(repeating: 0, count: DashboardLayoutCollection.maximumBytes + 1)))
        }
    }
    @MainActor func testTVOSAggregateBudgetRejectsDuplicateWithoutChangingAnySavedBytes() throws {
        try isolated { defaults in
            defaults.set(Data(repeating: 7, count: 80 * 1_024), forKey: "other-retained-settings")
            let keys = (0..<32).map { "field\($0)" }
            let labels = Dictionary(uniqueKeysWithValues: keys.map { ($0, String(repeating: "v", count: 120)) })
            let cards = (0..<32).map { index in
                DashboardConfiguration.Card(id: "card\(index)", type: "statistics", binding: .init(source: "synthetic", fieldKeys: keys, fieldLabels: labels))
            }
            let board = DashboardConfiguration(title: "Synthetic allowed layout", cards: cards)
            XCTAssertLessThan(try board.encoded().count, DashboardConfiguration.maximumBytes)
            let store = ConfigurationStore(defaults: defaults, arguments: [], storageBudgetBytes: UserDefaultsStorageBudget.tvOSMaximumBytes)
            XCTAssertTrue(store.apply(try board.encoded()))
            let originalID = store.activeLayoutID
            let names = [ConfigurationStore.storageKey, ConfigurationStore.collectionStorageKey,
                         ConfigurationStore.activeLayoutStorageKey, ConfigurationStore.legacyBackupStorageKey,
                         "other-retained-settings"]
            let before = defaults.dictionaryRepresentation().filter { names.contains($0.key) }
            XCTAssertFalse(store.duplicateLayout(id: originalID, name: "Must not overflow TV defaults"))
            XCTAssertEqual(store.layouts.count, 1)
            XCTAssertEqual(store.activeLayoutID, originalID)
            XCTAssertEqual(store.configuration, board)
            XCTAssertNotNil(store.error)
            let after = defaults.dictionaryRepresentation().filter { names.contains($0.key) }
            XCTAssertTrue(NSDictionary(dictionary: before).isEqual(to: after))
        }
    }

    @MainActor func testTVOSMigrationBudgetRejectsAllWritesButKeepsLegacyLayoutUsable() throws {
        try isolated { defaults in
            let keys = (0..<32).map { "field\($0)" }
            let labels = Dictionary(uniqueKeysWithValues: keys.map { ($0, String(repeating: "v", count: 120)) })
            let board = DashboardConfiguration(title: "Existing board", cards: (0..<32).map {
                .init(id: "card\($0)", type: "statistics", binding: .init(source: "synthetic", fieldKeys: keys, fieldLabels: labels))
            })
            let original = try board.encoded()
            defaults.set(original, forKey: ConfigurationStore.storageKey)
            defaults.set(Data(repeating: 8, count: 220 * 1_024), forKey: "other-retained-settings")
            let before = defaults.dictionaryRepresentation()
            let store = ConfigurationStore(defaults: defaults, arguments: [], storageBudgetBytes: UserDefaultsStorageBudget.tvOSMaximumBytes)
            XCTAssertTrue(NSDictionary(dictionary: before).isEqual(to: defaults.dictionaryRepresentation()))
            XCTAssertNil(defaults.object(forKey: ConfigurationStore.collectionStorageKey))
            XCTAssertNil(defaults.object(forKey: ConfigurationStore.activeLayoutStorageKey))
            XCTAssertNil(defaults.object(forKey: ConfigurationStore.legacyBackupStorageKey))
            XCTAssertEqual(store.configuration, board)
            XCTAssertEqual(store.layouts.count, 1)
            XCTAssertTrue(store.error?.contains("full") == true)
            // Reducing the proposed board is a supported recovery, not a corrupt-collection lockout.
            XCTAssertTrue(store.apply(try DashboardConfiguration.standard.encoded()))
            XCTAssertNil(store.error)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.legacyBackupStorageKey), original)
            XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: [], storageBudgetBytes: UserDefaultsStorageBudget.tvOSMaximumBytes).configuration, .standard)
        }
    }

    @MainActor func testTVOSInvalidActiveIdentityRecoveryPreflightsBeforeWritingAndCanRetry() throws {
        try isolated { defaults in
            let layout = NamedDashboardLayout(id: "saved", name: "Everyday", configuration: .standard)
            defaults.set(try DashboardLayoutCollection(layouts: [layout]).encoded(), forKey: ConfigurationStore.collectionStorageKey)
            defaults.set("missing", forKey: ConfigurationStore.activeLayoutStorageKey)
            defaults.set(Data(repeating: 9, count: 160 * 1_024), forKey: "other-retained-settings")
            let before = defaults.dictionaryRepresentation()
            let store = ConfigurationStore(defaults: defaults, arguments: [], storageBudgetBytes: 128 * 1_024)
            XCTAssertTrue(NSDictionary(dictionary: before).isEqual(to: defaults.dictionaryRepresentation()))
            XCTAssertEqual(store.activeLayoutID, "saved")
            XCTAssertEqual(store.configuration, .standard)
            XCTAssertTrue(store.error?.contains("full") == true)
            // Rejected preference correction must not falsely create a concurrent-window conflict.
            defaults.removeObject(forKey: "other-retained-settings")
            XCTAssertTrue(store.renameLayout(id: "saved", name: "Recovered"))
            XCTAssertEqual(defaults.string(forKey: ConfigurationStore.activeLayoutStorageKey), "saved")
            XCTAssertNil(store.error)
        }
    }

    @MainActor func testTVOSValidExistingCollectionLoadsWithoutWritingAnOverBudgetDomain() throws {
        try isolated { defaults in
            let layout = NamedDashboardLayout(id: "saved", name: "Everyday", configuration: .standard)
            defaults.set(try DashboardLayoutCollection(layouts: [layout]).encoded(), forKey: ConfigurationStore.collectionStorageKey)
            defaults.set("saved", forKey: ConfigurationStore.activeLayoutStorageKey)
            defaults.set(Data(repeating: 3, count: 40 * 1_024), forKey: "other-retained-settings")
            let before = defaults.dictionaryRepresentation()
            let store = ConfigurationStore(defaults: defaults, arguments: [], storageBudgetBytes: 20 * 1_024)
            XCTAssertEqual(store.configuration, .standard)
            XCTAssertNil(store.error)
            XCTAssertTrue(NSDictionary(dictionary: before).isEqual(to: defaults.dictionaryRepresentation()))
            XCTAssertFalse(store.createLayout(name: "Cannot fit"))
            XCTAssertTrue(store.error?.contains("full") == true)
            XCTAssertTrue(NSDictionary(dictionary: before).isEqual(to: defaults.dictionaryRepresentation()))
        }
    }

    @MainActor func testTVOSBudgetRejectionOnApplyPreservesExistingLayoutAndReadableError() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [], storageBudgetBytes: 20 * 1_024)
            defaults.set(Data(repeating: 1, count: 40 * 1_024), forKey: "other-retained-settings")
            let before = defaults.dictionaryRepresentation()
            XCTAssertFalse(store.apply(try DashboardConfiguration.showcase.encoded()))
            XCTAssertTrue(store.error?.contains("full") == true)
            XCTAssertEqual(store.configuration, .standard)
            XCTAssertTrue(NSDictionary(dictionary: before).isEqual(to: defaults.dictionaryRepresentation()))
        }
    }

    @MainActor func testKitchenSinkLayoutCreationAndEverydayIsolation() throws {
        try isolated { defaults in
            let demoPolicy = try CapabilityPolicy(enabled: [.beszel, .healthyDemo])
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: demoPolicy)
            let everydayID = store.activeLayoutID
            let everydayBoard = DashboardConfiguration(
                title: "My Everyday Board",
                columns: 2,
                cards: [.init(id: "computers", type: "hosts", binding: .init(source: "beszel"))]
            )
            XCTAssertTrue(store.apply(try everydayBoard.encoded()))

            XCTAssertTrue(store.createKitchenSinkLayout())
            let kitchenSinkID = store.activeLayoutID
            XCTAssertNotEqual(kitchenSinkID, everydayID)
            XCTAssertEqual(store.layouts.map(\.name), ["Everyday", "Kitchen Sink"])
            XCTAssertEqual(store.configuration, .showcase)

            var editedKitchenSink = store.configuration
            editedKitchenSink.title = "Acceptance Sandbox"
            XCTAssertTrue(store.apply(try editedKitchenSink.encoded(), expectedLayoutID: kitchenSinkID))

            XCTAssertTrue(store.selectLayout(id: everydayID))
            XCTAssertEqual(store.configuration, everydayBoard)

            let restored = ConfigurationStore(defaults: defaults, arguments: [], policy: demoPolicy)
            XCTAssertEqual(restored.activeLayoutID, everydayID)
            XCTAssertEqual(restored.configuration, everydayBoard)
            XCTAssertEqual(restored.layouts.first { $0.id == kitchenSinkID }?.configuration, editedKitchenSink)
        }

        try isolated { defaults in
            let restrictedPolicy = try CapabilityPolicy(enabled: [.beszel])
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: restrictedPolicy)
            let before = defaults.dictionaryRepresentation() as NSDictionary
            XCTAssertFalse(store.createKitchenSinkLayout())
            XCTAssertNotNil(store.error)
            XCTAssertEqual(store.layouts.count, 1)
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)
        }
    }

    @MainActor func testDeletingNonActiveLayoutKeepsActiveSelectionAndConfiguration() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let everydayID = store.activeLayoutID
            let everydayBoard = DashboardConfiguration(
                title: "Calm Home",
                cards: [.init(id: "computers", type: "hosts", binding: .init(source: "beszel"))]
            )
            XCTAssertTrue(store.apply(try everydayBoard.encoded()))
            XCTAssertTrue(store.createLayout(name: "Disposable"))
            let disposableID = store.activeLayoutID
            XCTAssertTrue(store.selectLayout(id: everydayID))

            XCTAssertTrue(store.deleteLayout(id: disposableID))
            XCTAssertEqual(store.activeLayoutID, everydayID)
            XCTAssertEqual(store.configuration, everydayBoard)
            XCTAssertEqual(store.layouts.map(\.id), [everydayID])

            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.activeLayoutID, everydayID)
            XCTAssertEqual(restored.configuration, everydayBoard)
        }
    }

    @MainActor func testDuplicateLayoutIsolatesSectionsDensityAndAppearance() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [])
            let originalID = store.activeLayoutID
            let originalBoard = DashboardConfiguration(
                title: "Everyday",
                columns: 2,
                cards: [
                    .init(id: "computers", type: "hosts", binding: .init(source: "beszel")),
                    .init(id: "books", type: "statistics", binding: .init(source: "demo:audiobookshelf"))
                ],
                sections: [
                    .init(id: "infra", title: "Infrastructure", cardIDs: ["computers"]),
                    .init(id: "media", title: "Media", cardIDs: ["books"])
                ],
                visualDensity: .compact,
                screenPaging: false,
                appearance: .init(background: .slate, accent: .teal)
            )
            XCTAssertTrue(store.apply(try originalBoard.encoded()))
            XCTAssertTrue(store.duplicateLayout(id: originalID, name: "Kitchen Sink"))
            let copyID = store.activeLayoutID

            var mutated = store.configuration
            mutated.columns = 4
            mutated.sections = [.init(id: "all", title: "All", cardIDs: ["books", "computers"])]
            mutated.visualDensity = .comfortable
            mutated.screenPaging = true
            mutated.appearance = .init(background: .midnight, accent: .purple)
            XCTAssertTrue(store.apply(try mutated.encoded(), expectedLayoutID: copyID))

            XCTAssertTrue(store.selectLayout(id: originalID))
            XCTAssertEqual(store.configuration, originalBoard)

            let restored = ConfigurationStore(defaults: defaults, arguments: [])
            XCTAssertEqual(restored.layouts.first { $0.id == originalID }?.configuration, originalBoard)
            XCTAssertEqual(restored.layouts.first { $0.id == copyID }?.configuration, mutated)
        }
    }

}
