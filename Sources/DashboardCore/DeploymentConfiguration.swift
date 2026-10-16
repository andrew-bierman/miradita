import Foundation

public struct OperationalField: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case count, number, text, boolean }
    public var key: String
    /// Omitted by legacy configurations, where key selects a top-level field.
    public var path: SourceFieldPath?
    public var label: String
    public var kind: Kind
    public var unit: String
    public var detail: String
    public var healthStates: [String: HealthState]?
    public var range: GaugeRange?
    public init(key: String, label: String, kind: Kind = .text, unit: String = "", detail: String = "", healthStates: [String: HealthState]? = nil, range: GaugeRange? = nil, path: SourceFieldPath? = nil) {
        self.path = path
        self.key = key; self.label = label; self.kind = kind; self.unit = unit; self.detail = detail
        self.healthStates = healthStates; self.range = range
    }
}
public struct OperationalSource: Codable, Hashable, Identifiable, Sendable {
    public enum Presentation: String, Codable, Sendable { case statistics, list, health, gauges, timeSeries }
    public struct Freshness: Codable, Hashable, Sendable {
        public var stateKey = "state", ageKey = "age", freshValue = "Fresh", staleValue = "Stale", authenticationValue = "Credential required"
        public var timestampKey: String?
        public init() {}
    }
    public struct HomepageBinding: Codable, Hashable, Sendable {
        public var group: String, service: String
        public var index: Int
        public init(group: String, service: String, index: Int = 0) { self.group = group; self.service = service; self.index = index }
    }
    public struct ActivityBinding: Codable, Hashable, Sendable {
        public var host: String
        public var provider: ActivityProvider
        public init(host: String, provider: ActivityProvider) { self.host = host; self.provider = provider }
    }
    /// Omitted in older configurations: the source is live. Fixtures must opt in explicitly.
    public var provenance: SourceProvenance?
    public var activity: ActivityBinding?
    public var id: String
    public var title: String
    public var presentation: Presentation
    public var endpoint: URL
    public var fields: [OperationalField]
    public var staleAfter: TimeInterval
    public var freshness: Freshness?
    public var homepage: HomepageBinding?
    public var homepageBeszel: HomepageBeszelBinding?
    public var rawValue: String { id }
    public var family: WidgetConfig.Family {
        switch presentation { case .statistics: .statistics; case .list: .list; case .health: .health; case .gauges: .gauges; case .timeSeries: .timeSeries }
    }
    public var emptyValue: WidgetValue {
        switch presentation { case .statistics: .statistics([]); case .list: .list([]); case .health: .health([]); case .gauges: .gauges([]); case .timeSeries: .timeSeries([]) }
    }
    public init(id: String, title: String, presentation: Presentation, endpoint: URL, fields: [OperationalField], staleAfter: TimeInterval = 180, freshness: Freshness? = nil, homepage: HomepageBinding? = nil, activity: ActivityBinding? = nil, provenance: SourceProvenance = .live, homepageBeszel: HomepageBeszelBinding? = nil) {
        self.provenance = provenance
        self.homepageBeszel = homepageBeszel
        self.id = id; self.title = title; self.presentation = presentation; self.endpoint = endpoint; self.fields = fields
        self.staleAfter = staleAfter; self.freshness = freshness; self.homepage = homepage; self.activity = activity
    }
    public func validated() throws -> Self {
        guard !id.isEmpty, id.count <= 120, !title.isEmpty, title.count <= 120,
              fields.count <= 32, (activity != nil || !fields.isEmpty), Set(fields.map(\.key)).count == fields.count,
              fields.allSatisfy({ !$0.key.isEmpty && $0.key.count <= 120 && $0.label.count <= 120 && $0.unit.count <= 80 && $0.detail.count <= 240 }),
              staleAfter.isFinite, (0...86400).contains(staleAfter) else { throw ConfigurationError.invalid }
        if presentation == .timeSeries {
            guard freshness != nil, staleAfter > 0 else { throw ConfigurationError.invalid }
        }
        for field in fields {
            if let path = field.path {
                guard homepageBeszel == nil, !SourceDocument.isCredentialKey(field.key),
                      !path.components.contains(where: {
                          if case .key(let key) = $0 { return SourceDocument.isCredentialKey(key) }
                          return false
                      }) else { throw ConfigurationError.invalid }
            }
            if let states = field.healthStates {
                guard !states.isEmpty, states.count <= 16, states.keys.allSatisfy({ !$0.isEmpty && $0.count <= 120 }) else { throw ConfigurationError.invalid }
            }
            if let range = field.range { guard range.isValid else { throw ConfigurationError.invalid } }
            if presentation == .health { guard field.healthStates != nil else { throw ConfigurationError.invalid } }
            if presentation == .timeSeries { guard field.kind == .number || field.kind == .count else { throw ConfigurationError.invalid } }
            if presentation == .gauges { guard (field.kind == .number || field.kind == .count), field.range != nil else { throw ConfigurationError.invalid } }
        }
        if let timestampKey = freshness?.timestampKey { guard !timestampKey.isEmpty, timestampKey.count <= 120 else { throw ConfigurationError.invalid } }
        if let activity {
            guard presentation == .list, fields.isEmpty, freshness == nil,
                  AgentActivitySummary.validAlias(activity.host) else { throw ConfigurationError.invalid }
        }
        try DeploymentConfiguration.validateEndpoint(endpoint, allowsHomepageSystems: homepageBeszel != nil)
        try homepageBeszel?.validate(source: self)
        if let homepage { guard homepage.index >= 0, homepage.index < 32, !homepage.group.isEmpty, !homepage.service.isEmpty, homepage.group.count <= 120, homepage.service.count <= 120 else { throw ConfigurationError.invalid } }
        if let freshness {
            guard [freshness.stateKey, freshness.ageKey, freshness.freshValue, freshness.staleValue, freshness.authenticationValue].allSatisfy({ !$0.isEmpty && $0.count <= 120 }),
                  Set([freshness.freshValue, freshness.staleValue, freshness.authenticationValue]).count == 3 else { throw ConfigurationError.invalid }
        }
        return self
    }
}
/// User-supplied endpoint and projection configuration. No credentials or deployment defaults.
public struct DeploymentConfiguration: Codable, Sendable {
    public var version: Int = 1
    public var boardURL: URL?
    public var sources: [OperationalSource]
    public static let empty = DeploymentConfiguration(sources: [])
    public init(boardURL: URL? = nil, sources: [OperationalSource]) { self.boardURL = boardURL; self.sources = sources }
    public func source(id: String) -> OperationalSource? { sources.first { $0.id == id } }
    public func validated() throws -> Self {
        let bindings = sources.compactMap(\.homepage)
        guard version == 1, sources.count <= 32, Set(sources.map(\.id)).count == sources.count, Set(bindings).count == bindings.count else { throw ConfigurationError.invalid }
        if let boardURL { try Self.validateEndpoint(boardURL) }
        for source in sources { _ = try source.validated() }
        return self
    }
    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 262_144 else { throw ConfigurationError.invalid }
        do { return try JSONDecoder().decode(Self.self, from: data).validated() } catch { throw ConfigurationError.invalid }
    }
    public func encoded() throws -> Data {
        let data = try JSONEncoder().encode(validated())
        guard data.count <= 262_144 else { throw ConfigurationError.invalid }
        return data
    }
    static func validateEndpoint(_ url: URL, allowsHomepageSystems: Bool = false) throws {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.fragment == nil, parts.port.map({ (1...65535).contains($0) }) ?? true,
              !(parts.queryItems ?? []).contains(where: { !(allowsHomepageSystems ? ["group", "service", "index", "endpoint"] : ["group", "service", "index"]).contains($0.name) }) else { throw ConfigurationError.invalid }
        if parts.scheme?.lowercased() == "http" {
            let lower = host.lowercased()
            let components = lower.split(separator: ".", omittingEmptySubsequences: false)
            let octets = components.compactMap { Int($0) }
            let privateIPv4 = components.count == 4 && octets.count == 4 && zip(components, octets).allSatisfy { String($0.1) == $0.0 && (0...255).contains($0.1) }
                && (octets[0] == 10 || octets[0] == 127 || (octets[0] == 192 && octets[1] == 168)
                    || (octets[0] == 172 && (16...31).contains(octets[1])) || (octets[0] == 100 && (64...127).contains(octets[1])))
            guard privateIPv4 || lower == "localhost" || lower == "[::1]" || lower == "::1"
                || lower.hasSuffix(".ts.net") || lower.hasSuffix(".local") else { throw ConfigurationError.invalid }
        }
    }
}
