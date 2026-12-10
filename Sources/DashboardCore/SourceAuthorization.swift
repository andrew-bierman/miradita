import Foundation

public enum SourceAuthorizationError: Error, LocalizedError, Equatable {
    case invalidOrigin, invalidCredential, originMismatch, credentialsRequired, credentialsRejected, secureStorage, configurationChanged
    public var errorDescription: String? {
        switch self {
        case .invalidOrigin: "Enter an HTTP or HTTPS server address without embedded credentials."
        case .invalidCredential: "Enter valid credentials. Basic usernames cannot contain a colon; bearer tokens cannot contain whitespace or control characters."
        case .originMismatch: "This connection belongs to a different server. Choose credentials for this exact address."
        case .credentialsRequired: "This source needs credentials. Open its connection in Settings."
        case .credentialsRejected: "The server rejected these credentials. Open the source connection in Settings to correct them."
        case .secureStorage: "Secure source storage is unavailable. Your saved settings were not changed."
        case .configurationChanged: "This connection changed. Reopen its settings before saving."
        }
    }
}

public struct SourceAuthorizationReference: Codable, Hashable, Identifiable, Sendable {
    public enum Method: String, Codable, Sendable, CaseIterable { case basic, bearer }
    public let id: UUID
    public let origin: URL
    public let method: Method
    public let version: Int
    public init(id: UUID = UUID(), origin: URL, method: Method) throws {
        self.id = id; self.origin = try Self.origin(of: origin); self.method = method; version = 1
    }
    public static func origin(of url: URL) throws -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true,
              !url.absoluteString.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0) })
        else { throw SourceAuthorizationError.invalidOrigin }
        parts.scheme = scheme; parts.host = host.lowercased()
        if parts.port == (scheme == "https" ? 443 : 80) { parts.port = nil }
        parts.path = ""; parts.query = nil; parts.fragment = nil
        guard let origin = parts.url else { throw SourceAuthorizationError.invalidOrigin }
        return origin
    }
    public func validate(endpoint: URL) throws {
        guard try Self.origin(of: endpoint) == origin else { throw SourceAuthorizationError.originMismatch }
    }
    private enum CodingKeys: String, CodingKey { case id, origin, method, version }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(Int.self, forKey: .version) == 1 else { throw ConfigurationError.invalid }
        try self.init(id: c.decode(UUID.self, forKey: .id), origin: c.decode(URL.self, forKey: .origin), method: c.decode(Method.self, forKey: .method))
    }
}

/// Only the private secure store may serialize secrets. Reflection and logging are redacted.
public struct SourceCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let method: SourceAuthorizationReference.Method
    let username: String
    let secret: String
    public init(method: SourceAuthorizationReference.Method, username: String = "", secret: String) throws {
        guard !secret.isEmpty, secret.utf8.count <= 65_536,
              method != .basic || (!username.isEmpty && username.utf8.count <= 65_536 && !username.contains(":") && !username.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)),
              method != .bearer || !secret.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) })
        else { throw SourceAuthorizationError.invalidCredential }
        self.method = method; self.username = username; self.secret = secret
    }
    var header: String {
        switch method {
        case .basic: "Basic " + Data((username + ":" + secret).utf8).base64EncodedString()
        case .bearer: "Bearer " + secret
        }
    }
    public var description: String { "SourceCredential(<redacted>)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["credential": "<redacted>"]) }
}

public protocol SourceCredentialStoring: Sendable {
    func load(_ reference: SourceAuthorizationReference) throws -> SourceCredential?
    func save(_ credential: SourceCredential, for reference: SourceAuthorizationReference) throws
    func delete(_ reference: SourceAuthorizationReference) throws
}

public final class MemorySourceCredentialStore: SourceCredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [SourceAuthorizationReference: SourceCredential] = [:]
    public init() {}
    public func load(_ reference: SourceAuthorizationReference) -> SourceCredential? { lock.withLock { values[reference] } }
    public func save(_ credential: SourceCredential, for reference: SourceAuthorizationReference) { lock.withLock { values[reference] = credential } }
    public func delete(_ reference: SourceAuthorizationReference) { lock.withLock { values[reference] = nil } }
}

public actor SourceAuthorizationService {
    struct RetainedCredential: Sendable {
        let credential: SourceCredential
        let remember: Bool
    }
    public enum State: Sendable, Equatable { case missing, remembered, sessionOnly }
    private let store: any SourceCredentialStoring
    private var temporary: [SourceAuthorizationReference: SourceCredential] = [:]
    private var forgotten: Set<SourceAuthorizationReference> = []
    public private(set) var revision: UInt64 = 0
    public init(store: any SourceCredentialStoring = MemorySourceCredentialStore()) { self.store = store }
    private func secure<T>(_ operation: () throws -> T) throws -> T {
        do { return try operation() } catch { throw SourceAuthorizationError.secureStorage }
    }
    public func invalidate() { revision &+= 1 }
    func retainedCredential(for reference: SourceAuthorizationReference) throws -> RetainedCredential? {
        if forgotten.contains(reference) { return nil }
        if let credential = temporary[reference] { return RetainedCredential(credential: credential, remember: false) }
        return try secure { try store.load(reference) }.map { RetainedCredential(credential: $0, remember: true) }
    }
    public func setRemember(_ remember: Bool, for reference: SourceAuthorizationReference) throws {
        guard !forgotten.contains(reference), let credential = try temporary[reference] ?? secure({ try store.load(reference) }) else { throw SourceAuthorizationError.credentialsRequired }
        try save(credential, for: reference, remember: remember)
    }
    public func state(_ reference: SourceAuthorizationReference) throws -> State {
        if forgotten.contains(reference) { return .missing }
        if temporary[reference] != nil { return .sessionOnly }
        return try secure { try store.load(reference) } == nil ? .missing : .remembered
    }
    public func save(_ credential: SourceCredential, for reference: SourceAuthorizationReference, remember: Bool) throws {
        guard credential.method == reference.method else { throw SourceAuthorizationError.invalidCredential }
        invalidate()
        // Delete durable data before accepting a session-only replacement.
        if remember { try secure { try store.save(credential, for: reference) } }
        else { try secure { try store.delete(reference) } }
        temporary[reference] = remember ? nil : credential
        forgotten.remove(reference)
    }
    public func forget(_ reference: SourceAuthorizationReference) throws {
        invalidate(); temporary[reference] = nil; forgotten.insert(reference)
        try secure { try store.delete(reference) }
    }
    func header(for endpoint: URL, reference: SourceAuthorizationReference?) throws -> String? {
        guard let reference else { return nil }
        try reference.validate(endpoint: endpoint)
        guard !forgotten.contains(reference), let credential = try temporary[reference] ?? secure({ try store.load(reference) }), credential.method == reference.method
        else { throw SourceAuthorizationError.credentialsRequired }
        return credential.header
    }
    public func check(revision expected: UInt64) throws {
        guard revision == expected else { throw CancellationError() }
    }
}
