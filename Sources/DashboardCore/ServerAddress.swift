import Foundation

/// An explicitly supplied server origin, never an API path or embedded credentials.
public struct ServerAddress: Equatable, Sendable {
    public let url: URL

    public init(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = URLComponents(string: trimmed)?.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { throw DashboardError.unsafeURL }
        url = try Self.origin(trimmed, scheme: scheme)
    }

    #if DEBUG
    /// Optional explicit developer injection; never a production fallback.
    public static func previewAddress(arguments: [String]) -> ServerAddress? {
        let matches = arguments.indices.filter { arguments[$0] == "--private-beszel-origin" }
        guard matches.count == 1, let index = matches.first,
              arguments.indices.contains(index + 1) else { return nil }
        return try? ServerAddress(privateNetwork: arguments[index + 1])
    }

    #endif

    /// Legacy private-origin validation for saved development identities.
    /// DNS names are excluded: their resolution cannot establish a private boundary.
    public init(privateNetwork text: String) throws {
        let origin = try Self.origin(text, scheme: "http")
        guard let host = URLComponents(string: text)?.host else { throw DashboardError.unsafeURL }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { throw DashboardError.unsafeURL }
        let octets = parts.compactMap { part -> UInt8? in
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  part == "0" || !part.hasPrefix("0") else { return nil }
            return UInt8(part)
        }
        guard octets.count == 4 else { throw DashboardError.unsafeURL }
        let isPrivate = octets[0] == 10 || octets[0] == 127
            || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
            || (octets[0] == 100 && (64...127).contains(octets[1]))
        guard isPrivate else { throw DashboardError.unsafeURL }
        url = origin
    }

    private static func origin(_ text: String, scheme: String) throws -> URL {
        guard !text.isEmpty,
              !text.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }),
              let components = URLComponents(string: text),
              components.scheme?.lowercased() == scheme,
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.percentEncodedPath.isEmpty || components.percentEncodedPath == "/",
              components.port.map({ (1...65535).contains($0) }) ?? true,
              components.url != nil else { throw DashboardError.unsafeURL }
        var origin = components
        origin.scheme = scheme
        origin.host = host.lowercased()
        if origin.port == (scheme == "https" ? 443 : 80) { origin.port = nil }
        origin.path = ""
        guard let url = origin.url else { throw DashboardError.unsafeURL }
        return url
    }
}
