import Foundation

/// Transient source data for local inspection, not a persistence or diagnostic format.
public struct SourceDocument: Sendable, Equatable {
    public let root: SourceValue?
    public let unavailableReason: String?
    let hasDuplicateObjectKeys: Bool

    init(root: SourceValue?, unavailableReason: String?) {
        self.root = root; self.unavailableReason = unavailableReason
        self.hasDuplicateObjectKeys = false
    }

    public init(data: Data) {
        guard data.count <= 262_144 else {
            root = nil; hasDuplicateObjectKeys = false; unavailableReason = "Source data exceeds the 256 KiB inspection limit. No partial document is shown."
            return
        }
        do {
            // Foundation validates the grammar. The reader below preserves numeric tokens and
            // field order instead of round-tripping values through floating point or a dictionary.
            _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            guard String(data: data, encoding: .utf8) != nil else { throw CocoaError(.fileReadInapplicableStringEncoding) }
            let bytes = Array(data)
            var reader = SourceDocumentReader(bytes: bytes.starts(with: [239, 187, 191]) ? Array(bytes.dropFirst(3)) : bytes)
            let parsed = try reader.value(depth: 0)
            root = parsed
            hasDuplicateObjectKeys = reader.hasDuplicateObjectKeys
            unavailableReason = nil
        } catch is SourceDocumentLimit {
            root = nil; hasDuplicateObjectKeys = false; unavailableReason = "Source data exceeds 32 nested containers or 10,000 values. No partial document is shown."
        } catch {
            root = nil; hasDuplicateObjectKeys = false; unavailableReason = "Source data could not be inspected as valid JSON."
        }
    }
}

public struct SourceField: Sendable, Equatable {
    public let name: String
    public let value: SourceValue
}

public indirect enum SourceValue: Sendable, Equatable {
    case object([SourceField]), array([SourceValue]), string(String), number(String), boolean(Bool), null, redacted

    public var typeName: String {
        switch self {
        case .object: "Object"
        case .array: "Array"
        case .string: "String"
        case .number: "Number"
        case .boolean: "Boolean"
        case .null: "Null"
        case .redacted: "Redacted"
        }
    }
    public var displayText: String {
        switch self {
        case .object(let fields): "\(fields.count) fields"
        case .array(let values): "\(values.count) items"
        case .string(let text): text.isEmpty ? "\"\" (empty string)" : text
        case .number(let token): token
        case .boolean(let value): value ? "true" : "false"
        case .null: "null — the source reported no value"
        case .redacted: "Value hidden because the field name indicates credentials."
        }
    }
}

private struct SourceDocumentLimit: Error {}
private struct SourceDocumentReader {
    let bytes: [UInt8]
    var index = 0
    var count = 0
    var hasDuplicateObjectKeys = false

    mutating func whitespace() {
        while index < bytes.count && [9, 10, 13, 32].contains(bytes[index]) { index += 1 }
    }
    mutating func string() throws -> String {
        let start = index
        index += 1
        while index < bytes.count {
            if bytes[index] == 92 { index += 2 }
            else if bytes[index] == 34 { index += 1; break }
            else { index += 1 }
        }
        return try JSONDecoder().decode(String.self, from: Data(bytes[start..<index]))
    }
    mutating func value(depth: Int) throws -> SourceValue {
        count += 1
        guard count <= 10_000, depth <= 32 else { throw SourceDocumentLimit() }
        whitespace()
        switch bytes[index] {
        case 123: // object
            index += 1; whitespace()
            var fields: [SourceField] = []
            var seenKeys = Set<String>()
            while bytes[index] != 125 {
                let name = try string()
                if !seenKeys.insert(name).inserted { hasDuplicateObjectKeys = true }
                whitespace(); index += 1 // colon
                let child = try value(depth: depth + 1)
                fields.append(SourceField(name: name, value: SourceDocument.isCredentialKey(name) ? .redacted : child))
                whitespace()
                if bytes[index] == 44 { index += 1; whitespace() } else { break }
            }
            index += 1
            return .object(fields)
        case 91: // array
            index += 1; whitespace()
            var values: [SourceValue] = []
            while bytes[index] != 93 {
                values.append(try value(depth: depth + 1))
                whitespace()
                if bytes[index] == 44 { index += 1; whitespace() } else { break }
            }
            index += 1
            return .array(values)
        case 34: return .string(try string())
        case 116: index += 4; return .boolean(true)
        case 102: index += 5; return .boolean(false)
        case 110: index += 4; return .null
        default:
            let start = index
            while index < bytes.count && ![9, 10, 13, 32, 44, 93, 125].contains(bytes[index]) { index += 1 }
            return .number(String(decoding: bytes[start..<index], as: UTF8.self))
        }
    }
}

extension SourceDocument {
    static func isCredentialKey(_ key: String) -> Bool {
        let normalized = key.lowercased().filter { $0.isLetter || $0.isNumber }
        return ["password", "passwd", "pwd", "secret", "clientsecret", "apikey", "accesskey", "privatekey", "token", "accesstoken", "refreshtoken", "idtoken", "sessiontoken", "authorization", "cookie", "setcookie", "credentials"].contains(normalized)
            || normalized.hasSuffix("password") || normalized.hasSuffix("secret") || normalized.hasSuffix("token")
    }
}
