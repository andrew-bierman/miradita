import Foundation
import Observation

public struct SessionIdentity: Codable, Hashable, Sendable {
    public let origin: URL
    public let accountID: String
    public let transportPolicy: String
    public let version: Int
    public let collection: String
    public init(server: ServerAddress, accountID: String) throws {
        guard !accountID.isEmpty, accountID.utf8.count <= 256,
              !accountID.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw DashboardError.invalidResponse }
        self.origin = server.url
        self.accountID = accountID
        self.transportPolicy = server.url.scheme == "https" ? "https" : "developerPrivateIPv4"
        self.version = 1
        self.collection = "users"
    }
    public init(origin: URL, accountID: String) throws {
        let server: ServerAddress
        #if DEBUG
        if origin.scheme == "http" { server = try ServerAddress(privateNetwork: origin.absoluteString) }
        else { server = try ServerAddress(origin.absoluteString) }
        #else
        server = try ServerAddress(origin.absoluteString)
        #endif
        try self.init(server: server, accountID: accountID)
    }
    private enum CodingKeys: String, CodingKey { case origin, accountID, transportPolicy, version, collection }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(origin: container.decode(URL.self, forKey: .origin), accountID: container.decode(String.self, forKey: .accountID))
        guard try container.decode(String.self, forKey: .transportPolicy) == transportPolicy,
              try container.decode(Int.self, forKey: .version) == version,
              try container.decode(String.self, forKey: .collection) == collection else { throw DashboardError.invalidResponse }
    }
}

/// Deliberately not Codable: only the credential store may serialize the secret.
public struct SessionCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let identity: SessionIdentity
    public let token: String
    public init(identity: SessionIdentity, token: String) throws {
        guard !token.isEmpty, token.utf8.count <= 65536,
              !token.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) else { throw DashboardError.invalidResponse }
        self.identity = identity
        self.token = token
    }
    public var description: String { "SessionCredential(<redacted>)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["credential": "<redacted>"]) }
}

public protocol SessionTokenStore: Sendable {
    func loadSelected() throws -> SessionCredential?
    func save(_ credential: SessionCredential) throws
    func delete(_ identity: SessionIdentity) throws
    func deleteAll() throws
}

@MainActor @Observable public final class BeszelSessionCoordinator {
    public private(set) var client: BeszelClient?
    public private(set) var identity: SessionIdentity?
    public private(set) var working = false
    public private(set) var error: String?
    public private(set) var revision = 0
    public private(set) var canRetryRestore = false
    private var generation = 0
    private var recoveryError = false
    private var savedIdentity: SessionIdentity?
    private let store: any SessionTokenStore
    private let clientFactory: @Sendable (ServerAddress) throws -> BeszelClient
    public init(store: any SessionTokenStore, clientFactory: @escaping @Sendable (ServerAddress) throws -> BeszelClient = { try BeszelClient(server: $0) }) {
        self.store = store
        self.clientFactory = clientFactory
    }
    public func cancelPending() { generation += 1; working = false }
    private func begin() -> Int { generation += 1; working = true; error = nil; recoveryError = false; canRetryRestore = false; return generation }
    private func current(_ value: Int) -> Bool { value == generation && !Task.isCancelled }
    private func attach(_ candidate: BeszelClient, identity: SessionIdentity, saved: Bool) async {
        let old = client
        client = candidate
        self.identity = identity
        savedIdentity = saved ? identity : nil
        revision += 1
        await old?.signOut()
    }
    public func signIn(server: ServerAddress, email: String, password: String, remember: Bool = true) async {
        let operation = begin()
        defer { if generation == operation { working = false } }
        var candidate: BeszelClient?
        var serverAcceptedSignIn = false
        do {
            let next = try clientFactory(server)
            candidate = next
            let credential = try await next.authenticate(email: email, password: password)
            guard current(operation) else { await next.signOut(); return }
            serverAcceptedSignIn = true
            if remember { try store.save(credential) }
            else { try store.deleteAll() }
            await attach(next, identity: credential.identity, saved: remember)
        } catch {
            await candidate?.signOut()
            guard current(operation) else { return }
            if serverAcceptedSignIn {
                self.error = remember
                    ? "The server accepted sign-in, but this device could not save the session securely. Turn off Remember to use this app session only, or retry secure storage."
                    : "The server accepted sign-in, but this device could not remove its previously saved session. Retry before using a session without Remember."
            } else if let failure = error as? DashboardError {
                self.error = failure == .authentication
                    ? "The server rejected sign-in. Check your existing Beszel email and password."
                    : failure.localizedDescription
            } else {
                self.error = "Sign-in could not finish. Please retry."
            }
        }
    }
    public func restore() async {
        guard client == nil else { return }
        let operation = begin()
        defer { if generation == operation { working = false } }
        var candidate: BeszelClient?
        do {
            guard let credential = try store.loadSelected() else { return }
            let server: ServerAddress
            if credential.identity.origin.scheme == "https" { server = try ServerAddress(credential.identity.origin.absoluteString) }
            else {
                #if DEBUG
                guard credential.identity.transportPolicy == "developerPrivateIPv4" else { throw DashboardError.unsafeURL }
                server = try ServerAddress(privateNetwork: credential.identity.origin.absoluteString)
                #else
                throw DashboardError.unsafeURL
                #endif
            }
            let next = try clientFactory(server)
            candidate = next
            try await next.restore(credential)
            do { try await next.validateSession() }
            catch {
                guard current(operation) else { await next.signOut(); return }
                if await next.authenticationInvalidated {
                    try store.delete(credential.identity)
                    throw DashboardError.authentication
                }
                recoveryError = true
                self.error = "Saved session could not be verified. Retrying when the server is available."
            }
            guard current(operation) else { await next.signOut(); return }
            await attach(next, identity: credential.identity, saved: true)
        } catch {
            await candidate?.signOut()
            guard current(operation) else { return }
            canRetryRestore = (error as? KeychainSessionStoreError) == .unavailable
            self.error = "Could not restore the saved session. Connect to try again."
        }
    }
    public func handleAuthenticationFailure() async {
        guard let active = client, await active.authenticationInvalidated, active === client else { return }
        let invalidationGeneration = generation + 1
        await disconnect(forgetAll: false)
        if generation == invalidationGeneration, error == nil { error = "Your saved session expired or was revoked. Connect to sign in again." }
    }
    public func handleSuccessfulFetch() {
        if recoveryError { recoveryError = false; error = nil }
    }
    public func disconnect() async { await disconnect(forgetAll: true) }
    private func disconnect(forgetAll: Bool) async {
        cancelPending()
        canRetryRestore = false
        let old = client
        client = nil
        identity = nil
        revision += 1
        error = nil
        do {
            if forgetAll { try store.deleteAll() }
            else if let savedIdentity { try store.delete(savedIdentity) }
            savedIdentity = nil
        } catch { self.error = "Disconnected, but the saved session could not be removed. Try Disconnect again." }
        await old?.signOut()
    }
}
