import Foundation
import Security
import XCTest
@testable import DashboardCore

final class KeychainSessionTokenStoreTests: XCTestCase {
    private func credential(_ host: String = "one.example", _ account: String = "user", token: String = "synthetic-token") throws -> SessionCredential {
        try SessionCredential(identity: SessionIdentity(server: ServerAddress("https://\(host)"), accountID: account), token: token)
    }
    func testSeparateServerAndAccountSelectionRotationAndDeletion() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "test-only", access: access)
        let first = try credential()
        let otherAccount = try credential("one.example", "other")
        let otherServer = try credential("two.example")
        for value in [first, otherAccount, otherServer] { try store.save(value) }
        XCTAssertEqual(access.items.count, 4)
        try store.delete(first.identity)
        XCTAssertEqual(try store.loadSelected()?.identity, otherServer.identity)
        let rotated = try credential("two.example", token: "synthetic-rotated")
        try store.save(rotated)
        XCTAssertEqual(try store.loadSelected()?.token, rotated.token)
        try store.delete(rotated.identity)
        XCTAssertNil(try store.loadSelected())
        XCTAssertEqual(access.items.count, 1, "Other accounts remain isolated")
        try store.delete(rotated.identity)
    }
    func testEveryQueryUsesPrivateDeviceLocalStoragePolicy() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "synthetic-policy", access: access)
        let value = try credential()
        try store.save(value); try store.save(value)
        _ = try store.loadSelected(); try store.delete(value.identity)
        for query in access.queries {
            XCTAssertEqual(query[kSecAttrService as String] as? String, "synthetic-policy")
            XCTAssertEqual(query[kSecAttrSynchronizable as String] as? Bool, false)
            XCTAssertNil(query[kSecAttrAccessGroup as String])
            #if os(macOS)
            XCTAssertEqual(query[kSecUseDataProtectionKeychain as String] as? Bool, true)
            #endif
        }
        for attributes in access.writes {
            XCTAssertEqual(attributes[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        }
    }
    func testFailedCredentialWriteDoesNotSelectNewAccount() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "test-only", access: access)
        let original = try credential()
        try store.save(original)
        access.nextAddFailure = errSecInteractionNotAllowed
        XCTAssertThrowsError(try store.save(credential("two.example"))) { XCTAssertEqual($0 as? KeychainSessionStoreError, .unavailable) }
        XCTAssertEqual(try store.loadSelected()?.identity, original.identity)
    }
    func testFailedSelectionWriteReportsFailureAndKeepsPriorSelection() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "test-only", access: access)
        let original = try credential()
        try store.save(original)
        access.updateFailure = errSecAuthFailed
        XCTAssertThrowsError(try store.save(credential("two.example"))) { XCTAssertEqual($0 as? KeychainSessionStoreError, .accessDenied) }
        XCTAssertEqual(try store.loadSelected()?.identity, original.identity)
    }
    func testDeletionFailuresRemainVisibleAndRetryable() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "test-only", access: access)
        let value = try credential()
        try store.save(value)
        access.deleteFailureAccount = access.items.keys.first { $0.hasPrefix("credential:") }
        XCTAssertThrowsError(try store.delete(value.identity))
        XCTAssertEqual(try store.loadSelected()?.identity, value.identity)
        access.deleteFailureAccount = "selected-identity-v1"
        XCTAssertThrowsError(try store.delete(value.identity))
        XCTAssertNil(try store.loadSelected(), "Deleted token cannot be restored through a leftover pointer")
        access.deleteFailureAccount = nil
        try store.delete(value.identity)
        XCTAssertTrue(access.items.isEmpty)
    }
    func testMissingAndCorruptStorageNeverReturnsCredential() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "test-only", access: access)
        XCTAssertNil(try store.loadSelected())
        let value = try credential()
        try store.save(value)
        let tokenKey = try XCTUnwrap(access.items.keys.first { $0.hasPrefix("credential:") })
        for data in [Data([0xff]), Data(), Data("invalid token".utf8)] {
            access.items[tokenKey] = data
            XCTAssertThrowsError(try store.loadSelected()) { XCTAssertEqual($0 as? KeychainSessionStoreError, .invalidData) }
        }
        access.items["selected-identity-v1"] = Data("bad-json".utf8)
        XCTAssertThrowsError(try store.loadSelected()) { XCTAssertEqual($0 as? KeychainSessionStoreError, .invalidData) }
    }
    func testCorruptSelectionCannotPreventKnownCredentialDeletion() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "test-only", access: access)
        let value = try credential()
        try store.save(value)
        access.items["selected-identity-v1"] = Data("broken".utf8)
        XCTAssertThrowsError(try store.delete(value.identity)) {
            XCTAssertEqual($0 as? KeychainSessionStoreError, .invalidData)
        }
        XCTAssertFalse(access.items.keys.contains { $0.hasPrefix("credential:") })
    }
    func testExplicitForgetPurgesOtherAccountsOrphansAndCorruptSelection() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "synthetic-forget", access: access)
        try store.save(credential())
        access.updateFailure = errSecAuthFailed
        XCTAssertThrowsError(try store.save(credential("two.example")))
        XCTAssertEqual(access.items.count, 3, "Failed selection can leave an unselected token")
        access.items["selected-identity-v1"] = Data("corrupt".utf8)
        try store.deleteAll()
        XCTAssertTrue(access.items.isEmpty)
        XCTAssertNil(try store.loadSelected())
        let purge = try XCTUnwrap(access.queries.first { $0[kSecAttrAccount as String] == nil })
        XCTAssertEqual(purge[kSecAttrService as String] as? String, "synthetic-forget")
        XCTAssertEqual(purge[kSecClass as String] as? String, kSecClassGenericPassword as String)
        XCTAssertEqual(purge[kSecAttrSynchronizable as String] as? Bool, false)
        XCTAssertNil(purge[kSecAttrAccessGroup as String])
        #if os(macOS)
        XCTAssertEqual(purge[kSecUseDataProtectionKeychain as String] as? Bool, true)
        #endif
        try store.deleteAll()
    }
    func testForgetFailureIsReportedAndCanBeRetried() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "synthetic-forget", access: access)
        try store.save(credential())
        access.deleteAllFailure = errSecInteractionNotAllowed
        XCTAssertThrowsError(try store.deleteAll()) { XCTAssertEqual($0 as? KeychainSessionStoreError, .unavailable) }
        XCTAssertNotNil(try store.loadSelected())
        access.deleteAllFailure = nil
        try store.deleteAll()
        XCTAssertNil(try store.loadSelected())
    }
    func testReadAndUnexpectedWriteFailuresDoNotLeakSecrets() throws {
        let access = FakeSessionKeychain()
        let store = KeychainSessionTokenStore(service: "test-only", access: access)
        access.copyFailure = errSecMissingEntitlement
        XCTAssertThrowsError(try store.loadSelected()) { XCTAssertEqual($0 as? KeychainSessionStoreError, .accessDenied) }
        access.nextAddFailure = errSecParam
        XCTAssertThrowsError(try store.save(credential())) {
            XCTAssertEqual($0 as? KeychainSessionStoreError, .unexpectedStatus(errSecParam))
            XCTAssertFalse($0.localizedDescription.contains("synthetic-token"))
        }
    }
    /// Exercises real Security calls only under a fresh, synthetic namespace.
    func testSyntheticSecurityRoundTrip() throws {
        let service = "invalid.example.beszeltv.test.\(UUID().uuidString)"
        let store = KeychainSessionTokenStore(service: service)
        var cleanup: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrSynchronizable as String: false]
        #if os(macOS)
        cleanup[kSecUseDataProtectionKeychain as String] = true
        #endif
        let value = try credential(token: "synthetic-\(UUID().uuidString)")
        var storageUnavailable = false
        defer {
            let status = SecItemDelete(cleanup as CFDictionary)
            let inaccessible = storageUnavailable && [errSecMissingEntitlement, errSecAuthFailed, errSecInteractionNotAllowed, errSecNotAvailable].contains(status)
            XCTAssertTrue(status == errSecSuccess || status == errSecItemNotFound || inaccessible,
                          "Synthetic Keychain cleanup failed: \(status)")
        }
        do { try store.save(value) }
        catch KeychainSessionStoreError.accessDenied {
            storageUnavailable = true
            throw XCTSkip("Synthetic Data Protection Keychain integration requires a signed test host with Keychain access; cleanup also attempts only the synthetic namespace.")
        } catch KeychainSessionStoreError.unavailable {
            storageUnavailable = true
            throw XCTSkip("Synthetic Data Protection Keychain integration requires an unlocked available Keychain; cleanup also attempts only the synthetic namespace.")
        }
        XCTAssertEqual(try store.loadSelected()?.token, value.token)
        let rotated = try credential(token: "synthetic-rotated-\(UUID().uuidString)")
        try store.save(rotated)
        XCTAssertEqual(try store.loadSelected()?.token, rotated.token)
        try store.delete(value.identity)
        XCTAssertNil(try store.loadSelected())
    }
}

private final class FakeSessionKeychain: SessionKeychainAccess, @unchecked Sendable {
    var items: [String: Data] = [:]
    var queries: [[String: Any]] = []
    var writes: [[String: Any]] = []
    var nextAddFailure: OSStatus?
    var updateFailure: OSStatus?
    var copyFailure: OSStatus?
    var deleteFailureAccount: String?
    var deleteAllFailure: OSStatus?
    private func account(_ query: [String: Any]) -> String { query[kSecAttrAccount as String] as! String }
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        queries.append(query)
        if let copyFailure { return (copyFailure, nil) }
        guard let data = items[account(query)] else { return (errSecItemNotFound, nil) }
        return (errSecSuccess, data as CFData)
    }
    func add(_ attributes: [String: Any]) -> OSStatus {
        queries.append(attributes); writes.append(attributes)
        if let status = nextAddFailure { nextAddFailure = nil; return status }
        let key = account(attributes)
        guard items[key] == nil else { return errSecDuplicateItem }
        items[key] = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        queries.append(query); writes.append(attributes)
        if let updateFailure { return updateFailure }
        items[account(query)] = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }
    func delete(_ query: [String: Any]) -> OSStatus {
        queries.append(query)
        if query[kSecAttrAccount as String] == nil {
            if let deleteAllFailure { return deleteAllFailure }
            let empty = items.isEmpty
            items.removeAll()
            return empty ? errSecItemNotFound : errSecSuccess
        }
        if account(query) == deleteFailureAccount { return errSecNotAvailable }
        return items.removeValue(forKey: account(query)) == nil ? errSecItemNotFound : errSecSuccess
    }
}
