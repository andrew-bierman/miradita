import Foundation
import Security
import XCTest
@testable import DashboardCore

private final class SourceKeychainFake: SessionKeychainAccess, @unchecked Sendable {
    var values: [String: Data] = [:]
    var queries: [[String: Any]] = []
    var writes: [[String: Any]] = []
    var failure: OSStatus?
    private func key(_ query: [String: Any]) -> String { (query[kSecAttrService as String] as! String) + ":" + (query[kSecAttrAccount as String] as! String) }
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        queries.append(query)
        if let failure { return (failure, nil) }
        guard let value = values[key(query)] else { return (errSecItemNotFound, nil) }
        return (errSecSuccess, value as CFData)
    }
    func add(_ attributes: [String: Any]) -> OSStatus {
        queries.append(attributes); writes.append(attributes)
        if let failure { return failure }
        let id = key(attributes)
        guard values[id] == nil else { return errSecDuplicateItem }
        values[id] = attributes[kSecValueData as String] as? Data; return errSecSuccess
    }
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        queries.append(query); writes.append(attributes)
        if let failure { return failure }
        values[key(query)] = attributes[kSecValueData as String] as? Data; return errSecSuccess
    }
    func delete(_ query: [String: Any]) -> OSStatus {
        queries.append(query)
        if let failure { return failure }
        values.removeValue(forKey: key(query)); return errSecSuccess
    }
}

final class KeychainSourceCredentialStoreTests: XCTestCase {
    func testRoundTripCorrectionForgetAndDifferentOriginNeverShareSecret() throws {
        let access = SourceKeychainFake(), store = KeychainSourceCredentialStore(service: "synthetic-source-only", access: SourceKeychainFake())
        let tested = KeychainSourceCredentialStore(service: "synthetic-source-only", access: access)
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://one.invalid")!, method: .basic)
        let first = try SourceCredential(method: .basic, username: "test@example.invalid", secret: "  synthetïc secret  ")
        try tested.save(first, for: reference)
        XCTAssertEqual(try tested.load(reference)?.header, first.header)
        XCTAssertNil(try store.load(reference))
        let other = try SourceAuthorizationReference(id: reference.id, origin: URL(string: "https://two.invalid")!, method: .basic)
        XCTAssertThrowsError(try tested.load(other))
        try tested.save(SourceCredential(method: .basic, username: "test", secret: "rotated"), for: reference)
        XCTAssertEqual(try tested.load(reference)?.secret, "rotated")
        try tested.delete(reference); XCTAssertNil(try tested.load(reference))
        for query in access.queries {
            XCTAssertEqual(query[kSecAttrSynchronizable as String] as? Bool, false)
            XCTAssertNil(query[kSecAttrAccessGroup as String])
            #if os(macOS)
            XCTAssertEqual(query[kSecUseDataProtectionKeychain as String] as? Bool, true)
            #endif
        }
        for write in access.writes { XCTAssertEqual(write[kSecAttrAccessible as String] as? String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String) }
    }
    func testReadSaveAndDeleteFailuresAreSanitized() throws {
        let access = SourceKeychainFake(), reference = try SourceAuthorizationReference(origin: URL(string: "https://fixture.invalid")!, method: .bearer)
        let store = KeychainSourceCredentialStore(service: "synthetic", access: access)
        access.failure = errSecMissingEntitlement
        let credential = try SourceCredential(method: .bearer, secret: "synthetic-only")
        for operation in [{ _ = try store.load(reference) }, { try store.save(credential, for: reference) }, { try store.delete(reference) }] {
            XCTAssertThrowsError(try operation()) { XCTAssertEqual($0 as? SourceAuthorizationError, .secureStorage); XCTAssertFalse($0.localizedDescription.contains("synthetic-only")) }
        }
    }
}
