import Foundation
import XCTest
@testable import DashboardCore

private final class FailingSourceStore: SourceCredentialStoring, @unchecked Sendable {
    enum Failure: Error { case injectedPrivateError }
    let memory = MemorySourceCredentialStore()
    var failRead = false, failSave = false, failDelete = false
    var afterDelete: (() -> Void)?
    var deleteAttempts = 0
    var failDeleteOnAttempt: Int?
    func load(_ reference: SourceAuthorizationReference) throws -> SourceCredential? {
        if failRead { throw Failure.injectedPrivateError }; return memory.load(reference)
    }
    func save(_ credential: SourceCredential, for reference: SourceAuthorizationReference) throws {
        if failSave { throw Failure.injectedPrivateError }; memory.save(credential, for: reference)
    }
    func delete(_ reference: SourceAuthorizationReference) throws {
        deleteAttempts += 1
        if failDelete || deleteAttempts == failDeleteOnAttempt { throw Failure.injectedPrivateError }
        memory.delete(reference); afterDelete?()
    }
}

final class SourceConnectionCoordinatorTests: XCTestCase {
    private func assertTrue(_ value: Bool, file: StaticString = #filePath, line: UInt = #line) { XCTAssertTrue(value, file: file, line: line) }
    private func assertFalse(_ value: Bool, file: StaticString = #filePath, line: UInt = #line) { XCTAssertFalse(value, file: file, line: line) }
    @MainActor func testStaleJSONReplacementCannotDiscardAnotherSavedConnection() async throws {
        let name = "source-auth-draft-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let draft = try deployment.configuration.encoded(), generation = deployment.generation
        let other = DeploymentStore(defaults: defaults, arguments: [])
        let storage = MemorySourceCredentialStore(), coordinator = SourceConnectionCoordinator(store: storage)
        let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: other, board: true, sourceIDs: [], expectedGeneration: other.generation)
        let reference = try XCTUnwrap(created), saved = defaults.data(forKey: DeploymentStore.storageKey)
        assertFalse(await coordinator.replaceDeployment(draft, deployment: deployment, expectedGeneration: generation))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), saved)
        XCTAssertEqual(DeploymentStore(defaults: defaults, arguments: []).configuration.boardAuthorization, reference)
        XCTAssertNotNil(storage.load(reference))
    }
    @MainActor func testBoardOnlyEditMergesUnrelatedSourcesAndNewCredentialAssignments() async throws {
        let name = "source-auth-board-merge-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let capturedBoard = deployment.configuration.boardURL
        let storage = MemorySourceCredentialStore(), coordinator = SourceConnectionCoordinator(store: storage)
        let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: [OperationalSource.sampleStats.id], expectedGeneration: deployment.generation)
        let reference = try XCTUnwrap(created)
        var changed = deployment.configuration
        changed.sources[0].title = "An unrelated source edit"
        XCTAssertTrue(deployment.apply(try changed.encoded()))
        assertTrue(await coordinator.saveBoardURL("https://dashboard.example.invalid/another-board", expectedBoardURL: capturedBoard, deployment: deployment))
        XCTAssertEqual(deployment.configuration.sources, changed.sources)
        XCTAssertEqual(deployment.configuration.boardAuthorization, reference)
        XCTAssertNotNil(storage.load(reference))
        XCTAssertEqual(deployment.configuration.boardURL?.path, "/another-board")
    }
    @MainActor func testStaleBoardReplacementAndRemovalPreserveNewEndpointAndCredential() async throws {
        for text in ["", "https://dashboard.example.invalid/draft-board"] {
            let name = "source-auth-board-conflict-" + UUID().uuidString
            let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
            let deployment = DeploymentStore(defaults: defaults, arguments: [])
            XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
            let capturedBoard = deployment.configuration.boardURL
            let storage = MemorySourceCredentialStore(), coordinator = SourceConnectionCoordinator(store: storage)
            let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
            let reference = try XCTUnwrap(created)
            XCTAssertTrue(deployment.saveBoardURL("https://dashboard.example.invalid/newer-board"))
            let saved = defaults.data(forKey: DeploymentStore.storageKey)
            assertFalse(await coordinator.saveBoardURL(text, expectedBoardURL: capturedBoard, deployment: deployment))
            XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), saved)
            XCTAssertEqual(deployment.configuration.boardAuthorization, reference)
            XCTAssertNotNil(storage.load(reference))
        }
    }
    @MainActor func testBoardRemovalForgetsOnlyCredentialsWithoutRemainingSourceAssignments() async throws {
        for sharedWithSource in [false, true] {
            let name = "source-auth-board-removal-" + UUID().uuidString
            let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
            let deployment = DeploymentStore(defaults: defaults, arguments: [])
            XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
            let storage = MemorySourceCredentialStore(), coordinator = SourceConnectionCoordinator(store: storage)
            let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: sharedWithSource ? [OperationalSource.sampleStats.id] : [], expectedGeneration: deployment.generation)
            let reference = try XCTUnwrap(created), sources = deployment.configuration.sources
            assertTrue(await coordinator.saveBoardURL("", expectedBoardURL: deployment.configuration.boardURL, deployment: deployment))
            XCTAssertNil(deployment.configuration.boardURL); XCTAssertNil(deployment.configuration.boardAuthorization)
            XCTAssertEqual(deployment.configuration.sources, sources)
            XCTAssertEqual(storage.load(reference) != nil, sharedWithSource)
        }
    }
    @MainActor func testCapturedJSONGenerationRejectsNewAssignmentWithoutDeletingCredentials() async throws {
        let name = "source-auth-json-generation-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let draft = try deployment.configuration.encoded(), generation = deployment.generation
        let storage = MemorySourceCredentialStore(), coordinator = SourceConnectionCoordinator(store: storage)
        let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
        let reference = try XCTUnwrap(created), saved = defaults.data(forKey: DeploymentStore.storageKey)
        assertFalse(await coordinator.replaceDeployment(draft, deployment: deployment, expectedGeneration: generation))
        assertFalse(await coordinator.replaceDeployment(try DeploymentConfiguration.empty.encoded(), deployment: deployment, expectedGeneration: generation))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), saved)
        XCTAssertEqual(deployment.configuration.boardAuthorization, reference)
        XCTAssertNotNil(storage.load(reference))
    }
    @MainActor func testExplicitJSONRepairRemainsAvailableForUnreadableOriginalSources() async throws {
        for original: Any in [Data(#"{"version":2,"sources":[]}"#.utf8), "unreadable stored value"] {
            let name = "source-auth-json-repair-" + UUID().uuidString
            let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
            defaults.set(original, forKey: DeploymentStore.storageKey)
            let deployment = DeploymentStore(defaults: defaults, arguments: [])
            let coordinator = SourceConnectionCoordinator(store: MemorySourceCredentialStore())
            assertFalse(await coordinator.saveBoardURL("https://fixture.invalid/board", expectedBoardURL: nil, deployment: deployment))
            XCTAssertEqual(defaults.object(forKey: DeploymentStore.storageKey) as? NSObject, original as? NSObject)
            assertTrue(await coordinator.replaceDeployment(try DeploymentConfiguration.sample.encoded(), deployment: deployment, expectedGeneration: deployment.generation))
            XCTAssertEqual(deployment.configuration, DeploymentConfiguration.sample)
        }
    }
    @MainActor func testAnonymousRejectionPreservesCredentialForStaleDraftAndFullStorage() async throws {
        for stale in [true, false] {
            let name = "source-auth-anonymous-" + UUID().uuidString, storage = FailingSourceStore()
            let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
            let initial = DeploymentStore(defaults: defaults, arguments: [])
            XCTAssertTrue(initial.apply(try DeploymentConfiguration.sample.encoded()))
            let coordinator = SourceConnectionCoordinator(store: storage)
            let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: initial, board: true, sourceIDs: [], expectedGeneration: initial.generation)
            let reference = try XCTUnwrap(created), generation = initial.generation
            if stale { XCTAssertTrue(initial.saveBoardURL("https://dashboard.example.invalid/another-board")) }
            let deployment = stale ? initial : DeploymentStore(defaults: defaults, arguments: [], storageBudgetBytes: 10)
            assertFalse(await coordinator.useAnonymous(reference, deployment: deployment, expectedGeneration: stale ? generation : deployment.generation))
            XCTAssertNotNil(storage.memory.load(reference), "Rejected anonymous edit must not delete credentials")
            XCTAssertEqual(deployment.configuration.boardAuthorization, reference)
            let state = try await coordinator.state(reference); XCTAssertEqual(state, .remembered)
        }
    }
    @MainActor func testAnonymousCommitFailureRestoresPreviousCredentialAndMode() async throws {
        let name = "source-auth-rollback-" + UUID().uuidString, storage = FailingSourceStore()
        let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
        let budget = try PropertyListSerialization.data(fromPropertyList: defaults.dictionaryRepresentation(), format: .binary, options: 0).count + 10_000
        let deployment = DeploymentStore(defaults: defaults, arguments: [], storageBudgetBytes: budget)
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let coordinator = SourceConnectionCoordinator(store: storage)
        let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
        let reference = try XCTUnwrap(created)
        storage.afterDelete = { defaults.set(Data(repeating: 1, count: budget + 10_000), forKey: "simulated-other-window-write") }
        assertFalse(await coordinator.useAnonymous(reference, deployment: deployment, expectedGeneration: deployment.generation))
        XCTAssertNotNil(storage.memory.load(reference)); XCTAssertEqual(deployment.configuration.boardAuthorization, reference)
        let state = try await coordinator.state(reference); XCTAssertEqual(state, .remembered)
    }
    @MainActor private func assertReplacementCredential(_ reference: SourceAuthorizationReference, credential: SourceCredential,
                                                        remember: Bool, coordinator: SourceConnectionCoordinator,
                                                        storage: FailingSourceStore, file: StaticString = #filePath, line: UInt = #line) async throws {
        let state = try await coordinator.state(reference)
        XCTAssertEqual(state, remember ? .remembered : .sessionOnly, file: file, line: line)
        let header = try? await coordinator.authorization.header(for: reference.origin, reference: reference)
        XCTAssertEqual(header, credential.header, file: file, line: line)
        XCTAssertEqual(storage.memory.load(reference)?.header, remember ? credential.header : nil, file: file, line: line)
        let relaunched = SourceConnectionCoordinator(store: storage)
        let relaunchedState = try await relaunched.state(reference)
        XCTAssertEqual(relaunchedState, remember ? .remembered : .missing, file: file, line: line)
        if remember {
            let relaunchedHeader = try? await relaunched.authorization.header(for: reference.origin, reference: reference)
            XCTAssertEqual(relaunchedHeader, credential.header, file: file, line: line)
        }
    }
    @MainActor func testReplacementStorageGrowthRestoresCredentialAndRememberMode() async throws {
        for remember in [true, false] {
            let name = "source-auth-replacement-budget-" + UUID().uuidString, storage = FailingSourceStore()
            let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
            let budget = try PropertyListSerialization.data(fromPropertyList: defaults.dictionaryRepresentation(), format: .binary, options: 0).count + 10_000
            let deployment = DeploymentStore(defaults: defaults, arguments: [], storageBudgetBytes: budget)
            XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
            let coordinator = SourceConnectionCoordinator(store: storage)
            let credential = try SourceCredential(method: .bearer, secret: "synthetic-replacement-budget")
            let created = await coordinator.create(credential, origin: URL(string: "https://dashboard.example.invalid")!, remember: remember,
                                                   deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
            let reference = try XCTUnwrap(created), original = deployment.configuration
            let saved = defaults.data(forKey: DeploymentStore.storageKey)
            storage.afterDelete = { defaults.set(Data(repeating: 1, count: budget + 10_000), forKey: "simulated-other-window-write") }
            assertFalse(await coordinator.replaceDeployment(try DeploymentConfiguration.empty.encoded(), deployment: deployment, expectedGeneration: deployment.generation))
            XCTAssertEqual(deployment.configuration, original)
            XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), saved)
            XCTAssertEqual(DeploymentStore(defaults: defaults, arguments: []).configuration.boardAuthorization, reference)
            try await assertReplacementCredential(reference, credential: credential, remember: remember, coordinator: coordinator, storage: storage)
        }
    }
    @MainActor func testReplacementConcurrentWriteRestoresCredentialWithoutOverwritingNewSources() async throws {
        for remember in [true, false] {
            let name = "source-auth-replacement-conflict-" + UUID().uuidString, storage = FailingSourceStore()
            let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
            let deployment = DeploymentStore(defaults: defaults, arguments: [])
            XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
            let coordinator = SourceConnectionCoordinator(store: storage)
            let credential = try SourceCredential(method: .bearer, secret: "synthetic-replacement-conflict")
            let created = await coordinator.create(credential, origin: URL(string: "https://dashboard.example.invalid")!, remember: remember,
                                                   deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
            let reference = try XCTUnwrap(created), original = deployment.configuration
            var newer = original
            newer.sources[0].title = "Synthetic concurrent source edit"
            let newerData = try newer.encoded()
            storage.afterDelete = { defaults.set(newerData, forKey: DeploymentStore.storageKey) }
            assertFalse(await coordinator.replaceDeployment(try DeploymentConfiguration.empty.encoded(), deployment: deployment, expectedGeneration: deployment.generation))
            XCTAssertEqual(deployment.configuration, original)
            XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), newerData)
            XCTAssertEqual(DeploymentStore(defaults: defaults, arguments: []).configuration, newer)
            try await assertReplacementCredential(reference, credential: credential, remember: remember, coordinator: coordinator, storage: storage)
        }
    }
    @MainActor func testReplacementSecondDeletionFailureRestoresAllCredentialModes() async throws {
        let name = "source-auth-replacement-second-delete-" + UUID().uuidString, storage = FailingSourceStore()
        let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let coordinator = SourceConnectionCoordinator(store: storage)
        let rememberedCredential = try SourceCredential(method: .bearer, secret: "synthetic-remembered-replacement")
        let sessionCredential = try SourceCredential(method: .bearer, secret: "synthetic-session-replacement")
        let rememberedCreated = await coordinator.create(rememberedCredential, origin: URL(string: "https://dashboard.example.invalid")!, remember: true,
                                                         deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
        let sessionCreated = await coordinator.create(sessionCredential, origin: URL(string: "https://dashboard.example.invalid")!, remember: false,
                                                      deployment: deployment, board: false, sourceIDs: [OperationalSource.sampleStats.id], expectedGeneration: deployment.generation)
        let remembered = try XCTUnwrap(rememberedCreated), session = try XCTUnwrap(sessionCreated)
        let original = deployment.configuration, saved = defaults.data(forKey: DeploymentStore.storageKey)
        storage.deleteAttempts = 0; storage.failDeleteOnAttempt = 2
        assertFalse(await coordinator.replaceDeployment(try DeploymentConfiguration.empty.encoded(), deployment: deployment, expectedGeneration: deployment.generation))
        XCTAssertGreaterThanOrEqual(storage.deleteAttempts, 2)
        XCTAssertEqual(deployment.configuration, original)
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), saved)
        XCTAssertEqual(DeploymentStore(defaults: defaults, arguments: []).configuration, original)
        try await assertReplacementCredential(remembered, credential: rememberedCredential, remember: true, coordinator: coordinator, storage: storage)
        try await assertReplacementCredential(session, credential: sessionCredential, remember: false, coordinator: coordinator, storage: storage)
    }
    @MainActor func testReplacementFirstDeletionFailureDoesNotLeaveCredentialForgotten() async throws {
        for remember in [true, false] {
            let name = "source-auth-replacement-first-delete-" + UUID().uuidString, storage = FailingSourceStore()
            let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
            let deployment = DeploymentStore(defaults: defaults, arguments: [])
            XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
            let coordinator = SourceConnectionCoordinator(store: storage)
            let credential = try SourceCredential(method: .bearer, secret: "synthetic-replacement-first-delete")
            let created = await coordinator.create(credential, origin: URL(string: "https://dashboard.example.invalid")!, remember: remember,
                                                   deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
            let reference = try XCTUnwrap(created), original = deployment.configuration
            let saved = defaults.data(forKey: DeploymentStore.storageKey)
            storage.deleteAttempts = 0; storage.failDeleteOnAttempt = 1
            assertFalse(await coordinator.replaceDeployment(try DeploymentConfiguration.empty.encoded(), deployment: deployment, expectedGeneration: deployment.generation))
            XCTAssertEqual(deployment.configuration, original)
            XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), saved)
            XCTAssertEqual(DeploymentStore(defaults: defaults, arguments: []).configuration, original)
            try await assertReplacementCredential(reference, credential: credential, remember: remember, coordinator: coordinator, storage: storage)
        }
    }
    @MainActor func testReplacementReportsCredentialRecoveryFailure() async throws {
        let name = "source-auth-replacement-recovery-" + UUID().uuidString, storage = FailingSourceStore()
        let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let coordinator = SourceConnectionCoordinator(store: storage)
        let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic-recovery"),
            origin: URL(string: "https://dashboard.example.invalid")!, remember: true,
            deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
        let reference = try XCTUnwrap(created), original = deployment.configuration
        var newer = original; newer.sources[0].title = "Concurrent source edit"
        let newerData = try newer.encoded()
        storage.afterDelete = { defaults.set(newerData, forKey: DeploymentStore.storageKey); storage.failSave = true }
        assertFalse(await coordinator.replaceDeployment(try DeploymentConfiguration.empty.encoded(), deployment: deployment, expectedGeneration: deployment.generation))
        XCTAssertEqual(deployment.configuration, original)
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), newerData)
        XCTAssertTrue(coordinator.error?.contains("previous credentials could not be restored") == true)
        XCTAssertNil(storage.memory.load(reference))
        let state = try await coordinator.state(reference); XCTAssertEqual(state, .missing)
    }
    @MainActor func testRememberPreferenceMovesExistingSecretWithoutRedisplayingIt() async throws {
        let storage = FailingSourceStore(), coordinator = SourceConnectionCoordinator(store: storage)
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://fixture.invalid")!, method: .basic)
        let credential = try SourceCredential(method: .basic, username: "synthetic", secret: "  synthetic ü : password  ")
        assertTrue(await coordinator.save(credential, for: reference, remember: true))
        storage.failDelete = true
        assertFalse(await coordinator.setRemember(false, for: reference))
        let unchanged = try await coordinator.state(reference); XCTAssertEqual(unchanged, .remembered)
        storage.failDelete = false
        assertTrue(await coordinator.setRemember(false, for: reference))
        XCTAssertNil(storage.memory.load(reference))
        let sessionOnly = try await coordinator.state(reference); XCTAssertEqual(sessionOnly, .sessionOnly)
        let header = try await coordinator.authorization.header(for: reference.origin, reference: reference)
        XCTAssertEqual(header, credential.header)
        assertTrue(await coordinator.setRemember(true, for: reference))
        let restored = try await SourceConnectionCoordinator(store: storage).state(reference); XCTAssertEqual(restored, .remembered)
    }
    @MainActor func testRemovingSourcesForgetsCredentialsAndCannotOrphanLastAssignment() async throws {
        let name = "source-auth-removal-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let storage = FailingSourceStore(), deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let coordinator = SourceConnectionCoordinator(store: storage)
        let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
        let reference = try XCTUnwrap(created)
        storage.failDelete = true
        assertFalse(await coordinator.replaceDeployment(try DeploymentConfiguration.empty.encoded(), deployment: deployment, expectedGeneration: deployment.generation))
        XCTAssertEqual(deployment.configuration.boardAuthorization, reference)
        XCTAssertNotNil(storage.memory.load(reference))
        storage.failDelete = false
        assertTrue(await coordinator.replaceDeployment(try DeploymentConfiguration.empty.encoded(), deployment: deployment, expectedGeneration: deployment.generation))
        XCTAssertNil(storage.memory.load(reference)); XCTAssertTrue(deployment.configuration.sources.isEmpty)
    }
    @MainActor func testCreateCorrectionAssignmentsRestartAndForgetPreserveLayoutDefinition() async throws {
        let name = "source-auth-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let storage = MemorySourceCredentialStore(), coordinator = SourceConnectionCoordinator(store: MemorySourceCredentialStore())
        let connection = SourceConnectionCoordinator(store: storage), deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let created = await connection.create(try SourceCredential(method: .basic, username: "synthetic-user", secret: "synthetic-secret"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: [OperationalSource.sampleStats.id], expectedGeneration: deployment.generation)
        let reference = try XCTUnwrap(created)
        XCTAssertEqual(deployment.configuration.boardAuthorization, reference)
        XCTAssertEqual(deployment.configuration.sources.first?.authorization, reference)
        XCTAssertNil(deployment.configuration.sources.last?.authorization)
        let restored = try await SourceConnectionCoordinator(store: storage).state(reference)
        XCTAssertEqual(restored, .remembered)
        assertTrue(await connection.save(try SourceCredential(method: .basic, username: "new", secret: "new-synthetic"), for: reference, remember: false))
        XCTAssertNil(storage.load(reference))
        assertFalse(await connection.assign(reference, deployment: deployment, board: false, sourceIDs: [], expectedGeneration: deployment.generation))
        assertTrue(await connection.forget(reference))
        XCTAssertEqual(deployment.configuration.boardAuthorization, reference, "Forget keeps endpoints configured as protected, not anonymous")
        let afterForget = try await connection.state(reference); XCTAssertEqual(afterForget, .missing)
        let otherState = try await coordinator.state(reference); XCTAssertEqual(otherState, .missing)
        let saved = String(data: defaults.data(forKey: DeploymentStore.storageKey)!, encoding: .utf8)!
        XCTAssertFalse(saved.contains("synthetic-secret")); XCTAssertFalse(saved.contains("synthetic-user"))
        assertTrue(await connection.useAnonymous(reference, deployment: deployment, expectedGeneration: deployment.generation))
        XCTAssertNil(deployment.configuration.boardAuthorization)
        XCTAssertEqual(deployment.configuration.sources.count, DeploymentConfiguration.sample.sources.count)
    }
    @MainActor func testStaleCreationRollsBackAndBudgetRejectionDoesNotWrite() async throws {
        let name = "source-auth-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let storage = MemorySourceCredentialStore(), deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let coordinator = SourceConnectionCoordinator(store: storage)
        let result = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "https://dashboard.example.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: [], expectedGeneration: -1)
        XCTAssertNil(result); XCTAssertNil(deployment.configuration.boardAuthorization); XCTAssertNil(coordinator.cleanupReference)
        let prior = defaults.data(forKey: DeploymentStore.storageKey)
        let bounded = DeploymentStore(defaults: defaults, arguments: [], storageBudgetBytes: 10)
        XCTAssertFalse(bounded.saveBoardURL("https://another.invalid/api/services"))
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), prior)
        XCTAssertTrue(bounded.error?.contains("full") == true)
    }
    func testStorageErrorsAreSanitizedAndFailedRememberOffKeepsSavedCopy() async throws {
        let storage = FailingSourceStore(), reference = try SourceAuthorizationReference(origin: URL(string: "https://fixture.invalid")!, method: .bearer)
        let service = SourceAuthorizationService(store: storage)
        let credential = try SourceCredential(method: .bearer, secret: "synthetic")
        try await service.save(credential, for: reference, remember: true)
        storage.failDelete = true
        do { try await service.save(credential, for: reference, remember: false); XCTFail("Delete failure was hidden") }
        catch { XCTAssertEqual(error as? SourceAuthorizationError, .secureStorage) }
        let state = try await service.state(reference)
        XCTAssertEqual(state, .remembered)
        storage.failRead = true
        do { _ = try await service.state(reference); XCTFail("Read failure was hidden") }
        catch { XCTAssertEqual(error as? SourceAuthorizationError, .secureStorage) }
    }
    @MainActor func testSavePreservesSpecificSourceAuthorizationError() async throws {
        let storage = MemorySourceCredentialStore()
        let coordinator = SourceConnectionCoordinator(store: storage)
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://fixture.invalid")!, method: .basic)
        let mismatchedCredential = try SourceCredential(method: .bearer, secret: "synthetic-token")
        assertFalse(await coordinator.save(mismatchedCredential, for: reference, remember: true))
        XCTAssertEqual(coordinator.error, SourceAuthorizationError.invalidCredential.localizedDescription)
    }
    @MainActor func testCreateReportsInvalidAddressInsteadOfSecureStorageFailure() async throws {
        let name = "source-auth-invalid-origin-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!; defer { defaults.removePersistentDomain(forName: name) }
        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        let storage = MemorySourceCredentialStore()
        let coordinator = SourceConnectionCoordinator(store: storage)
        let created = await coordinator.create(try SourceCredential(method: .bearer, secret: "synthetic"), origin: URL(string: "ftp://fixture.invalid")!, remember: true, deployment: deployment, board: true, sourceIDs: [], expectedGeneration: deployment.generation)
        XCTAssertNil(created)
        XCTAssertEqual(coordinator.error, SourceAuthorizationError.invalidOrigin.localizedDescription)
        XCTAssertNil(defaults.data(forKey: DeploymentStore.storageKey))
    }
}
