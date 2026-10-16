import Foundation
import Observation

public struct DashboardConfiguration: Codable, Equatable, Sendable {
    public enum Density: String, Codable, CaseIterable, Hashable, Sendable {
        case compact, standard, detailed
    }
    public struct Section: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var cardIDs: [String]
        /// Position in the original import snapshot, not in a future remote response.
        public var sourcePath: SourceFieldPath?
        public init(id: String, title: String, cardIDs: [String], sourcePath: SourceFieldPath? = nil) {
            self.id = id; self.title = title; self.cardIDs = cardIDs; self.sourcePath = sourcePath
        }
    }
    public struct Binding: Codable, Equatable, Sendable {
        public var source: String
        public var hostId: String?
        public var fieldKeys: [String]?
        public var fieldLabels: [String: String]?
        public init(source: String, hostId: String? = nil, fieldKeys: [String]? = nil, fieldLabels: [String: String]? = nil) {
            self.source = source; self.hostId = hostId; self.fieldKeys = fieldKeys; self.fieldLabels = fieldLabels
        }
    }
    public struct Card: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var type: String
        public var title: String?
        public var binding: Binding
        public var compact: Bool?
        public var density: Density?
        /// Unknown requirements remain stored and resolve to an explanatory placeholder.
        public var capability: String?
        public var notice: String?
        public var presentationDensity: Density { density ?? (compact == true ? .compact : .standard) }
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.id == rhs.id && lhs.type == rhs.type && lhs.title == rhs.title && lhs.binding == rhs.binding && lhs.presentationDensity == rhs.presentationDensity && lhs.capability == rhs.capability && lhs.notice == rhs.notice
        }
        private enum CodingKeys: String, CodingKey { case id, type, title, binding, compact, density, capability, notice }
        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(id, forKey: .id)
            try values.encode(type, forKey: .type)
            try values.encodeIfPresent(title, forKey: .title)
            try values.encode(binding, forKey: .binding)
            try values.encodeIfPresent(capability, forKey: .capability)
            try values.encodeIfPresent(notice, forKey: .notice)
            // Canonical saves migrate the legacy compact flag to typed density.
            try values.encode(presentationDensity, forKey: .density)
        }
        public func selectStatistics(_ statistics: [Statistic]) -> [Statistic] {
            let keys = binding.fieldKeys ?? statistics.map(\.id)
            return keys.map { key in
                let statistic = statistics.first { $0.id == key }
                return Statistic(id: key, label: binding.fieldLabels?[key] ?? statistic?.label ?? key, value: statistic?.value ?? .missing, unit: statistic?.unit ?? "")
            }
        }
        public init(id: String, type: String, title: String? = nil, binding: Binding, compact: Bool? = nil, density: Density? = nil, capability: String? = nil, notice: String? = nil) {
            self.id = id; self.type = type; self.title = title; self.binding = binding; self.compact = compact; self.density = density; self.capability = capability; self.notice = notice
        }
    }
    public var version: Int
    public var title: String
    public var columns: Int
    public var cards: [Card]
    public var sections: [Section]?
    public var importEvidence: BoardImportEvidence?
    /// A read-only projection: loading a legacy board never migrates its saved bytes.
    public var orderedSections: [Section] {
        sections ?? [.init(id: "dashboard", title: title, cardIDs: cards.map(\.id))]
    }
    public init(version: Int = 1, title: String, columns: Int = 2, cards: [Card], sections: [Section]? = nil, importEvidence: BoardImportEvidence? = nil) {
        self.version = version; self.title = title; self.columns = columns; self.cards = cards; self.sections = sections; self.importEvidence = importEvidence
    }
    /// Network/native-layout budget stays separate from the local evidence envelope.
    public static let maximumBytes = 262_144
    public static let maximumStoredBytes = maximumBytes + BoardImportEvidence.maximumBytes + 1_024
    public static let standard = DashboardConfiguration(title: "At a glance", cards: [.init(id: "computers", type: "hosts", binding: .init(source: "beszel"))])
    public static let showcase = DashboardConfiguration(title: "Home overview", cards: standard.cards + [
        .init(id: "books", type: "statistics", title: "Audiobooks", binding: .init(source: "demo:audiobookshelf"), compact: true),
        .init(id: "media", type: "statistics", binding: .init(source: "demo:jellyfin")),
        .init(id: "services", type: "list", binding: .init(source: "demo:services"))
    ])
    public func validated() throws -> Self {
        try importEvidence?.validated()
        var layoutOnly = self
        layoutOnly.importEvidence = nil
        let budgetEncoder = JSONEncoder()
        budgetEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard try budgetEncoder.encode(layoutOnly).count <= Self.maximumBytes else { throw ConfigurationError.tooLarge }
        guard version == 1, (1...4).contains(columns), !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 120,
              cards.count <= 32, Set(cards.map(\.id)).count == cards.count else { throw ConfigurationError.invalid }
        if let sections {
            let references = sections.flatMap(\.cardIDs)
            guard sections.count <= 32, Set(sections.map(\.id)).count == sections.count,
                  sections.allSatisfy({ !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.id.count <= 80 &&
                      !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.title.count <= 120 && $0.cardIDs.count <= 32 }),
                  references.count == cards.count, Set(references) == Set(cards.map(\.id)) else { throw ConfigurationError.invalid }
        }
        for card in cards {
            guard !card.id.isEmpty, card.id.count <= 80, !card.type.isEmpty, card.type.count <= 80,
                  (card.title?.count ?? 0) <= 120, (card.notice?.count ?? 0) <= 500,
                  card.capability.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 80 }) ?? true, !card.binding.source.isEmpty, card.binding.source.count <= 120,
                  (card.binding.hostId?.count ?? 0) <= 120, (card.binding.fieldKeys?.count ?? 0) <= 32,
                  card.binding.fieldKeys?.allSatisfy({ !$0.isEmpty && $0.count <= 120 }) ?? true,
                  Set(card.binding.fieldKeys ?? []).count == (card.binding.fieldKeys?.count ?? 0),
                  (card.binding.fieldLabels?.count ?? 0) <= 32,
                  card.binding.fieldLabels?.allSatisfy({ key, value in
                      !key.isEmpty && key.count <= 120 && value.count <= 120 && (card.binding.fieldKeys?.contains(key) ?? true)
                  }) ?? true else { throw ConfigurationError.invalid }
        }
        return self
    }
    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumStoredBytes else { throw ConfigurationError.tooLarge }
        do {
            let candidate = try JSONDecoder().decode(Self.self, from: data)
            guard data.count <= maximumBytes || candidate.importEvidence != nil else { throw ConfigurationError.tooLarge }
            return try candidate.validated()
        }
        catch let error as ConfigurationError { throw error }
        catch { throw ConfigurationError.invalid }
    }
    public func encoded() throws -> Data {
        _ = try validated()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        if data.count <= Self.maximumStoredBytes { return data }
        // Pretty-print nesting can expand independently valid evidence. Keep the layout and
        // save a visible unavailable receipt instead of silently dropping part of its tree.
        guard let evidence = importEvidence else { throw ConfigurationError.tooLarge }
        var receiptOnly = self
        receiptOnly.importEvidence = evidence.unavailable("Original import evidence exceeds the combined local storage budget after encoding. No partial board or report was saved. Re-preview the source to inspect it.")
        let receipt = try encoder.encode(receiptOnly)
        guard receipt.count <= Self.maximumStoredBytes else { throw ConfigurationError.tooLarge }
        return receipt
    }
}
public enum ConfigurationError: LocalizedError {
    case invalid, tooLarge, download
    case featureUnavailable(String)
    public var errorDescription: String? {
        switch self {
        case .featureUnavailable(let reason): reason
        case .invalid: String(localized: "Invalid configuration. Use version 1, 1–4 columns, and at most 32 cards with unique IDs.")
        case .tooLarge: String(localized: "Configuration exceeds its supported size limit.")
        case .download: String(localized: "Could not load configuration. Use an HTTPS URL without credentials, query, or fragment. Redirects are not accepted.")
        }
    }
}
@MainActor @Observable public final class ConfigurationStore {
    public static let storageKey = "dashboard.configuration.v1"
    public private(set) var configuration: DashboardConfiguration
    public private(set) var error: String?
    public private(set) var loading = false
    private let defaults: UserDefaults
    public let policy: CapabilityPolicy
    public init(defaults: UserDefaults = .standard, arguments: [String] = ProcessInfo.processInfo.arguments, policy: CapabilityPolicy = .current) {
        self.defaults = defaults
        self.policy = policy
        configuration = .standard
        if defaults.object(forKey: Self.storageKey) != nil {
            if let data = defaults.data(forKey: Self.storageKey), let saved = try? DashboardConfiguration.decode(data) {
                configuration = saved
            } else {
                error = String(localized: "The saved dashboard could not be read. Its original data is still on this device. Open Configure dashboard to import a supported layout or explicitly reset it.")
            }
        }
        #if DEBUG
        if let index = arguments.firstIndex(of: "--dashboard-json") {
            if arguments.indices.contains(index + 1) { apply(Data(arguments[index + 1].utf8)) }
            else { error = "The dashboard launch argument is missing its JSON value." }
        }
        #endif
    }
    @discardableResult public func apply(_ data: Data) -> Bool {
        do {
            let candidate = try Self.preview(data, policy: policy)
            let canonical = try candidate.encoded()
            let saved = try DashboardConfiguration.decode(canonical)
            defaults.set(canonical, forKey: Self.storageKey)
            configuration = saved; error = nil
            return true
        } catch { self.error = (error as? ConfigurationError ?? .invalid).localizedDescription; return false }
    }
    /// Validates an import for review without changing the saved dashboard.
    public static func preview(_ data: Data, policy: CapabilityPolicy = .current) throws -> DashboardConfiguration {
        do {
            guard data.count <= DashboardConfiguration.maximumStoredBytes else { throw ConfigurationError.tooLarge }
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let candidate: DashboardConfiguration
            if object?["version"] != nil {
                candidate = try DashboardConfiguration.decode(data)
            } else {
                guard data.count <= DashboardConfiguration.maximumBytes else { throw ConfigurationError.tooLarge }
                guard policy.allows(.homarrImport) else {
                    throw ConfigurationError.featureUnavailable("Homarr import is unavailable in this build. Existing native configurations are preserved.")
                }
                candidate = try HomarrBoardImporter.decode(data)
            }
            _ = try candidate.encoded()
            return candidate
        } catch { throw error as? ConfigurationError ?? .invalid }
    }
    public nonisolated static func allowedURL(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil else { return nil }
        return parts.url
    }
    static func downloadSession(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        configuration.httpCookieStorage = nil; configuration.urlCredentialStorage = nil; configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 20; configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration, delegate: ConfigDownloadDelegate(), delegateQueue: nil)
    }
    @discardableResult public func load(from text: String) async -> DashboardConfiguration? {
        await load(from: text, session: Self.downloadSession())
    }
    @discardableResult func load(from text: String, session: URLSession) async -> DashboardConfiguration? {
        defer { session.invalidateAndCancel() }
        guard !loading else { return nil }
        guard let url = Self.allowedURL(text) else { error = ConfigurationError.download.localizedDescription; return nil }
        loading = true; error = nil
        defer { loading = false }
        do {
            let (bytes, response) = try await session.bytes(from: url)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200 else { throw ConfigurationError.download }
            guard response.expectedContentLength <= DashboardConfiguration.maximumBytes else { throw ConfigurationError.tooLarge }
            var data = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard data.count < DashboardConfiguration.maximumBytes else { throw ConfigurationError.tooLarge }
                data.append(byte)
            }
            try Task.checkCancellation()
            return try Self.preview(data, policy: policy)
        } catch is CancellationError { }
        catch let error as URLError where error.code == .cancelled { }
        catch { self.error = (error as? ConfigurationError ?? .download).localizedDescription }
        return nil
    }
}
final class ConfigDownloadDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}
