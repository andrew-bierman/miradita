import Foundation

/// An explicitly supplied server origin, never an API path or embedded credentials.
public struct ServerAddress: Equatable, Sendable {
    public let url: URL

    public init(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let (parsedURL, _) = try Self.origin(trimmed, allowsHTTPS: true)
        url = parsedURL
    }

    #if DEBUG
    /// Optional explicit developer injection; never a production fallback.
    public static func previewAddress(arguments: [String]) -> ServerAddress? {
        var matchedIndex: Int?
        for index in arguments.indices where arguments[index] == "--private-beszel-origin" {
            if matchedIndex != nil { return nil }
            matchedIndex = index
        }
        guard let index = matchedIndex, arguments.indices.contains(index + 1) else { return nil }
        return try? ServerAddress(privateNetwork: arguments[index + 1])
    }

    #endif

    /// Legacy private-origin validation for saved development identities.
    /// DNS names are excluded: their resolution cannot establish a private boundary.
    public init(privateNetwork text: String) throws {
        let (origin, host) = try Self.origin(text, allowsHTTPS: false)
        guard let (a, b, _, _) = Self.parseIPv4Octets(host) else { throw DashboardError.unsafeURL }
        let isPrivate = a == 10 || a == 127
            || (a == 172 && (16...31).contains(b))
            || (a == 192 && b == 168)
            || (a == 100 && (64...127).contains(b))
        guard isPrivate else { throw DashboardError.unsafeURL }
        url = origin
    }

    private static func parseIPv4Octets(_ host: String) -> (UInt8, UInt8, UInt8, UInt8)? {
        var octets: (UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0)
        var partIndex = 0
        var value = 0
        var digitsInPart = 0
        var firstDigitWasZero = false

        func commitPart() -> Bool {
            guard digitsInPart > 0, value <= 255 else { return false }
            switch partIndex {
            case 0: octets.0 = UInt8(value)
            case 1: octets.1 = UInt8(value)
            case 2: octets.2 = UInt8(value)
            case 3: octets.3 = UInt8(value)
            default: return false
            }
            partIndex += 1
            value = 0
            digitsInPart = 0
            firstDigitWasZero = false
            return true
        }

        for byte in host.utf8 {
            if byte == UInt8(ascii: ".") {
                guard partIndex < 3, commitPart() else { return nil }
            } else if byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") {
                if digitsInPart == 0 {
                    firstDigitWasZero = byte == UInt8(ascii: "0")
                } else if firstDigitWasZero {
                    return nil
                }
                digitsInPart += 1
                if digitsInPart > 3 { return nil }
                value = value * 10 + Int(byte - UInt8(ascii: "0"))
            } else {
                return nil
            }
        }
        guard partIndex == 3, commitPart() else { return nil }
        return octets
    }

    private static func origin(_ text: String, allowsHTTPS: Bool) throws -> (url: URL, host: String) {
        guard !text.isEmpty,
              !text.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }),
              let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || (allowsHTTPS && scheme == "https"),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.percentEncodedPath.isEmpty || components.percentEncodedPath == "/",
              components.port.map({ (1...65535).contains($0) }) ?? true,
              components.url != nil else { throw DashboardError.unsafeURL }
        var origin = components
        let normalizedHost = host.lowercased()
        origin.scheme = scheme
        origin.host = normalizedHost
        if origin.port == (scheme == "https" ? 443 : 80) { origin.port = nil }
        origin.path = ""
        guard let url = origin.url else { throw DashboardError.unsafeURL }
        return (url, normalizedHost)
    }
}
