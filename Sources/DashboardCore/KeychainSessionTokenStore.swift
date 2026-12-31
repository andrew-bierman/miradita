import Foundation
import Security

public enum KeychainSessionStoreError: Error, LocalizedError, Equatable {
    case unavailable, accessDenied, invalidData, unexpectedStatus(OSStatus)
    public var errorDescription: String? {
        switch self {
        case .unavailable: "Secure session storage is unavailable. Unlock this device and try again."
        case .accessDenied: "This app could not access its secure session storage."
        case .invalidData: "The saved session could not be read. Connect again."
        case .unexpectedStatus: "Secure session storage failed. Please try again."
        }
    }
}

protocol SessionKeychainAccess: Sendable {
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?)
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}
private struct SystemSessionKeychain: SessionKeychainAccess {
    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        return (status, value)
    }
    func add(_ attributes: [String: Any]) -> OSStatus { SecItemAdd(attributes as CFDictionary, nil) }
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }
    func delete(_ query: [String: Any]) -> OSStatus { SecItemDelete(query as CFDictionary) }
}

/// App-private storage, defaulting to non-synchronizing (`synchronizable == false`).
/// Opt-in `synchronizable == true` enables E2E-encrypted iCloud Keychain sync without touching KVS.
/// A selected-identity pointer is committed only after its credential write succeeds.
public final class KeychainSessionTokenStore: SessionTokenStore, @unchecked Sendable {
    private let service: String
    public let synchronizable: Bool
    private let access: any SessionKeychainAccess
    private let lock = NSLock()
    private let selectedAccount = "selected-identity-v1"

    public convenience init(synchronizable: Bool = false) {
        self.init(
            service: (Bundle.main.bundleIdentifier ?? "local.beszel.dashboard") + ".session-tokens.v1",
            synchronizable: synchronizable
        )
    }
    /// Internal injection prevents tests from using the application's real service.
    convenience init(service: String, synchronizable: Bool = false) {
        self.init(service: service, synchronizable: synchronizable, access: SystemSessionKeychain())
    }
    init(service: String, synchronizable: Bool = false, access: any SessionKeychainAccess) {
        self.service = service
        self.synchronizable = synchronizable
        self.access = access
    }

    public func loadSelected() throws -> SessionCredential? {
        lock.lock(); defer { lock.unlock() }
        guard let identity = try selectedIdentity(), let data = try read(account: account(identity)) else { return nil }
        guard let token = String(data: data, encoding: .utf8) else { throw KeychainSessionStoreError.invalidData }
        do { return try SessionCredential(identity: identity, token: token) }
        catch { throw KeychainSessionStoreError.invalidData }
    }
    public func save(_ credential: SessionCredential) throws {
        lock.lock(); defer { lock.unlock() }
        let selected: Data
        do { selected = try JSONEncoder().encode(credential.identity) }
        catch { throw KeychainSessionStoreError.invalidData }
        try write(Data(credential.token.utf8), account: account(credential.identity))
        try write(selected, account: selectedAccount)
    }
    public func delete(_ identity: SessionIdentity) throws {
        lock.lock(); defer { lock.unlock() }
        // An unreadable selection must not prevent forgetting a known credential.
        try remove(account: account(identity))
        let selected = try selectedIdentity()
        if selected == identity { try remove(account: selectedAccount) }
    }

    /// Explicit user-requested forgetting includes unselected and partially written sessions.
    public func deleteAll() throws {
        lock.lock(); defer { lock.unlock() }
        let status = access.delete(includingLocalCopies(serviceQuery()))
        if status != errSecItemNotFound { try check(status) }
    }

    private func selectedIdentity() throws -> SessionIdentity? {
        guard let data = try read(account: selectedAccount) else { return nil }
        do { return try JSONDecoder().decode(SessionIdentity.self, from: data) }
        catch { throw KeychainSessionStoreError.invalidData }
    }
    private func account(_ identity: SessionIdentity) -> String {
        // Base64 components have no ':'; two distinct pairs cannot collide.
        "credential:" + Data(identity.origin.absoluteString.utf8).base64EncodedString()
            + ":" + Data(identity.accountID.utf8).base64EncodedString()
    }
    private func query(account: String) -> [String: Any] {
        var value = serviceQuery()
        value[kSecAttrAccount as String] = account
        return value
    }
    private func serviceQuery() -> [String: Any] {
        var value: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: synchronizable]
        #if os(macOS)
        value[kSecUseDataProtectionKeychain as String] = true
        #endif
        // Deliberately omit kSecAttrAccessGroup: the signing identity's private default.
        return value
    }
    private func read(account: String) throws -> Data? {
        guard synchronizable else { return try read(query(account: account)) }
        // Sign-ins saved before iCloud Keychain was turned on move there, so other devices receive them.
        var local = query(account: account)
        local[kSecAttrSynchronizable as String] = false
        if let data = try read(query(account: account)) {
            // A leftover copy would bring a forgotten sign-in back.
            _ = access.delete(local)
            return data
        }
        guard let data = try read(local) else { return nil }
        if (try? write(data, account: account)) != nil { _ = access.delete(local) }
        return data
    }
    /// Forgetting on a synchronizing device also removes a copy that was never moved.
    private func includingLocalCopies(_ query: [String: Any]) -> [String: Any] {
        guard synchronizable else { return query }
        var value = query
        value[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        return value
    }
    private func read(_ match: [String: Any]) throws -> Data? {
        var value = match
        value[kSecMatchLimit as String] = kSecMatchLimitOne
        value[kSecReturnData as String] = true
        let (status, result) = access.copy(value)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { throw KeychainSessionStoreError.invalidData }
        return data
    }
    private func write(_ data: Data, account: String) throws {
        let match = query(account: account)
        let accessible: CFString = synchronizable ? kSecAttrAccessibleWhenUnlocked : kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let attributes: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: accessible]
        let status = access.add(match.merging(attributes) { _, new in new })
        if status == errSecDuplicateItem {
            try check(access.update(match, attributes: attributes))
        } else { try check(status) }
    }
    private func remove(account: String) throws {
        let status = access.delete(includingLocalCopies(query(account: account)))
        if status != errSecItemNotFound { try check(status) }
    }
    private func check(_ status: OSStatus) throws {
        switch status {
        case errSecSuccess: return
        case errSecInteractionNotAllowed, errSecNotAvailable: throw KeychainSessionStoreError.unavailable
        case errSecAuthFailed, errSecMissingEntitlement: throw KeychainSessionStoreError.accessDenied
        default: throw KeychainSessionStoreError.unexpectedStatus(status)
        }
    }
}
