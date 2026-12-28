import Foundation
import Observation

public struct SessionIdentity: Codable, Hashable, Sendable {
    public let origin: URL
    public let accountID: String
    public let transportPolicy: String
    public let version: Int
    public let collection: String
    public init(server: ServerAddress, accountID: String) throws {
        try self.init(server: server, accountID: accountID, policy: server.url.scheme!)
    }
    private init(server: ServerAddress, accountID: String, policy: String) throws {
        guard !accountID.isEmpty, accountID.utf8.count <= 256,
              !accountID.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw DashboardError.invalidResponse }
        self.origin = server.url
        self.accountID = accountID
        self.transportPolicy = policy
        self.version = 1
        self.collection = "users"
    }
    public init(origin: URL, accountID: String) throws {
        try self.init(server: ServerAddress(origin.absoluteString), accountID: accountID)
    }
    private enum CodingKeys: String, CodingKey { case origin, accountID, transportPolicy, version, collection }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let server = try ServerAddress(container.decode(URL.self, forKey: .origin).absoluteString)
        let policy = try container.decode(String.self, forKey: .transportPolicy)
        let legacy = policy == "developerPrivateIPv4" && (try? ServerAddress(privateNetwork: server.url.absoluteString)) == server
        guard policy == server.url.scheme || legacy,
              try container.decode(Int.self, forKey: .version) == 1,
              try container.decode(String.self, forKey: .collection) == "users" else { throw DashboardError.invalidResponse }
        // Preserve old identity bytes/semantics so Keychain selection and deletion stay scoped.
        try self.init(server: server, accountID: container.decode(String.self, forKey: .accountID), policy: policy)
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
    /// Why there is no session, when one ended while the app ran. The app keeps real computers on
    /// screen after an expiry, and returns to sample data only after the person forgets the session.
    public enum Ending: Sendable { case expired, forgotten }
    public private(set) var ending: Ending?
    private var generation = 0
    private var recoveryError = false
    private var savedIdentity: SessionIdentity?
    /// Issue time of the newest token this device tried to save. A failed save waits for the next renewal.
    private var lastSaveIssuedAt: Date?
    /// The renewal that the latest successful fetch started, if it is still running.
    private(set) var renewal: Task<Void, Never>?
    private let store: any SessionTokenStore
    private let clientFactory: @Sendable (ServerAddress) throws -> BeszelClient
    public init(store: any SessionTokenStore, clientFactory: @escaping @Sendable (ServerAddress) throws -> BeszelClient = { try BeszelClient(server: $0) }) {
        self.store = store
        self.clientFactory = clientFactory
    }
    public func cancelPending() { generation += 1; working = false }
    private func begin() -> Int { generation += 1; working = true; error = nil; recoveryError = false; canRetryRestore = false; return generation }
    private func current(_ value: Int) -> Bool { value == generation && !Task.isCancelled }
    private func attach(_ candidate: BeszelClient, identity: SessionIdentity, saved: Bool, issuedAt: Date?) async {
        let old = client
        client = candidate
        ending = nil
        self.identity = identity
        savedIdentity = saved ? identity : nil
        lastSaveIssuedAt = issuedAt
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
            let issuedAt = await next.tokenIssuedAt
            guard current(operation) else { await next.signOut(); return }
            serverAcceptedSignIn = true
            if remember { try store.save(credential) }
            else { try store.deleteAll() }
            await attach(next, identity: credential.identity, saved: remember, issuedAt: issuedAt)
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
            let server = try ServerAddress(credential.identity.origin.absoluteString)
            let next = try clientFactory(server)
            candidate = next
            try await next.restore(credential)
            do { try await next.validateSession() }
            catch {
                guard current(operation) else { await next.signOut(); return }
                if await next.authenticationInvalidated {
                    ending = .expired
                    try deleteSaved(credential.identity, rejected: credential.token)
                    throw DashboardError.authentication
                }
                recoveryError = true
                if let failure = error as? DashboardError {
                    self.error = String(localized: "Saved session could not be verified. \(failure.localizedDescription)")
                } else {
                    self.error = "Saved session could not be verified. Retrying when the server is available."
                }
            }
            let renewed = await next.credential
            let issuedAt = await next.tokenIssuedAt
            guard current(operation) else { await next.signOut(); return }
            // The old token stays valid until it expires, so a failed save can wait for the next renewal.
            if issuedAt != nil, let renewed { saveRenewed(renewed) }
            await attach(next, identity: credential.identity, saved: true, issuedAt: issuedAt)
        } catch {
            await candidate?.signOut()
            guard current(operation) else { return }
            canRetryRestore = (error as? KeychainSessionStoreError) == .unavailable
            if let failure = error as? DashboardError {
                if failure == .authentication {
                    self.error = Self.expiredMessage
                } else {
                    self.error = String(localized: "Could not restore the saved session. \(failure.localizedDescription)")
                }
            } else {
                self.error = "Could not restore the saved session. Connect to try again."
            }
        }
    }
    private static let expiredMessage = "Your saved session expired or was revoked. Connect to sign in again."
    public func handleAuthenticationFailure() async {
        guard let active = client, await active.authenticationInvalidated, active === client else { return }
        let rejected = await active.rejectedToken
        guard active === client else { return }
        if let savedIdentity, let stored = try? store.loadSelected(), stored.identity == savedIdentity, stored.token != rejected {
            // Another window or device renewed this session. Continue with its token.
            client = nil
            await active.signOut()
            await restore()
            if client == nil && !working {
                identity = nil
                self.savedIdentity = nil
                ending = .expired
                revision += 1
                if !canRetryRestore { error = Self.expiredMessage }
            }
            return
        }
        let invalidationGeneration = generation + 1
        await disconnect(forgetAll: false)
        if generation == invalidationGeneration, error == nil { error = Self.expiredMessage }
    }
    public func handleSuccessfulFetch() {
        if recoveryError { recoveryError = false; error = nil }
        guard renewal == nil, let active = client else { return }
        let operation = generation
        renewal = Task {
            await renewIfDue(active, operation: operation)
            renewal = nil
        }
    }
    private func renewIfDue(_ active: BeszelClient, operation: Int) async {
        // A failure other than a rejected token keeps the session; the next successful fetch tries again.
        do { try await active.renewIfDue() }
        catch { await handleAuthenticationFailure(); return }
        let credential = await active.credential
        let issuedAt = await active.tokenIssuedAt
        guard current(operation), active === client, let savedIdentity, let credential, credential.identity == savedIdentity,
              let issuedAt, lastSaveIssuedAt.map({ issuedAt.timeIntervalSince($0) >= BeszelClient.renewalInterval }) ?? true else { return }
        lastSaveIssuedAt = issuedAt
        saveRenewed(credential)
    }
    /// Windows and devices share the saved session. One may have forgotten it or changed account
    /// while this one was renewing, so replace only a session that is still saved.
    private func saveRenewed(_ credential: SessionCredential) {
        guard (try? store.loadSelected())?.identity == credential.identity else { return }
        try? store.save(credential)
    }
    /// Keeps a newer token that another window or device saved for the same account.
    private func deleteSaved(_ identity: SessionIdentity, rejected: String?) throws {
        if let stored = try? store.loadSelected(), stored.identity == identity, stored.token != rejected { return }
        try store.delete(identity)
    }
    public func disconnect() async { await disconnect(forgetAll: true) }
    private func disconnect(forgetAll: Bool) async {
        cancelPending()
        canRetryRestore = false
        let old = client
        client = nil
        identity = nil
        ending = forgetAll ? .forgotten : .expired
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
