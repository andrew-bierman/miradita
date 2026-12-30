import Foundation

/// Miradita's provider-neutral card families mapped from read-only Home Assistant entities.
public enum HomeAssistantCardFamily: String, Codable, Equatable, Hashable, Sendable {
    case statistics
    case health
    case gauge
    case list
    case timeSeries
}

/// Typed display value keeping `unavailable` and `unknown` distinct from numeric `0` or boolean `false`.
public enum HomeAssistantProjectedValue: Codable, Equatable, Hashable, Sendable {
    case numeric(Double, unit: String?)
    case boolean(Bool, label: String)
    case text(String)
    case unavailable
    case unknown

    public var isMissing: Bool {
        switch self {
        case .unavailable, .unknown: true
        case .numeric, .boolean, .text: false
        }
    }
}

/// Configuration bounds for projecting Home Assistant entities into Miradita's 32-card / 480 KiB limits.
public struct HomeAssistantProjectionOptions: Equatable, Sendable {
    public static let hardMaximumCards = 32
    public static let hardMaximumBudgetBytes = 480 * 1_024

    public var entityAllowlist: [String]?
    public var maximumCards: Int
    public var stalenessInterval: TimeInterval
    public var maximumBudgetBytes: Int

    public init(
        entityAllowlist: [String]? = nil,
        maximumCards: Int = HomeAssistantProjectionOptions.hardMaximumCards,
        stalenessInterval: TimeInterval = 300,
        maximumBudgetBytes: Int = HomeAssistantProjectionOptions.hardMaximumBudgetBytes
    ) {
        self.entityAllowlist = entityAllowlist
        self.maximumCards = min(max(1, maximumCards), Self.hardMaximumCards)
        self.stalenessInterval = stalenessInterval.isFinite ? max(1, stalenessInterval) : 300
        self.maximumBudgetBytes = min(max(1_024, maximumBudgetBytes), Self.hardMaximumBudgetBytes)
    }
}

/// One provider-neutral projected card backed by a single read-only Home Assistant entity.
public struct HomeAssistantProjectedCard: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let sourceBinding: String
    public let entityID: String
    public let domain: String
    public let family: HomeAssistantCardFamily
    public let title: String
    public let value: HomeAssistantProjectedValue
    public let secondaryDetails: [String]
    public let availability: HomeAssistantEntityAvailability
    /// Strictly derived from Home Assistant's `last_updated` or `last_changed` metadata.
    public let freshnessTimestamp: Date?
    public let isStale: Bool

    public init(
        id: String,
        sourceBinding: String,
        entityID: String,
        domain: String,
        family: HomeAssistantCardFamily,
        title: String,
        value: HomeAssistantProjectedValue,
        secondaryDetails: [String],
        availability: HomeAssistantEntityAvailability,
        freshnessTimestamp: Date?,
        isStale: Bool
    ) {
        self.id = id
        self.sourceBinding = sourceBinding
        self.entityID = entityID
        self.domain = domain
        self.family = family
        self.title = title
        self.value = value
        self.secondaryDetails = secondaryDetails
        self.availability = availability
        self.freshnessTimestamp = freshnessTimestamp
        self.isStale = isStale
    }
}

/// Bounded projection result enforcing the 32-card limit, 480 KiB budget, and explicit freshness semantics.
public struct HomeAssistantBoardProjection: Codable, Equatable, Sendable {
    public let cards: [HomeAssistantProjectedCard]
    public let omittedSupportedCount: Int
    public let unsupportedEntityCount: Int
    public let unavailableCardCount: Int
    public let unknownCardCount: Int
    public let staleCardCount: Int
    public let encodedBytes: Int
    public let truncatedByByteBudget: Bool

    public init(
        cards: [HomeAssistantProjectedCard],
        omittedSupportedCount: Int,
        unsupportedEntityCount: Int,
        unavailableCardCount: Int,
        unknownCardCount: Int,
        staleCardCount: Int,
        encodedBytes: Int,
        truncatedByByteBudget: Bool
    ) {
        self.cards = cards
        self.omittedSupportedCount = omittedSupportedCount
        self.unsupportedEntityCount = unsupportedEntityCount
        self.unavailableCardCount = unavailableCardCount
        self.unknownCardCount = unknownCardCount
        self.staleCardCount = staleCardCount
        self.encodedBytes = encodedBytes
        self.truncatedByByteBudget = truncatedByByteBudget
    }
}

/// Pure Swift 6 read-only projector mapping Home Assistant entities into bounded Miradita cards.
public enum HomeAssistantProjection: Sendable {
    public static func project(
        entities: [HomeAssistantEntityState],
        now: Date,
        options: HomeAssistantProjectionOptions = HomeAssistantProjectionOptions()
    ) -> HomeAssistantBoardProjection {
        var unsupportedCount = 0
        var supportedByID: [String: HomeAssistantEntityState] = [:]
        supportedByID.reserveCapacity(entities.count)

        for entity in entities {
            guard entity.domain.isSupported else {
                unsupportedCount += 1
                continue
            }
            if supportedByID[entity.entityID] == nil {
                supportedByID[entity.entityID] = entity
            }
        }

        let orderedSupported: [HomeAssistantEntityState]
        if let allowlist = options.entityAllowlist {
            var seen = Set<String>()
            var matched: [HomeAssistantEntityState] = []
            matched.reserveCapacity(allowlist.count)
            for id in allowlist where seen.insert(id).inserted {
                if let entity = supportedByID[id] {
                    matched.append(entity)
                }
            }
            orderedSupported = matched
        } else {
            orderedSupported = supportedByID.values.sorted { lhs, rhs in
                let lhsRank = domainSortRank(lhs.domain)
                let rhsRank = domainSortRank(rhs.domain)
                if lhsRank != rhsRank { return lhsRank < rhsRank }
                return lhs.entityID < rhs.entityID
            }
        }

        let cardCap = min(options.maximumCards, HomeAssistantProjectionOptions.hardMaximumCards)
        let cappedEntities = orderedSupported.prefix(cardCap)
        var omittedSupported = max(0, orderedSupported.count - cappedEntities.count)

        var projectedCards = cappedEntities.map { entity in
            projectSingle(entity: entity, now: now, stalenessInterval: options.stalenessInterval)
        }

        // Enforce the 480 KiB preferences/storage budget deterministically by trimming tail cards if needed.
        var truncatedByBudget = false
        var encodedSize = encodedByteCount(of: projectedCards)
        while encodedSize > options.maximumBudgetBytes && !projectedCards.isEmpty {
            projectedCards.removeLast()
            omittedSupported += 1
            truncatedByBudget = true
            encodedSize = encodedByteCount(of: projectedCards)
        }

        var unavailableCount = 0
        var unknownCount = 0
        var staleCount = 0
        for card in projectedCards {
            switch card.availability {
            case .unavailable: unavailableCount += 1
            case .unknown: unknownCount += 1
            case .available: break
            }
            if card.isStale { staleCount += 1 }
        }

        return HomeAssistantBoardProjection(
            cards: projectedCards,
            omittedSupportedCount: omittedSupported,
            unsupportedEntityCount: unsupportedCount,
            unavailableCardCount: unavailableCount,
            unknownCardCount: unknownCount,
            staleCardCount: staleCount,
            encodedBytes: encodedSize,
            truncatedByByteBudget: truncatedByBudget
        )
    }

    private static func projectSingle(
        entity: HomeAssistantEntityState,
        now: Date,
        stalenessInterval: TimeInterval
    ) -> HomeAssistantProjectedCard {
        let domain = entity.domain
        let availability = entity.availability
        let freshness = entity.freshnessTimestamp
        let isStale: Bool = {
            guard let freshness else { return true }
            return now.timeIntervalSince(freshness) > stalenessInterval
        }()

        let title = entity.friendlyName ?? fallbackTitle(for: entity.entityID)
        let (family, value, details) = mapDomainValue(entity: entity, domain: domain, availability: availability)

        return HomeAssistantProjectedCard(
            id: "ha:\(entity.entityID)",
            sourceBinding: "homeassistant:\(entity.entityID)",
            entityID: entity.entityID,
            domain: domain.rawValue,
            family: family,
            title: title,
            value: value,
            secondaryDetails: details,
            availability: availability,
            freshnessTimestamp: freshness,
            isStale: isStale
        )
    }

    private static func mapDomainValue(
        entity: HomeAssistantEntityState,
        domain: HomeAssistantDomain,
        availability: HomeAssistantEntityAvailability
    ) -> (HomeAssistantCardFamily, HomeAssistantProjectedValue, [String]) {
        let family = cardFamily(for: entity, domain: domain)
        switch availability {
        case .unavailable:
            return (family, .unavailable, [])
        case .unknown:
            return (family, .unknown, [])
        case .available:
            break
        }

        let trimmed = entity.state.trimmingCharacters(in: .whitespacesAndNewlines)
        switch domain {
        case .sensor:
            if let numeric = Double(trimmed), numeric.isFinite {
                return (family, .numeric(numeric, unit: entity.unitOfMeasurement), [])
            }
            return (family, .text(trimmed), [])

        case .binarySensor:
            let lower = trimmed.lowercased()
            if lower == "on" || lower == "true" {
                return (.health, .boolean(true, label: binarySensorLabel(for: entity.deviceClass, isOn: true)), [])
            }
            if lower == "off" || lower == "false" {
                return (.health, .boolean(false, label: binarySensorLabel(for: entity.deviceClass, isOn: false)), [])
            }
            return (.health, .text(trimmed), [])

        case .climate:
            var details: [String] = []
            details.append("Mode: \(trimmed)")
            if let target = entity.targetTemperature {
                let unitSuffix = entity.unitOfMeasurement.map { " \($0)" } ?? ""
                details.append("Target: \(formatShortNumber(target))\(unitSuffix)")
            }
            if let action = entity.hvacAction {
                details.append("Action: \(action)")
            }
            if let current = entity.currentTemperature {
                return (.gauge, .numeric(current, unit: entity.unitOfMeasurement), details)
            }
            return (.statistics, .text(trimmed), details)

        case .switch:
            let lower = trimmed.lowercased()
            if lower == "on" { return (.health, .boolean(true, label: "On"), []) }
            if lower == "off" { return (.health, .boolean(false, label: "Off"), []) }
            return (.health, .text(trimmed), [])

        case .light:
            let lower = trimmed.lowercased()
            var details: [String] = []
            if let brightness = entity.brightnessPercent, lower == "on" {
                details.append("Brightness: \(Int(brightness.rounded()))%")
            }
            if lower == "on" { return (.health, .boolean(true, label: "On"), details) }
            if lower == "off" { return (.health, .boolean(false, label: "Off"), details) }
            return (.health, .text(trimmed), details)

        case .unsupported:
            return (.list, .text(trimmed), [])
        }
    }

    private static func cardFamily(for entity: HomeAssistantEntityState, domain: HomeAssistantDomain) -> HomeAssistantCardFamily {
        switch domain {
        case .sensor:
            if entity.unitOfMeasurement == "%" || entity.deviceClass == "battery" || entity.deviceClass == "humidity" {
                return .gauge
            }
            return .statistics
        case .binarySensor, .switch, .light:
            return .health
        case .climate:
            return entity.currentTemperature != nil ? .gauge : .statistics
        case .unsupported:
            return .list
        }
    }

    private static func binarySensorLabel(for deviceClass: String?, isOn: Bool) -> String {
        switch deviceClass?.lowercased() {
        case "door", "window", "garage_door", "opening":
            return isOn ? "Open" : "Closed"
        case "connectivity":
            return isOn ? "Connected" : "Disconnected"
        case "problem":
            return isOn ? "Problem" : "OK"
        case "motion", "occupancy", "presence":
            return isOn ? "Detected" : "Clear"
        default:
            return isOn ? "On" : "Off"
        }
    }

    private static func domainSortRank(_ domain: HomeAssistantDomain) -> Int {
        switch domain {
        case .climate: 0
        case .sensor: 1
        case .binarySensor: 2
        case .switch: 3
        case .light: 4
        case .unsupported: 5
        }
    }

    private static func fallbackTitle(for entityID: String) -> String {
        let objectPart = entityID.split(separator: ".", maxSplits: 1).last.map(String.init) ?? entityID
        return objectPart
            .split(separator: "_")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private static func formatShortNumber(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    private static func encodedByteCount(of cards: [HomeAssistantProjectedCard]) -> Int {
        (try? DashboardJSONCoders.sortedEncoder.encode(cards).count) ?? Int.max
    }
}
