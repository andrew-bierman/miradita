import Foundation
import CryptoKit

/// Opaque identity for this exact board connection, not a provider-wide name or a secret.
public struct SourceLayoutConnection: Codable, Equatable, Hashable, Sendable {
    public let provider: String
    public let fingerprint: String

    public init(provider: String, boardURL: URL, authorization: SourceAuthorizationReference? = nil) throws {
        guard !provider.isEmpty, provider.count <= 80,
              !provider.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }),
              var parts = URLComponents(url: boardURL, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.fragment == nil, parts.port.map({ (1...65535).contains($0) }) ?? true,
              !(parts.queryItems ?? []).contains(where: { !["group", "service", "index", "endpoint"].contains($0.name) })
        else { throw DashboardOwnershipError.invalid }
        if let authorization { try authorization.validate(endpoint: boardURL) }
        parts.scheme = scheme; parts.host = host.lowercased()
        if parts.port == (scheme == "https" ? 443 : 80) { parts.port = nil }
        if parts.path.isEmpty { parts.path = "/" }
        guard let canonical = parts.url?.absoluteString else { throw DashboardOwnershipError.invalid }
        self.provider = provider
        // Length-framed JSON prevents concatenation ambiguity. Query/path semantics are retained.
        let material = try JSONEncoder().encode([provider, canonical, authorization?.id.uuidString ?? "anonymous"])
        fingerprint = SHA256.hash(data: material).map { String(format: "%02x", $0) }.joined()
    }

    private enum CodingKeys: String, CodingKey { case provider, fingerprint }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        provider = try values.decode(String.self, forKey: .provider)
        fingerprint = try values.decode(String.self, forKey: .fingerprint)
        guard !provider.isEmpty, provider.count <= 80, fingerprint.count == 64,
              fingerprint.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw DashboardOwnershipError.invalid }
    }
}

/// A matching key is supplied by a verified adapter or explicit user resolution.
/// Snapshot-local IDs and source paths are never matching keys.
public enum SourceLayoutMatchKey: Codable, Equatable, Hashable, Sendable {
    case upstream(String)
    case binding(String)
    var isValid: Bool {
        let value: String
        switch self { case .upstream(let key), .binding(let key): value = key }
        return !value.isEmpty && value.count <= 512
    }
}

public struct SourceLayoutBaseline: Codable, Equatable, Sendable {
    public struct Card: Codable, Equatable, Sendable {
        public var id: String
        public var identity: SourceLayoutMatchKey?
        public var card: DashboardConfiguration.Card
        public init(id: String, identity: SourceLayoutMatchKey?, card: DashboardConfiguration.Card) {
            self.id = id; self.identity = identity; self.card = card
        }
    }
    public struct Section: Codable, Equatable, Sendable {
        public var id: String
        public var identity: SourceLayoutMatchKey?
        public var title: String
        public var cardIDs: [String]
        public init(id: String, identity: SourceLayoutMatchKey?, title: String, cardIDs: [String]) {
            self.id = id; self.identity = identity; self.title = title; self.cardIDs = cardIDs
        }
    }
    public struct Hints: Codable, Equatable, Sendable {
        public var title: String?
        public var columns: Int?
        public init(title: String? = nil, columns: Int? = nil) { self.title = title; self.columns = columns }
    }
    public var version = 1
    public var connection: SourceLayoutConnection
    public var cards: [Card]
    public var sections: [Section]?
    public var hints: Hints
    public var unsupported: [String]
    public init(connection: SourceLayoutConnection, cards: [Card], sections: [Section]? = nil,
                hints: Hints = .init(), unsupported: [String] = []) {
        self.connection = connection; self.cards = cards; self.sections = sections; self.hints = hints; self.unsupported = unsupported
    }
    @discardableResult public func validated() throws -> Self {
        guard version == 1, Set(cards.map(\.id)).count == cards.count,
              cards.allSatisfy({ Self.validID($0.id) && ($0.identity?.isValid ?? true) }),
              hints.columns.map({ (1...4).contains($0) }) ?? true,
              hints.title.map({ !$0.isEmpty && $0.count <= 120 }) ?? true else { throw DashboardOwnershipError.invalid }
        for item in cards {
            _ = try DashboardConfiguration(title: "Validation", cards: [item.card]).validated()
        }
        if let sections {
            let ids = sections.flatMap(\.cardIDs)
            guard Set(sections.map(\.id)).count == sections.count,
                  sections.allSatisfy({ Self.validID($0.id) && ($0.identity?.isValid ?? true) && !$0.title.isEmpty && $0.title.count <= 120 }),
                  ids.count == cards.count, Set(ids) == Set(cards.map(\.id)) else { throw DashboardOwnershipError.invalid }
        }
        guard try JSONEncoder().encode(self).count <= DashboardLayoutOwnership.maximumBytes else { throw DashboardOwnershipError.tooLarge }
        return self
    }
    static func validID(_ value: String) -> Bool { !value.isEmpty && value.count <= 80 }
}
