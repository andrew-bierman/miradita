import Foundation
import Security
import XCTest
@testable import DashboardCore

private final class SyncKeychainFake: SessionKeychainAccess, @unchecked Sendable {
    private let lock = NSLock()
    var items: [String: Data] = [:]
    var queries: [[String: Any]] = []
    var writes: [[String: Any]] = []

    private func key(_ query: [String: Any]) -> String {
        let service = query[kSecAttrService as String] as? String ?? ""
        let account = query[kSecAttrAccount as String] as? String ?? ""
        let synced = query[kSecAttrSynchronizable as String] as? Bool ?? false
        return "\(service):\(account):\(synced)"
    }

    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        lock.withLock {
            queries.append(query)
            guard let value = items[key(query)] else { return (errSecItemNotFound, nil) }
            return (errSecSuccess, value as CFData)
        }
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        lock.withLock {
            queries.append(attributes)
            writes.append(attributes)
            let id = key(attributes)
            guard items[id] == nil else { return errSecDuplicateItem }
            items[id] = attributes[kSecValueData as String] as? Data
            return errSecSuccess
        }
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        lock.withLock {
            queries.append(query)
            writes.append(attributes)
            items[key(query)] = attributes[kSecValueData as String] as? Data
            return errSecSuccess
        }
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        lock.withLock {
            queries.append(query)
            // A service-wide or "any" delete matches several items, like the Keychain.
            var match = [query]
            if query[kSecAttrSynchronizable as String] as? String == kSecAttrSynchronizableAny as String {
                match = [true, false].map { flag in query.merging([kSecAttrSynchronizable as String: flag]) { _, new in new } }
            }
            var removed = false
            for item in match {
                if item[kSecAttrAccount as String] != nil {
                    if items.removeValue(forKey: key(item)) != nil { removed = true }
                } else {
                    let service = item[kSecAttrService as String] as? String ?? ""
                    let suffix = ":\(item[kSecAttrSynchronizable as String] as? Bool ?? false)"
                    for id in items.keys where id.hasPrefix(service + ":") && id.hasSuffix(suffix) {
                        items[id] = nil
                        removed = true
                    }
                }
            }
            return removed ? errSecSuccess : errSecItemNotFound
        }
    }
}

final class ICloudSyncHistoryTests: XCTestCase {
    private func makeEnvelope(
        revision: Int,
        updatedAt: Date,
        device: String = "Mac mini",
        title: String = "Board"
    ) -> ICloudSyncEnvelope {
        ICloudSyncEnvelope(
            revision: revision,
            updatedAt: updatedAt,
            deviceName: device,
            dashboard: DashboardConfiguration(
                title: title,
                cards: [.init(id: "hosts", type: "hosts", binding: .init(source: "beszel"))]
            ),
            deployment: DeploymentConfiguration(
                boardURL: URL(string: "https://home.example.com"),
                sources: []
            )
        )
    }

    func testEnvelopeRoundTripAndValidation() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let original = makeEnvelope(revision: 4, updatedAt: now, device: "iPad Pro", title: "Home")
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(ICloudSyncEnvelope.self, from: data).validated()
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.schemaVersion, ICloudSyncEnvelope.currentSchemaVersion)

        var unsupported = original
        unsupported.schemaVersion = 99
        XCTAssertThrowsError(try unsupported.validated()) {
            XCTAssertEqual($0 as? ICloudSyncHistoryError, .unsupportedSchemaVersion(99))
        }

        var invalidRevision = original
        invalidRevision.revision = -1
        XCTAssertThrowsError(try invalidRevision.validated()) {
            XCTAssertEqual($0 as? ICloudSyncHistoryError, .invalidEnvelope)
        }
    }

    func testLastWriteWinsByUpdatedAtAndRevisionStashesDisplacedVersion() throws {
        let kvs = InMemoryKeyValueHistoryStore()
        let historyStore = ICloudSyncHistoryStore(store: kvs)
        let t1 = Date(timeIntervalSince1970: 1_760_000_100)
        let t2 = Date(timeIntervalSince1970: 1_760_000_200)

        let first = makeEnvelope(revision: 1, updatedAt: t1, device: "Apple TV", title: "First")
        let firstResult = try historyStore.push(first)
        XCTAssertTrue(firstResult.acceptedCandidate)
        XCTAssertNil(firstResult.displaced)
        XCTAssertTrue(firstResult.history.isEmpty)

        // Newer updatedAt wins and stashes `first`.
        let second = makeEnvelope(revision: 1, updatedAt: t2, device: "iPhone", title: "Second")
        let secondResult = try historyStore.push(second)
        XCTAssertTrue(secondResult.acceptedCandidate)
        XCTAssertEqual(secondResult.active, second)
        XCTAssertEqual(secondResult.displaced, first)
        XCTAssertEqual(secondResult.history, [first])

        // Equal updatedAt, higher revision wins and stashes `second`.
        let third = makeEnvelope(revision: 2, updatedAt: t2, device: "Mac", title: "Third")
        let thirdResult = try historyStore.push(third)
        XCTAssertTrue(thirdResult.acceptedCandidate)
        XCTAssertEqual(thirdResult.active, third)
        XCTAssertEqual(thirdResult.history, [second, first])

        // Stale push is rejected as active, but stashed into history so nothing is lost.
        let stale = makeEnvelope(revision: 1, updatedAt: t1, device: "Old iPad", title: "Stale")
        let staleResult = try historyStore.push(stale)
        XCTAssertFalse(staleResult.acceptedCandidate)
        XCTAssertEqual(staleResult.active, third)
        XCTAssertEqual(staleResult.displaced, stale)
        XCTAssertEqual(staleResult.history.first, stale)
    }

    func testPullReconcilesTieAndNewerLocalOrRemote() throws {
        let kvs = InMemoryKeyValueHistoryStore()
        let historyStore = ICloudSyncHistoryStore(store: kvs)
        let t1 = Date(timeIntervalSince1970: 1_760_001_000)

        let remote = makeEnvelope(revision: 3, updatedAt: t1, device: "Apple TV", title: "Remote")
        try historyStore.push(remote)

        let localTie = makeEnvelope(revision: 3, updatedAt: t1, device: "iPhone", title: "Local Tie")
        let resolution = try XCTUnwrap(historyStore.pull(local: localTie))
        XCTAssertEqual(resolution.active, remote)
        XCTAssertEqual(resolution.displaced, localTie)
        XCTAssertEqual(resolution.history, [localTie])
    }

    func testRingBufferCapsAtConfiguredLimitAndRespectsByteBudget() throws {
        let kvs = InMemoryKeyValueHistoryStore()
        let historyStore = ICloudSyncHistoryStore(store: kvs, maxHistoryCount: 15)
        let base = Date(timeIntervalSince1970: 1_760_002_000)

        for index in 1...22 {
            let envelope = makeEnvelope(
                revision: index,
                updatedAt: base.addingTimeInterval(TimeInterval(index)),
                device: "Device \(index)",
                title: "Board \(index)"
            )
            try historyStore.push(envelope)
        }

        let current = try XCTUnwrap(historyStore.loadCurrent())
        let history = try historyStore.loadHistory()
        XCTAssertEqual(current.revision, 22)
        XCTAssertEqual(history.count, 15)
        XCTAssertEqual(history.first?.revision, 21)
        XCTAssertEqual(history.last?.revision, 7)

        // Small byte budget prunes oldest history entries to stay within limit.
        let tightKVS = InMemoryKeyValueHistoryStore()
        let tightStore = ICloudSyncHistoryStore(store: tightKVS, maxHistoryCount: 20, byteBudget: 2_500)
        for index in 1...10 {
            try tightStore.push(
                makeEnvelope(
                    revision: index,
                    updatedAt: base.addingTimeInterval(TimeInterval(index)),
                    device: "Mac",
                    title: "Snapshot \(index)"
                )
            )
        }
        XCTAssertLessThanOrEqual(tightStore.estimatedByteUsage(), 2_500)
        XCTAssertLessThan(try tightStore.loadHistory().count, 9)
    }

    func testRestorePromotesSnapshotAndStashesCurrentActive() throws {
        let kvs = InMemoryKeyValueHistoryStore()
        let historyStore = ICloudSyncHistoryStore(store: kvs)
        let t1 = Date(timeIntervalSince1970: 1_760_003_000)
        let t2 = Date(timeIntervalSince1970: 1_760_003_100)
        let t3 = Date(timeIntervalSince1970: 1_760_003_200)

        let v1 = makeEnvelope(revision: 1, updatedAt: t1, device: "iPhone", title: "Original")
        let v2 = makeEnvelope(revision: 2, updatedAt: t2, device: "Mac", title: "Broken Edit")
        try historyStore.push(v1)
        try historyStore.push(v2)

        let restored = try historyStore.restore(snapshotID: v1.id, deviceName: "Apple TV", now: t3)
        XCTAssertEqual(restored.active.dashboard.title, "Original")
        XCTAssertEqual(restored.active.revision, 3)
        XCTAssertEqual(restored.active.deviceName, "Apple TV")
        XCTAssertEqual(restored.displaced, v2)
        XCTAssertEqual(restored.history.first, v2)
    }

    func testRestoreUnknownSnapshotThrowsSnapshotNotFound() throws {
        let historyStore = ICloudSyncHistoryStore(store: InMemoryKeyValueHistoryStore())
        let missingID = UUID()
        XCTAssertThrowsError(try historyStore.restore(snapshotID: missingID, deviceName: "Mac")) {
            XCTAssertEqual($0 as? ICloudSyncHistoryError, .snapshotNotFound(missingID))
        }
    }

    func testKeychainStoresDefaultToLocalAndSupportOptInSynchronizable() throws {
        let sourceFake = SyncKeychainFake()
        let localSourceStore = KeychainSourceCredentialStore(service: "test-source", access: sourceFake)
        XCTAssertFalse(localSourceStore.synchronizable)
        let ref = try SourceAuthorizationReference(origin: URL(string: "https://source.example")!, method: .bearer)
        let cred = try SourceCredential(method: .bearer, secret: "synthetic-secret")
        try localSourceStore.save(cred, for: ref)
        XCTAssertEqual(sourceFake.queries.last?[kSecAttrSynchronizable as String] as? Bool, false)
        XCTAssertEqual(sourceFake.writes.last?[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)

        let syncSourceFake = SyncKeychainFake()
        let syncSourceStore = KeychainSourceCredentialStore(service: "test-source-sync", synchronizable: true, access: syncSourceFake)
        XCTAssertTrue(syncSourceStore.synchronizable)
        try syncSourceStore.save(cred, for: ref)
        XCTAssertEqual(try syncSourceStore.load(ref)?.secret, "synthetic-secret")
        XCTAssertFalse(syncSourceFake.items.isEmpty)
        XCTAssertTrue(syncSourceFake.items.keys.allSatisfy { $0.hasSuffix(":true") })
        XCTAssertEqual(syncSourceFake.writes.last?[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlocked as String)

        let sessionFake = SyncKeychainFake()
        let localSessionStore = KeychainSessionTokenStore(service: "test-session", access: sessionFake)
        XCTAssertFalse(localSessionStore.synchronizable)
        let sessionCred = try SessionCredential(
            identity: SessionIdentity(server: ServerAddress("https://beszel.example"), accountID: "user"),
            token: "synthetic-token"
        )
        try localSessionStore.save(sessionCred)
        XCTAssertEqual(sessionFake.queries.last?[kSecAttrSynchronizable as String] as? Bool, false)
        XCTAssertEqual(sessionFake.writes.last?[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)

        let syncSessionFake = SyncKeychainFake()
        let syncSessionStore = KeychainSessionTokenStore(service: "test-session-sync", synchronizable: true, access: syncSessionFake)
        XCTAssertTrue(syncSessionStore.synchronizable)
        try syncSessionStore.save(sessionCred)
        XCTAssertEqual(try syncSessionStore.loadSelected()?.token, "synthetic-token")
        XCTAssertFalse(syncSessionFake.items.isEmpty)
        XCTAssertTrue(syncSessionFake.items.keys.allSatisfy { $0.hasSuffix(":true") })
        XCTAssertEqual(syncSessionFake.writes.last?[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlocked as String)
    }

    func testTurningOnKeychainSyncMovesExistingSignInsToICloudKeychain() throws {
        let fake = SyncKeychainFake()
        let ref = try SourceAuthorizationReference(origin: URL(string: "https://source.example")!, method: .bearer)
        let sourceCredential = try SourceCredential(method: .bearer, secret: "synthetic-secret")
        let session = try SessionCredential(
            identity: SessionIdentity(server: ServerAddress("https://beszel.example"), accountID: "user"),
            token: "synthetic-token"
        )
        try KeychainSourceCredentialStore(service: "source", access: fake).save(sourceCredential, for: ref)
        try KeychainSessionTokenStore(service: "session", access: fake).save(session)

        // Next launch with the toggle on: this device's sign-ins move to the synchronizable items.
        let sources = KeychainSourceCredentialStore(service: "source", synchronizable: true, access: fake)
        let sessions = KeychainSessionTokenStore(service: "session", synchronizable: true, access: fake)
        XCTAssertEqual(try sources.load(ref)?.secret, "synthetic-secret")
        XCTAssertEqual(try sessions.loadSelected()?.token, "synthetic-token")
        XCTAssertEqual(fake.items.count, 3)
        XCTAssertTrue(fake.items.keys.allSatisfy { $0.hasSuffix(":true") })

        // Forgetting leaves nothing to resurrect.
        try sources.delete(ref)
        try sessions.deleteAll()
        XCTAssertNil(try sources.load(ref))
        XCTAssertNil(try sessions.loadSelected())
        XCTAssertEqual(fake.items, [:])
    }

    func testForgettingBeforeASignInMovedAlsoRemovesTheLocalCopy() throws {
        let fake = SyncKeychainFake()
        let ref = try SourceAuthorizationReference(origin: URL(string: "https://source.example")!, method: .bearer)
        try KeychainSourceCredentialStore(service: "source", access: fake)
            .save(SourceCredential(method: .bearer, secret: "synthetic-secret"), for: ref)
        try KeychainSourceCredentialStore(service: "source", synchronizable: true, access: fake).delete(ref)
        XCTAssertEqual(fake.items, [:])
    }
}
