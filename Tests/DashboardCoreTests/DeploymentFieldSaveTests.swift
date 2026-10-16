import XCTest
@testable import DashboardCore

final class DeploymentFieldSaveTests: XCTestCase {
    private func deployment() -> DeploymentConfiguration {
        let first = OperationalSource(id: "first", title: "First", presentation: .statistics,
            endpoint: URL(string: "https://example.invalid/first")!, fields: [.init(key: "before", label: "Before")])
        let second = OperationalSource(id: "second", title: "Second", presentation: .list,
            endpoint: URL(string: "https://example.invalid/second")!, fields: [.init(key: "status", label: "Status")])
        return .init(boardURL: URL(string: "https://example.invalid/board")!, sources: [first, second])
    }

    @MainActor func testSaveFieldsPersistsOnlyTargetFields() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = DeploymentStore(defaults: defaults, arguments: [])
        let original = deployment()
        XCTAssertTrue(store.apply(try original.encoded()))
        let path = try SourceFieldPath(components: [.key("nested"), .key("count")])
        let fields = [OperationalField(key: "stable-field", label: "Count", kind: .number, path: path)]
        XCTAssertTrue(store.saveFields(expectedSource: original.sources[0], fields: fields))
        var expected = original
        expected.sources[0].fields = fields
        XCTAssertEqual(store.configuration.sources, expected.sources)
        XCTAssertEqual(store.configuration.boardURL, original.boardURL)
        XCTAssertEqual(store.generation, 2)
        let restored = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertEqual(restored.configuration.sources, expected.sources)
        XCTAssertEqual(restored.configuration.boardURL, original.boardURL)
    }

    @MainActor func testInvalidAndMissingSourceKeepBytesAndGeneration() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = DeploymentStore(defaults: defaults, arguments: [])
        let original = deployment()
        XCTAssertTrue(store.apply(try original.encoded()))
        let bytes = defaults.data(forKey: DeploymentStore.storageKey)
        XCTAssertFalse(store.saveFields(expectedSource: original.sources[0], fields: []))
        var absent = original.sources[0]; absent.id = "absent"
        XCTAssertFalse(store.saveFields(expectedSource: absent, fields: original.sources[0].fields))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), bytes)
        XCTAssertEqual(store.configuration.sources, original.sources)
        XCTAssertEqual(store.generation, 1)
        XCTAssertNotNil(store.error)
    }

    @MainActor func testMalformedOrDeletedStorageCannotBeOverwrittenByStaleStore() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = DeploymentStore(defaults: defaults, arguments: [])
        let original = deployment()
        XCTAssertTrue(store.apply(try original.encoded()))
        let invalid = Data("private-invalid".utf8)
        defaults.set(invalid, forKey: DeploymentStore.storageKey)
        XCTAssertFalse(store.saveFields(expectedSource: original.sources[0], fields: original.sources[0].fields))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), invalid)
        XCTAssertFalse(store.error?.contains("private-invalid") ?? true)
        defaults.removeObject(forKey: DeploymentStore.storageKey)
        XCTAssertFalse(store.saveFields(expectedSource: original.sources[0], fields: original.sources[0].fields))
        XCTAssertNil(defaults.object(forKey: DeploymentStore.storageKey))
        XCTAssertEqual(store.generation, 1)
    }

    @MainActor func testConcurrentUnrelatedChangesPreservedButChangedTargetRejected() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = DeploymentStore(defaults: defaults, arguments: [])
        let original = deployment()
        var latest = original
        XCTAssertTrue(store.apply(try latest.encoded()))
        latest.boardURL = URL(string: "https://example.invalid/new-board")!
        latest.sources[1].title = "Updated second"
        defaults.set(try latest.encoded(), forKey: DeploymentStore.storageKey)
        let fields = [OperationalField(key: "after", label: "After")]
        XCTAssertTrue(store.saveFields(expectedSource: original.sources[0], fields: fields))
        XCTAssertEqual(store.configuration.boardURL, latest.boardURL)
        XCTAssertEqual(store.configuration.sources[1], latest.sources[1])
        latest = store.configuration
        let secondDraftOrigin = latest.sources[0]
        latest.sources[0].endpoint = URL(string: "https://example.invalid/changed")!
        let bytes = try latest.encoded()
        defaults.set(bytes, forKey: DeploymentStore.storageKey)
        XCTAssertFalse(store.saveFields(expectedSource: secondDraftOrigin, fields: fields))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), bytes)
        XCTAssertEqual(store.generation, 2)
        latest.sources.removeFirst()
        let removed = try latest.encoded()
        defaults.set(removed, forKey: DeploymentStore.storageKey)
        XCTAssertFalse(store.saveFields(expectedSource: secondDraftOrigin, fields: fields))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), removed)
    }

    @MainActor func testSameStoreTargetChangeRejectsOlderEditorDraft() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = DeploymentStore(defaults: defaults, arguments: [])
        let original = deployment()
        XCTAssertTrue(store.apply(try original.encoded()))
        let draftOrigin = original.sources[0]
        var changed = original
        changed.sources[0].fields = [.init(key: "newer", label: "Newer selection")]
        XCTAssertTrue(store.apply(try changed.encoded()))
        let bytes = defaults.data(forKey: DeploymentStore.storageKey)
        let generation = store.generation
        XCTAssertFalse(store.saveFields(expectedSource: draftOrigin, fields: [.init(key: "older", label: "Old draft")]))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), bytes)
        XCTAssertEqual(store.configuration.sources, changed.sources)
        XCTAssertEqual(store.generation, generation)
        XCTAssertNotNil(store.error)
    }
}
