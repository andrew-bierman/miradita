import Foundation

/// Supported Home Assistant entity domains for Miradita's scoped read-only adapter.
public enum HomeAssistantDomain: Equatable, Hashable, Sendable {
    case sensor
    case binarySensor
    case climate
    case `switch`
    case light
    case unsupported(String)

    public init(rawDomain: String) {
        switch rawDomain.lowercased() {
        case "sensor": self = .sensor
        case "binary_sensor": self = .binarySensor
        case "climate": self = .climate
        case "switch": self = .switch
        case "light": self = .light
        default: self = .unsupported(rawDomain.lowercased())
        }
    }

    public var rawValue: String {
        switch self {
        case .sensor: "sensor"
        case .binarySensor: "binary_sensor"
        case .climate: "climate"
        case .switch: "switch"
        case .light: "light"
        case .unsupported(let domain): domain
        }
    }

    public var isSupported: Bool {
        if case .unsupported = self { return false }
        return true
    }
}

/// Availability classification keeping Home Assistant `unavailable` and `unknown` distinct from zero or false.
public enum HomeAssistantEntityAvailability: String, Codable, Equatable, Hashable, Sendable {
    case available
    case unavailable
    case unknown
}

/// Strict Swift 6 `Sendable` representation of arbitrary JSON attribute values from Home Assistant.
public enum HomeAssistantAttributeValue: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([HomeAssistantAttributeValue])
    case object([String: HomeAssistantAttributeValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolValue = try? container.decode(Bool.self) {
            self = .bool(boolValue)
        } else if let numberValue = try? container.decode(Double.self) {
            self = .number(numberValue)
        } else if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
        } else if let arrayValue = try? container.decode([HomeAssistantAttributeValue].self) {
            self = .array(arrayValue)
        } else if let objectValue = try? container.decode([String: HomeAssistantAttributeValue].self) {
            self = .object(objectValue)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var doubleValue: Double? {
        switch self {
        case .number(let value) where value.isFinite: return value
        case .string(let text):
            guard let parsed = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)), parsed.isFinite else {
                return nil
            }
            return parsed
        default: return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }
}

/// Decoded read-only Home Assistant state object from `GET /api/states` or `GET /api/states/<entity_id>`.
public struct HomeAssistantEntityState: Codable, Equatable, Identifiable, Sendable {
    public var id: String { entityID }
    public let entityID: String
    public let state: String
    public let attributes: [String: HomeAssistantAttributeValue]
    public let lastChanged: Date?
    public let lastUpdated: Date?

    private enum CodingKeys: String, CodingKey {
        case entityID = "entity_id"
        case state
        case attributes
        case lastChanged = "last_changed"
        case lastUpdated = "last_updated"
    }

    public init(
        entityID: String,
        state: String,
        attributes: [String: HomeAssistantAttributeValue] = [:],
        lastChanged: Date? = nil,
        lastUpdated: Date? = nil
    ) {
        self.entityID = entityID
        self.state = state
        self.attributes = attributes
        self.lastChanged = lastChanged
        self.lastUpdated = lastUpdated
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.entityID = try container.decode(String.self, forKey: .entityID)
        self.state = try container.decode(String.self, forKey: .state)
        self.attributes = try container.decodeIfPresent([String: HomeAssistantAttributeValue].self, forKey: .attributes) ?? [:]
        let rawChanged = try container.decodeIfPresent(String.self, forKey: .lastChanged)
        let rawUpdated = try container.decodeIfPresent(String.self, forKey: .lastUpdated)
        self.lastChanged = rawChanged.flatMap { PBDate.parse($0) }
        self.lastUpdated = rawUpdated.flatMap { PBDate.parse($0) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(entityID, forKey: .entityID)
        try container.encode(state, forKey: .state)
        try container.encode(attributes, forKey: .attributes)
        if let lastChanged {
            try container.encode(PBDate.string(lastChanged).replacingOccurrences(of: " ", with: "T"), forKey: .lastChanged)
        }
        if let lastUpdated {
            try container.encode(PBDate.string(lastUpdated).replacingOccurrences(of: " ", with: "T"), forKey: .lastUpdated)
        }
    }

    public var domain: HomeAssistantDomain {
        guard let dot = entityID.firstIndex(of: ".") else {
            return .unsupported(entityID.lowercased())
        }
        return HomeAssistantDomain(rawDomain: String(entityID[..<dot]))
    }

    public var availability: HomeAssistantEntityAvailability {
        switch state.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "unavailable": return .unavailable
        case "unknown", "": return .unknown
        default: return .available
        }
    }

    /// Freshness timestamp derived strictly from Home Assistant metadata, never local fetch time.
    public var freshnessTimestamp: Date? {
        lastUpdated ?? lastChanged
    }

    public var friendlyName: String? {
        let trimmed = attributes["friendly_name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public var unitOfMeasurement: String? {
        let trimmed = attributes["unit_of_measurement"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public var deviceClass: String? {
        let trimmed = attributes["device_class"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public var currentTemperature: Double? {
        attributes["current_temperature"]?.doubleValue
    }

    public var targetTemperature: Double? {
        attributes["temperature"]?.doubleValue
    }

    public var hvacAction: String? {
        let trimmed = attributes["hvac_action"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public var brightnessPercent: Double? {
        guard let raw = attributes["brightness"]?.doubleValue, raw >= 0 else { return nil }
        return min(100.0, (raw / 255.0) * 100.0)
    }
}

/// Errors surfaced by `HomeAssistantClient` preserving origin, auth, redirect, and payload bounds.
public enum HomeAssistantError: Error, Equatable, LocalizedError, Sendable {
    case invalidToken
    case invalidEntityID(String)
    case unauthorized
    case notFound
    case redirectRejected
    case payloadTooLarge(limitBytes: Int)
    case httpStatus(Int)
    case invalidResponse
    case transport(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidToken:
            return "Provide a non-empty Home Assistant Long-Lived Access Token without control characters."
        case .invalidEntityID(let id):
            return "Unsupported Home Assistant entity identifier: \(id)."
        case .unauthorized:
            return "Home Assistant rejected the access token."
        case .notFound:
            return "The requested Home Assistant entity was not found."
        case .redirectRejected:
            return "Home Assistant redirected the request; redirects are rejected to protect Bearer credentials."
        case .payloadTooLarge(let limitBytes):
            return "Home Assistant response exceeded the \(limitBytes)-byte safety limit."
        case .httpStatus(let code):
            return "Home Assistant returned HTTP \(code)."
        case .invalidResponse:
            return "Home Assistant returned an invalid JSON payload."
        case .transport(let code):
            return "Could not reach Home Assistant (Network \(code))."
        }
    }
}

/// Read-only, origin-scoped Home Assistant REST client (`GET /api/states` only, no redirects, 480 KiB cap).
public final class HomeAssistantClient: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public static let defaultMaximumResponseBytes = 480 * 1_024
    public static let defaultTimeoutInterval: TimeInterval = 10

    public let server: ServerAddress
    public let maximumResponseBytes: Int
    public let timeoutInterval: TimeInterval
    private let bearerToken: String
    private let session: URLSession

    public init(
        server: ServerAddress,
        bearerToken: String,
        session: URLSession = .shared,
        maximumResponseBytes: Int = HomeAssistantClient.defaultMaximumResponseBytes,
        timeoutInterval: TimeInterval = HomeAssistantClient.defaultTimeoutInterval
    ) throws {
        let trimmed = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) else {
            throw HomeAssistantError.invalidToken
        }
        self.server = server
        self.bearerToken = trimmed
        self.session = session
        self.maximumResponseBytes = min(max(1, maximumResponseBytes), Self.defaultMaximumResponseBytes)
        self.timeoutInterval = timeoutInterval.isFinite ? max(1, timeoutInterval) : Self.defaultTimeoutInterval
    }

    public var description: String {
        "HomeAssistantClient(origin: \(server.url.absoluteString), token: <redacted>)"
    }

    public var debugDescription: String { description }

    /// Validates a Home Assistant `<domain>.<object_id>` identifier before interpolating it into a REST path.
    public static func isValidEntityID(_ entityID: String) -> Bool {
        let parts = entityID.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        return isValidSegment(parts[0]) && isValidSegment(parts[1])
    }

    private static func isValidSegment(_ segment: Substring) -> Bool {
        guard !segment.isEmpty, segment.count <= 128 else { return false }
        for byte in segment.utf8 {
            let isLower = byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z")
            let isDigit = byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
            let isUnderscore = byte == UInt8(ascii: "_")
            if !(isLower || isDigit || isUnderscore) { return false }
        }
        return true
    }

    /// Fetches read-only entity states via `GET /api/states`, optionally filtered by a validated allowlist.
    public func fetchStates(entityAllowlist: [String]? = nil) async throws -> [HomeAssistantEntityState] {
        var allowSet: Set<String>?
        if let entityAllowlist {
            var validated = Set<String>()
            validated.reserveCapacity(entityAllowlist.count)
            for entityID in entityAllowlist {
                guard Self.isValidEntityID(entityID) else {
                    throw HomeAssistantError.invalidEntityID(entityID)
                }
                validated.insert(entityID)
            }
            allowSet = validated
        }

        let url = server.url.appendingPathComponent("api").appendingPathComponent("states")
        let data = try await performReadOnlyGET(url: url)
        do {
            let decoded = try DashboardJSONCoders.decoder.decode([HomeAssistantEntityState].self, from: data)
            if let allowSet {
                return decoded.filter { allowSet.contains($0.entityID) }
            }
            return decoded
        } catch {
            throw HomeAssistantError.invalidResponse
        }
    }

    /// Fetches a single entity state via `GET /api/states/<entity_id>`.
    public func fetchEntity(id entityID: String) async throws -> HomeAssistantEntityState {
        guard Self.isValidEntityID(entityID) else {
            throw HomeAssistantError.invalidEntityID(entityID)
        }
        let url = server.url
            .appendingPathComponent("api")
            .appendingPathComponent("states")
            .appendingPathComponent(entityID)
        let data = try await performReadOnlyGET(url: url)
        do {
            return try DashboardJSONCoders.decoder.decode(HomeAssistantEntityState.self, from: data)
        } catch {
            throw HomeAssistantError.invalidResponse
        }
    }

    private func performReadOnlyGET(url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeoutInterval)
        request.httpMethod = "GET"
        request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, http) = try await BoundedHTTPDataReader.fetch(
                request,
                using: session,
                maximumBytes: maximumResponseBytes
            )
            switch http.statusCode {
            case 200..<300:
                return data
            case 300..<400:
                throw HomeAssistantError.redirectRejected
            case 401, 403:
                throw HomeAssistantError.unauthorized
            case 404:
                throw HomeAssistantError.notFound
            default:
                throw HomeAssistantError.httpStatus(http.statusCode)
            }
        } catch let error as HomeAssistantError {
            throw error
        } catch BoundedHTTPReadError.payloadTooLarge {
            throw HomeAssistantError.payloadTooLarge(limitBytes: maximumResponseBytes)
        } catch BoundedHTTPReadError.invalidResponse {
            throw HomeAssistantError.invalidResponse
        } catch let urlError as URLError {
            throw HomeAssistantError.transport(urlError.code.rawValue)
        } catch {
            throw HomeAssistantError.invalidResponse
        }
    }
}
