import Foundation
import Security

private struct SourceSystemKeychain: SessionKeychainAccess {
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result)
    }
    func add(_ attributes: [String: Any]) -> OSStatus { SecItemAdd(attributes as CFDictionary, nil) }
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus { SecItemUpdate(query as CFDictionary, attributes as CFDictionary) }
    func delete(_ query: [String: Any]) -> OSStatus { SecItemDelete(query as CFDictionary) }
}

/// Separate from Beszel sign-in; only this implementation serializes a source secret.
/// Defaults to device-local (`synchronizable == false`); opt-in `synchronizable == true`
/// enables E2E-encrypted iCloud Keychain sync without ever touching KVS.
public final class KeychainSourceCredentialStore: SourceCredentialStoring, @unchecked Sendable {
    private struct Payload: Codable {
        let reference: SourceAuthorizationReference
        let username: String
        let secret: String
    }
    private let lock = NSLock()
    private let service: String
    public let synchronizable: Bool
    private let access: any SessionKeychainAccess
    public convenience init(synchronizable: Bool = false) {
        self.init(
            service: (Bundle.main.bundleIdentifier ?? "local.beszel.dashboard") + ".source-credentials.v1",
            synchronizable: synchronizable,
            access: SourceSystemKeychain()
        )
    }
    init(service: String, synchronizable: Bool = false, access: any SessionKeychainAccess) {
        self.service = service
        self.synchronizable = synchronizable
        self.access = access
    }
    private func query(_ reference: SourceAuthorizationReference) -> [String: Any] {
        var result: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: reference.id.uuidString,
            kSecAttrSynchronizable as String: synchronizable]
        #if os(macOS)
        result[kSecUseDataProtectionKeychain as String] = true
        #endif
        return result
    }
    public func load(_ reference: SourceAuthorizationReference) throws -> SourceCredential? {
        try lock.withLock {
            var (status, value) = copy(query(reference))
            if synchronizable {
                // Credentials saved before iCloud Keychain was turned on move there, so other devices receive them.
                var local = query(reference)
                local[kSecAttrSynchronizable as String] = false
                if status == errSecSuccess {
                    // A leftover copy would bring a forgotten credential back.
                    _ = access.delete(local)
                } else if status == errSecItemNotFound {
                    (status, value) = copy(local)
                    if status == errSecSuccess, let data = value as? Data, store(data, for: reference) == errSecSuccess {
                        _ = access.delete(local)
                    }
                }
            }
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = value as? Data,
                  let payload = try? JSONDecoder().decode(Payload.self, from: data), payload.reference == reference,
                  let credential = try? SourceCredential(method: reference.method, username: payload.username, secret: payload.secret)
            else { throw SourceAuthorizationError.secureStorage }
            return credential
        }
    }
    public func save(_ credential: SourceCredential, for reference: SourceAuthorizationReference) throws {
        try lock.withLock {
            guard credential.method == reference.method else { throw SourceAuthorizationError.invalidCredential }
            let data = try JSONEncoder().encode(Payload(reference: reference, username: credential.username, secret: credential.secret))
            guard store(data, for: reference) == errSecSuccess else { throw SourceAuthorizationError.secureStorage }
        }
    }
    private func copy(_ match: [String: Any]) -> (OSStatus, CFTypeRef?) {
        var request = match
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        request[kSecReturnData as String] = true
        return access.copy(request)
    }
    private func store(_ data: Data, for reference: SourceAuthorizationReference) -> OSStatus {
        let accessible: CFString = synchronizable ? kSecAttrAccessibleWhenUnlocked : kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let attributes: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: accessible]
        let match = query(reference)
        let status = access.add(match.merging(attributes) { _, new in new })
        return status == errSecDuplicateItem ? access.update(match, attributes: attributes) : status
    }
    public func delete(_ reference: SourceAuthorizationReference) throws {
        try lock.withLock {
            var match = query(reference)
            if synchronizable { match[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny }
            guard [errSecSuccess, errSecItemNotFound].contains(access.delete(match)) else { throw SourceAuthorizationError.secureStorage }
        }
    }
}
