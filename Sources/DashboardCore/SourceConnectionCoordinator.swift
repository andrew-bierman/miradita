import Foundation
import Observation

@MainActor @Observable public final class SourceConnectionCoordinator {
    public let authorization: SourceAuthorizationService
    public let client: OperationalClient
    public private(set) var revision = 0
    public private(set) var working = false
    public private(set) var error: String?
    public private(set) var cleanupReference: SourceAuthorizationReference?
    public init(store: any SourceCredentialStoring = KeychainSourceCredentialStore()) {
        let authorization = SourceAuthorizationService(store: store)
        self.authorization = authorization; client = OperationalClient(authorization: authorization)
    }
    private func begin() -> Bool {
        guard !working else { return false }
        working = true; error = nil; revision &+= 1
        return true
    }
    public func state(_ reference: SourceAuthorizationReference) async throws -> SourceAuthorizationService.State { try await authorization.state(reference) }
    @discardableResult public func setRemember(_ remember: Bool, for reference: SourceAuthorizationReference) async -> Bool {
        guard begin() else { return false }; defer { working = false; revision &+= 1 }
        do { try await authorization.setRemember(remember, for: reference); return true }
        catch { self.error = (error as? SourceAuthorizationError)?.localizedDescription ?? SourceAuthorizationError.secureStorage.localizedDescription; return false }
    }
    @discardableResult public func save(_ credential: SourceCredential, for reference: SourceAuthorizationReference, remember: Bool) async -> Bool {
        guard begin() else { return false }; defer { working = false; revision &+= 1 }
        do { try await authorization.save(credential, for: reference, remember: remember); return true }
        catch { self.error = (error as? SourceAuthorizationError)?.localizedDescription ?? SourceAuthorizationError.secureStorage.localizedDescription; return false }
    }
    @discardableResult public func create(_ credential: SourceCredential, origin: URL, remember: Bool, deployment: DeploymentStore, board: Bool, sourceIDs: Set<String>, expectedGeneration: Int) async -> SourceAuthorizationReference? {
        guard begin() else { return nil }; defer { working = false; revision &+= 1 }
        guard board || !sourceIDs.isEmpty else { error = "Choose at least one endpoint for this connection."; return nil }
        do {
            let reference = try SourceAuthorizationReference(origin: origin, method: credential.method)
            try await authorization.save(credential, for: reference, remember: remember)
            guard deployment.assignAuthorization(reference, replacing: nil, board: board, sourceIDs: sourceIDs, expectedGeneration: expectedGeneration) else {
                do { try await authorization.forget(reference); error = deployment.error }
                catch { cleanupReference = reference; self.error = "Settings were not saved, and the new secure record could not be removed. Retry credential cleanup." }
                return nil
            }
            return reference
        } catch {
            // Report the real cause: a bad address is not a secure-storage failure.
            self.error = (error as? SourceAuthorizationError)?.localizedDescription ?? SourceAuthorizationError.secureStorage.localizedDescription
            return nil
        }
    }
    @discardableResult public func assign(_ reference: SourceAuthorizationReference, deployment: DeploymentStore, board: Bool, sourceIDs: Set<String>, expectedGeneration: Int) async -> Bool {
        guard begin() else { return false }; defer { working = false; revision &+= 1 }
        guard board || !sourceIDs.isEmpty else { error = "Keep at least one endpoint assigned, or choose Use without authentication to remove this connection and its credentials."; return false }
        await authorization.invalidate()
        let saved = deployment.assignAuthorization(reference, replacing: reference, board: board, sourceIDs: sourceIDs, expectedGeneration: expectedGeneration)
        error = saved ? nil : deployment.error
        return saved
    }
    @discardableResult public func forget(_ reference: SourceAuthorizationReference) async -> Bool {
        guard begin() else { return false }; defer { working = false; revision &+= 1 }
        do { try await authorization.forget(reference); if cleanupReference == reference { cleanupReference = nil }; return true }
        catch { self.error = "The connection is stopped, but its saved credentials could not be removed. Retry Forget before relying on removal after relaunch."; return false }
    }
    @discardableResult public func useAnonymous(_ reference: SourceAuthorizationReference, deployment: DeploymentStore, expectedGeneration: Int) async -> Bool {
        guard begin() else { return false }; defer { working = false; revision &+= 1 }
        guard deployment.prepareAuthorization(nil, replacing: reference, board: false, sourceIDs: [], expectedGeneration: expectedGeneration) != nil else { error = deployment.error; return false }
        await authorization.invalidate()
        let previous: SourceAuthorizationService.RetainedCredential?
        do { previous = try await authorization.retainedCredential(for: reference); try await authorization.forget(reference) }
        catch { self.error = "Saved credentials could not be removed. Retry Forget before switching to anonymous access."; return false }
        guard deployment.assignAuthorization(nil, replacing: reference, board: false, sourceIDs: [], expectedGeneration: expectedGeneration) else {
            let failure = deployment.error
            do {
                if let previous { try await authorization.save(previous.credential, for: reference, remember: previous.remember) }
                error = failure
            } catch { self.error = "Anonymous access was not saved, and the previous credentials could not be restored. This protected connection needs credentials again." }
            return false
        }
        return true
    }
    /// Remove credentials for discarded connections before replacing source definitions.
    @discardableResult public func saveBoardURL(_ text: String, expectedBoardURL: URL?, deployment: DeploymentStore) async -> Bool {
        guard let data = deployment.prepareBoardURL(text, expectedBoardURL: expectedBoardURL) else { error = deployment.error; return false }
        return await replaceDeployment(data, deployment: deployment, expectedGeneration: deployment.generation)
    }
    @discardableResult public func replaceDeployment(_ data: Data, deployment: DeploymentStore, expectedGeneration: Int) async -> Bool {
        guard begin() else { return false }; defer { working = false; revision &+= 1 }
        var retained: [SourceAuthorizationReference: SourceAuthorizationService.RetainedCredential] = [:]
        var attempted: [SourceAuthorizationReference] = []
        do {
            guard deployment.matches(expectedGeneration: expectedGeneration) else { throw SourceAuthorizationError.configurationChanged }
            let candidate = try deployment.preflight(data)
            func references(_ value: DeploymentConfiguration) -> Set<SourceAuthorizationReference> {
                Set(value.sources.compactMap(\.authorization) + [value.boardAuthorization].compactMap { $0 })
            }
            await authorization.invalidate()
            let discarded = references(deployment.configuration).subtracting(references(candidate))
            for reference in discarded {
                if let previous = try await authorization.retainedCredential(for: reference) { retained[reference] = previous }
            }
            for reference in discarded {
                attempted.append(reference)
                try await authorization.forget(reference)
            }
            guard deployment.matches(expectedGeneration: expectedGeneration) else { throw SourceAuthorizationError.configurationChanged }
            if deployment.apply(data) { return true }
            error = deployment.error
        } catch is ConfigurationError, is DecodingError {
            self.error = "Invalid deployment configuration. Check the version, endpoints and field mappings."
        } catch {
            self.error = (error as? UserDefaultsStorageBudgetError)?.localizedDescription
                ?? (error as? SourceAuthorizationError)?.localizedDescription
                ?? "Sources could not be replaced. Their saved definitions are unchanged."
        }
        var restorationFailed = false
        for reference in attempted {
            guard let previous = retained[reference] else { continue }
            do { try await authorization.save(previous.credential, for: reference, remember: previous.remember) }
            catch { restorationFailed = true }
        }
        if restorationFailed { error = "Sources were not replaced, and some previous credentials could not be restored. Those protected connections need credentials again." }
        return false
    }
}
