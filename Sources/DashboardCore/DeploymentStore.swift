import Foundation
import Observation

/// Persists only the validated, credential-free deployment schema, never raw imported JSON.
@MainActor @Observable public final class DeploymentStore {
    public static let storageKey = "dashboard.deployment.v1"
    public private(set) var configuration: DeploymentConfiguration
    public private(set) var generation = 0
    public private(set) var error: String?
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard, arguments: [String] = ProcessInfo.processInfo.arguments) {
        self.defaults = defaults
        configuration = .empty
        if defaults.object(forKey: Self.storageKey) != nil {
            if let data = defaults.data(forKey: Self.storageKey), let saved = try? DeploymentConfiguration.decode(data) {
                configuration = saved
            } else {
                error = String(localized: "The saved sources could not be read. Their original data is still on this device. Open Configure sources to import a supported configuration or explicitly remove it.")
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
            let candidate = try DeploymentConfiguration.decode(data)
            let canonical = try candidate.encoded()
            defaults.set(canonical, forKey: Self.storageKey)
            configuration = candidate
            generation += 1
            error = nil
            return true
        } catch {
            self.error = "Invalid deployment configuration. Check the version, endpoints and field mappings."
            return false
        }
    }
    /// Updates only the board endpoint; never reconstructs or drops existing sources.
    @discardableResult public func saveBoardURL(_ text: String) -> Bool {
        if defaults.object(forKey: Self.storageKey) != nil,
           (defaults.data(forKey: Self.storageKey).flatMap { try? DeploymentConfiguration.decode($0) }) == nil {
            error = String(localized: "The saved sources could not be read. Import a supported source configuration in Advanced or explicitly remove it before changing the board endpoint. The original data is unchanged.")
            return false
        }
        do {
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            var candidate = configuration
            if text.isEmpty { candidate.boardURL = nil }
            else {
                guard let url = URL(string: text) else { throw ConfigurationError.invalid }
                try DeploymentConfiguration.validateEndpoint(url)
                candidate.boardURL = url
            }
            return apply(try candidate.encoded())
        } catch {
            self.error = String(localized: "Could not save the board endpoint. Use HTTPS or a local/private-network HTTP address without credentials. Only group, service, and index query parameters are supported. Your saved sources are unchanged.")
            return false
        }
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
        configuration = .empty
        generation += 1
        error = nil
    }
}
