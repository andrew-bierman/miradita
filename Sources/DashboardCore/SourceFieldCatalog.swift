import Foundation

/// A persisted location, not a dotted expression. Numeric object keys and array indices differ.
public struct SourceFieldPath: Codable, Hashable, Sendable {
    public enum Component: Hashable, Sendable, Codable {
        case key(String), index(Int)
        private struct CodingKey: Swift.CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
            static let key = CodingKey(stringValue: "key")!
            static let index = CodingKey(stringValue: "index")!
        }
        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKey.self)
            guard values.allKeys.count == 1 else { throw SourceFieldPathError.invalid }
            switch values.allKeys[0].stringValue {
            case "key": self = .key(try values.decode(String.self, forKey: .key))
            case "index":
                let index = try values.decode(Int.self, forKey: .index)
                guard index >= 0 else { throw SourceFieldPathError.invalid }
                self = .index(index)
            default: throw SourceFieldPathError.invalid
            }
        }
        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKey.self)
            switch self {
            case .key(let key): try values.encode(key, forKey: .key)
            case .index(let index):
                guard index >= 0 else { throw SourceFieldPathError.invalid }
                try values.encode(index, forKey: .index)
            }
        }
    }
    public let components: [Component]
    public init(components: [Component]) throws {
        guard components.count <= 32 else { throw SourceFieldPathError.invalid }
        var keyBytes = 0
        for component in components {
            switch component {
            case .key(let key):
                guard key.utf8.count <= 262_144 - keyBytes else { throw SourceFieldPathError.invalid }
                keyBytes += key.utf8.count
            case .index(let index): guard index >= 0 else { throw SourceFieldPathError.invalid }
            }
        }
        self.components = components
    }
    private enum CodingKeys: String, CodingKey { case components }
    private struct RestoredKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }
    public init(from decoder: Decoder) throws {
        let all = try decoder.container(keyedBy: RestoredKey.self)
        guard all.allKeys.map(\.stringValue) == ["components"] else { throw SourceFieldPathError.invalid }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(components: values.decode([Component].self, forKey: .components))
    }
    /// Array positions can change meaning when the provider reorders its array.
    public var isPositional: Bool { components.contains { if case .index = $0 { true } else { false } } }
    public var displayPath: String {
        var result = "$"
        result.reserveCapacity(1 + components.count * 8)
        for component in components {
            switch component {
            case .key(let key):
                result.append("[")
                result.append(String(reflecting: key))
                result.append("]")
            case .index(let index):
                result.append("[")
                result.append(String(index))
                result.append("]")
            }
        }
        return result
    }
    public func resolve(in document: SourceDocument) -> SourceFieldResolution {
        guard var current = document.root else { return .unavailable(.documentUnavailable) }
        for component in components {
            if case .redacted = current { return .unavailable(.redacted) }
            switch (component, current) {
            case (.key(let key), .object(let fields)):
                // Restored selectors must obey redaction even if document construction changes.
                guard !SourceDocument.isCredentialKey(key) else { return .unavailable(.redacted) }
                var matched: SourceValue?
                for field in fields where field.name == key {
                    if matched != nil { return .unavailable(.ambiguous) }
                    matched = field.value
                }
                guard let resolved = matched else { return .unavailable(.missing) }
                current = resolved
            case (.index(let index), .array(let values)):
                guard values.indices.contains(index) else { return .unavailable(.missing) }
                current = values[index]
            default: return .unavailable(.typeMismatch)
            }
        }
        if case .redacted = current { return .unavailable(.redacted) }
        return .value(current)
    }
}

public enum SourceFieldPathError: Error { case invalid }
public enum SourceFieldResolution: Sendable, Equatable {
    public enum UnavailableReason: Sendable, Equatable {
        case documentUnavailable, missing, typeMismatch, ambiguous, redacted
    }
    case value(SourceValue), unavailable(UnavailableReason)
}

/// Metadata only. Scalar values remain in the transient SourceDocument, not this catalog.
public struct SourceFieldDescriptor: Sendable, Equatable {
    public enum ValueType: String, Sendable { case object, array, string, number, boolean, null, redacted }
    public enum Availability: Sendable { case available, container, null, redacted, ambiguous }
    public let name: String
    public let path: SourceFieldPath?
    public let type: ValueType
    public let availability: Availability
    public let unit: String?
    public let children: [SourceFieldDescriptor]
    public var isSelectable: Bool { path != nil && availability == .available }
    public var selectionNotice: String? {
        switch availability {
        case .available: path?.isPositional == true ? "Array positions may change when the source reorders items." : nil
        case .container: "Choose a scalar field inside this container."
        case .null: "The source reported null; no scalar type is available for a new selection."
        case .redacted: "Credential-named values cannot be selected."
        case .ambiguous: "Duplicate object keys make this location ambiguous; no value was selected."
        }
    }
}

public struct SourceFieldCatalog: Sendable, Equatable {
    public let root: SourceFieldDescriptor?
    public let unavailableReason: String?
    /// Units must be declared by an adapter or user, never inferred from names or values.
    public init(document: SourceDocument, units: [SourceFieldPath: String] = [:]) {
        unavailableReason = document.unavailableReason
        guard let value = document.root else { root = nil; return }
        var pathComponents: [SourceFieldPath.Component] = []
        pathComponents.reserveCapacity(8)
        let hasUnits = !units.isEmpty
        func describe(_ value: SourceValue, name: String, ambiguous: Bool) -> SourceFieldDescriptor {
            let path = ambiguous ? nil : (try? SourceFieldPath(components: pathComponents))
            let type: SourceFieldDescriptor.ValueType
            let availability: SourceFieldDescriptor.Availability
            let children: [SourceFieldDescriptor]
            switch value {
            case .object(let fields):
                type = .object; availability = .container
                var duplicateNames: Set<String> = []
                if fields.count > 1 {
                    var seen: Set<String> = []
                    seen.reserveCapacity(fields.count)
                    for field in fields {
                        if !seen.insert(field.name).inserted {
                            duplicateNames.insert(field.name)
                        }
                    }
                }
                var built: [SourceFieldDescriptor] = []
                built.reserveCapacity(fields.count)
                for field in fields {
                    pathComponents.append(.key(field.name))
                    built.append(describe(field.value, name: field.name,
                                          ambiguous: ambiguous || (!duplicateNames.isEmpty && duplicateNames.contains(field.name))))
                    pathComponents.removeLast()
                }
                children = built
            case .array(let values):
                type = .array; availability = .container
                var built: [SourceFieldDescriptor] = []
                built.reserveCapacity(values.count)
                for (index, element) in values.enumerated() {
                    pathComponents.append(.index(index))
                    built.append(describe(element, name: "[\(index)]", ambiguous: ambiguous))
                    pathComponents.removeLast()
                }
                children = built
            case .string: type = .string; availability = .available; children = []
            case .number: type = .number; availability = .available; children = []
            case .boolean: type = .boolean; availability = .available; children = []
            case .null: type = .null; availability = .null; children = []
            case .redacted: type = .redacted; availability = .redacted; children = []
            }
            return SourceFieldDescriptor(name: name, path: path, type: type,
                availability: ambiguous ? .ambiguous : availability,
                unit: hasUnits ? path.flatMap { units[$0] } : nil, children: children)
        }
        root = describe(value, name: "Source", ambiguous: false)
    }
}
