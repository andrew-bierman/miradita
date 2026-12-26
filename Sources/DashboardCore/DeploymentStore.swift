import Foundation
import Observation

/// Persists only the validated, credential-free deployment schema, never raw imported JSON.
@MainActor @Observable public final class DeploymentStore {
    public static let storageKey = "dashboard.deployment.v1"
    public private(set) var configuration: DeploymentConfiguration
    public private(set) var generation = 0
    public private(set) var error: String?
    private let defaults: UserDefaults
    private let storageBudgetBytes: Int?
    private var persistedValue: NSObject?

    public init(defaults: UserDefaults = .standard, arguments: [String] = ProcessInfo.processInfo.arguments, storageBudgetBytes: Int? = UserDefaultsStorageBudget.platformMaximumBytes) {
        self.defaults = defaults
        self.storageBudgetBytes = storageBudgetBytes
        configuration = .empty
        persistedValue = defaults.object(forKey: Self.storageKey) as? NSObject
        if defaults.object(forKey: Self.storageKey) != nil {
            if let data = defaults.data(forKey: Self.storageKey), let saved = try? DeploymentConfiguration.decode(data) {
                configuration = saved
            } else {
                error = String(localized: "The saved sources could not be read. Their original data is still on this device. Open Settings → Homepage sources → Advanced: source JSON to import a supported configuration or explicitly remove it.")
            }
        }
        #if DEBUG
        if let index = arguments.firstIndex(of: "--deployment-json") {
            if arguments.indices.contains(index + 1) { apply(Data(arguments[index + 1].utf8)) }
            else { error = "The deployment launch argument is missing its JSON value." }
        }
        #endif
    }
    @discardableResult public func apply(_ data: Data) -> Bool {
        do {
            let candidate = try preflight(data)
            let canonical = try candidate.encoded()
            defaults.set(canonical, forKey: Self.storageKey)
            persistedValue = canonical as NSData
            configuration = candidate
            generation += 1
            error = nil
            return true
        } catch {
            self.error = (error as? UserDefaultsStorageBudgetError)?.localizedDescription ?? "Invalid deployment configuration. Check the version, endpoints and field mappings."
            return false
        }
    }
    /// False when stored sources cannot be decoded; the empty in-memory value is then not a deletion.
    var hasReadableConfiguration: Bool {
        guard defaults.object(forKey: Self.storageKey) != nil else { return true }
        return defaults.data(forKey: Self.storageKey).flatMap { try? DeploymentConfiguration.decode($0) } != nil
    }
    /// Replaces the sources from sync or version history, throwing before anything is written.
    func replace(with candidate: DeploymentConfiguration) throws {
        guard matches(expectedGeneration: generation) else { throw SourceAuthorizationError.configurationChanged }
        let data = try candidate.encoded()
        _ = try preflight(data)
        guard apply(data) else { throw ConfigurationError.invalid }
    }
    func preflight(_ data: Data) throws -> DeploymentConfiguration {
        let candidate = try DeploymentConfiguration.decode(data)
        try UserDefaultsStorageBudget.validate(current: defaults.dictionaryRepresentation(), setting: [Self.storageKey: try candidate.encoded()], maximumBytes: storageBudgetBytes)
        return candidate
    }
    /// Whole-document edits own the version captured when their draft opened.
    func matches(expectedGeneration: Int) -> Bool {
        guard generation == expectedGeneration else { error = SourceAuthorizationError.configurationChanged.localizedDescription; return false }
        guard (defaults.object(forKey: Self.storageKey) as? NSObject) == persistedValue else {
            error = SourceAuthorizationError.configurationChanged.localizedDescription; return false
        }
        return true
    }
    /// A board-only edit owns its captured board value, while merging current source assignments.
    func prepareBoardURL(_ text: String, expectedBoardURL: URL?) -> Data? {
        guard canEditBoardURL() else { return nil }
        guard configuration.boardURL == expectedBoardURL else {
            error = "The saved board endpoint changed while this draft was open. Your entry is still here. Reload the saved sources before replacing that endpoint."
            return nil
        }
        guard matches(expectedGeneration: generation) else { return nil }
        do {
            let data = try boardURLData(text)
            _ = try preflight(data)
            return data
        } catch {
            setBoardURLError(error)
            return nil
        }
    }
    private func boardURLData(_ text: String) throws -> Data {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidate = configuration
        if text.isEmpty { candidate.boardURL = nil; candidate.boardAuthorization = nil }
        else {
            guard let url = URL(string: text) else { throw ConfigurationError.invalid }
            try DeploymentConfiguration.validateEndpoint(url)
            candidate.boardURL = url
        }
        return try candidate.encoded()
    }
    private func setBoardURLError(_ error: Error) {
        self.error = error is SourceAuthorizationError
            ? "This board still uses credentials for a different server. In Source credentials, choose Use without authentication before changing servers, then add the new server’s credentials. Your saved sources are unchanged."
            : (error as? UserDefaultsStorageBudgetError)?.localizedDescription
                ?? String(localized: "Could not save the board endpoint. Use HTTP or HTTPS without embedded credentials. Only group, service, and index query parameters are supported. Your saved sources are unchanged.")
    }
    /// Updates only the board endpoint; never reconstructs or drops existing sources.
    @discardableResult public func saveBoardURL(_ text: String) -> Bool {
        guard canEditBoardURL() else { return false }
        do {
            return apply(try boardURLData(text))
        } catch {
            setBoardURLError(error)
            return false
        }
    }
    private func canEditBoardURL() -> Bool {
        if defaults.object(forKey: Self.storageKey) != nil,
           (defaults.data(forKey: Self.storageKey).flatMap { try? DeploymentConfiguration.decode($0) }) == nil {
            error = String(localized: "The saved sources could not be read. Import a supported source configuration in Advanced or explicitly remove it before changing the board endpoint. The original data is unchanged.")
            return false
        }
        return true
    }
    /// The caller supplies the source captured when the draft opened, not a fresh lookup at save time.
    /// Only its fields change; the latest unrelated stored settings are preserved.
    @discardableResult public func saveFields(expectedSource: OperationalSource, fields: [OperationalField]) -> Bool {
        let sourceID = expectedSource.id
        guard configuration.source(id: sourceID) == expectedSource else {
            error = "This source changed or was removed since the draft opened. Reopen its settings before saving fields. Nothing was changed."
            return false
        }
        guard let data = defaults.data(forKey: Self.storageKey),
              var candidate = try? DeploymentConfiguration.decode(data) else {
            error = "The saved sources are missing or could not be read. Reopen source settings or import a supported configuration. The original stored data is unchanged."
            return false
        }
        guard let index = candidate.sources.firstIndex(where: { $0.id == sourceID }),
              candidate.sources[index] == expectedSource else {
            error = "This source changed or was removed since these settings were loaded. Reopen it before saving fields. Nothing was changed."
            return false
        }
        candidate.sources[index].fields = fields
        do {
            return apply(try candidate.encoded())
        } catch {
            self.error = "These fields are not valid for this source. Check field identities, paths, types and presentation settings. Your saved sources are unchanged."
            return false
        }
    }
    public func reset() {
        defaults.removeObject(forKey: Self.storageKey)
        persistedValue = nil
        configuration = .empty
        generation += 1
        error = nil
    }

    /// Assign only the captured connection draft; preserve other sources and credentials.
    @discardableResult public func assignAuthorization(_ reference: SourceAuthorizationReference?, replacing previous: SourceAuthorizationReference?, board: Bool, sourceIDs: Set<String>, expectedGeneration: Int) -> Bool {
        guard let data = prepareAuthorization(reference, replacing: previous, board: board, sourceIDs: sourceIDs, expectedGeneration: expectedGeneration) else { return false }
        return apply(data)
    }

    func prepareAuthorization(_ reference: SourceAuthorizationReference?, replacing previous: SourceAuthorizationReference?, board: Bool, sourceIDs: Set<String>, expectedGeneration: Int) -> Data? {
        guard matches(expectedGeneration: expectedGeneration), sourceIDs.isSubset(of: Set(configuration.sources.map(\.id))) else {
            error = SourceAuthorizationError.configurationChanged.localizedDescription; return nil
        }
        var candidate = configuration
        if let reference {
            let occupiedSource = candidate.sources.contains { sourceIDs.contains($0.id) && $0.authorization != nil && $0.authorization != reference }
            let occupiedBoard = board && candidate.boardAuthorization != nil && candidate.boardAuthorization != reference
            guard !occupiedSource, !occupiedBoard else {
                error = "An endpoint already uses another connection. Edit that connection or choose Use without authentication there before assigning a replacement."; return nil
            }
        }
        if let previous {
            if candidate.boardAuthorization == previous { candidate.boardAuthorization = nil }
            for index in candidate.sources.indices where candidate.sources[index].authorization == previous { candidate.sources[index].authorization = nil }
        }
        if board {
            guard candidate.boardURL != nil else { error = SourceAuthorizationError.configurationChanged.localizedDescription; return nil }
            candidate.boardAuthorization = reference
        }
        for index in candidate.sources.indices where sourceIDs.contains(candidate.sources[index].id) { candidate.sources[index].authorization = reference }
        do {
            let data = try candidate.encoded()
            _ = try preflight(data)
            return data
        } catch {
            self.error = (error as? UserDefaultsStorageBudgetError)?.localizedDescription ?? SourceAuthorizationError.originMismatch.localizedDescription
            return nil
        }
    }
}
