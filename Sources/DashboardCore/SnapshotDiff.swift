import Foundation

/// O(N) dictionary-indexed diff result for widget snapshots keyed by `WidgetSnapshot.id`.
public struct SnapshotDiff: Equatable, Sendable {
    public let inserted: [String]
    public let removed: [String]
    public let updated: [String]
    public let unchanged: [String]

    public var hasChanges: Bool {
        !inserted.isEmpty || !removed.isEmpty || !updated.isEmpty
    }

    public init(inserted: [String], removed: [String], updated: [String], unchanged: [String]) {
        self.inserted = inserted
        self.removed = removed
        self.updated = updated
        self.unchanged = unchanged
    }

    /// Computes an O(N) diff between two snapshot arrays keyed by `WidgetSnapshot.id`.
    /// Duplicate IDs are resolved deterministically: first occurrence establishes output order
    /// and the latest occurrence supplies the effective snapshot for that ID.
    public static func compute(from previous: [WidgetSnapshot], to current: [WidgetSnapshot]) -> SnapshotDiff {
        let (previousByID, previousOrder) = indexSnapshots(previous)
        let (currentByID, currentOrder) = indexSnapshots(current)

        var inserted: [String] = []
        var updated: [String] = []
        var unchanged: [String] = []
        var removed: [String] = []

        inserted.reserveCapacity(currentOrder.count)
        updated.reserveCapacity(currentOrder.count)
        unchanged.reserveCapacity(currentOrder.count)

        for id in currentOrder {
            guard let next = currentByID[id] else { continue }
            guard let prev = previousByID[id] else {
                inserted.append(id)
                continue
            }
            if areSnapshotsEquivalent(prev, next) {
                unchanged.append(id)
            } else {
                updated.append(id)
            }
        }

        for id in previousOrder where currentByID[id] == nil {
            removed.append(id)
        }

        return SnapshotDiff(inserted: inserted, removed: removed, updated: updated, unchanged: unchanged)
    }

    private static func indexSnapshots(_ snapshots: [WidgetSnapshot]) -> ([String: WidgetSnapshot], [String]) {
        var byID: [String: WidgetSnapshot] = Dictionary(minimumCapacity: snapshots.count)
        var order: [String] = []
        order.reserveCapacity(snapshots.count)

        for snapshot in snapshots {
            if byID[snapshot.id] == nil {
                order.append(snapshot.id)
            }
            byID[snapshot.id] = snapshot
        }
        return (byID, order)
    }

    private static func areSnapshotsEquivalent(_ lhs: WidgetSnapshot, _ rhs: WidgetSnapshot) -> Bool {
        lhs.id == rhs.id &&
        lhs.config.title == rhs.config.title &&
        lhs.config.source == rhs.config.source &&
        lhs.config.provenance == rhs.config.provenance &&
        lhs.config.family == rhs.config.family &&
        lhs.sampledAt == rhs.sampledAt &&
        lhs.issue == rhs.issue &&
        lhs.sourceIsStale == rhs.sourceIsStale &&
        areValuesEquivalent(lhs.value, rhs.value)
    }

    private static func areValuesEquivalent(_ lhs: WidgetValue, _ rhs: WidgetValue) -> Bool {
        switch (lhs, rhs) {
        case (.metrics(let a), .metrics(let b)):
            return a.count == b.count && zip(a, b).allSatisfy(areHostsEquivalent)
        case (.statistics(let a), .statistics(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { x, y in
                x.id == y.id && x.label == y.label && x.value == y.value && x.unit == y.unit
            }
        case (.list(let a), .list(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { x, y in
                x.id == y.id && x.title == y.title && x.detail == y.detail && x.state == y.state
            }
        case (.health(let a), .health(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { x, y in
                x.id == y.id && x.title == y.title && x.detail == y.detail && x.state == y.state
            }
        case (.gauges(let a), .gauges(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { x, y in
                x.id == y.id && x.title == y.title && x.value == y.value &&
                x.unit == y.unit && x.minimum == y.minimum && x.maximum == y.maximum
            }
        case (.timeSeries(let a), .timeSeries(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { x, y in
                x.id == y.id && x.title == y.title && x.unit == y.unit &&
                x.points.count == y.points.count && zip(x.points, y.points).allSatisfy { p1, p2 in
                    p1.date == p2.date && p1.value == p2.value && p1.segment == p2.segment
                }
            }
        case (.unsupported(let a), .unsupported(let b)):
            return a == b
        default:
            return false
        }
    }

    private static func areHostsEquivalent(_ lhs: HostSnapshot, _ rhs: HostSnapshot) -> Bool {
        lhs.id == rhs.id &&
        lhs.name == rhs.name &&
        lhs.status == rhs.status &&
        lhs.sampledAt == rhs.sampledAt &&
        lhs.cpu == rhs.cpu &&
        lhs.memory == rhs.memory &&
        lhs.disk == rhs.disk &&
        lhs.bytesPerSecond == rhs.bytesPerSecond &&
        lhs.uptimeSeconds == rhs.uptimeSeconds &&
        lhs.agentVersion == rhs.agentVersion &&
        lhs.loadAverage == rhs.loadAverage &&
        lhs.history.count == rhs.history.count &&
        zip(lhs.history, rhs.history).allSatisfy { p1, p2 in
            p1.date == p2.date && p1.cpu == p2.cpu && p1.memory == p2.memory
        }
    }
}

/// O(N) dictionary-indexed diff for `DashboardConfiguration` cards and sections.
public struct DashboardConfigurationDiff: Equatable, Sendable {
    public let insertedCards: [String]
    public let removedCards: [String]
    public let updatedCards: [String]
    public let unchangedCards: [String]

    public let insertedSections: [String]
    public let removedSections: [String]
    public let updatedSections: [String]
    public let unchangedSections: [String]

    public var hasChanges: Bool {
        !insertedCards.isEmpty || !removedCards.isEmpty || !updatedCards.isEmpty ||
        !insertedSections.isEmpty || !removedSections.isEmpty || !updatedSections.isEmpty
    }

    public static func compute(
        from previous: DashboardConfiguration,
        to current: DashboardConfiguration
    ) -> DashboardConfigurationDiff {
        let cardDelta = diffIdentifiables(previous.cards, current.cards)
        let sectionDelta = diffIdentifiables(previous.orderedSections, current.orderedSections)
        return DashboardConfigurationDiff(
            insertedCards: cardDelta.inserted,
            removedCards: cardDelta.removed,
            updatedCards: cardDelta.updated,
            unchangedCards: cardDelta.unchanged,
            insertedSections: sectionDelta.inserted,
            removedSections: sectionDelta.removed,
            updatedSections: sectionDelta.updated,
            unchangedSections: sectionDelta.unchanged
        )
    }

    private struct Delta {
        let inserted: [String]
        let removed: [String]
        let updated: [String]
        let unchanged: [String]
    }

    private static func diffIdentifiables<T: Identifiable & Equatable>(
        _ previous: [T],
        _ current: [T]
    ) -> Delta where T.ID == String {
        var previousByID: [String: T] = Dictionary(minimumCapacity: previous.count)
        var previousOrder: [String] = []
        previousOrder.reserveCapacity(previous.count)
        for item in previous {
            if previousByID[item.id] == nil { previousOrder.append(item.id) }
            previousByID[item.id] = item
        }

        var currentByID: [String: T] = Dictionary(minimumCapacity: current.count)
        var currentOrder: [String] = []
        currentOrder.reserveCapacity(current.count)
        for item in current {
            if currentByID[item.id] == nil { currentOrder.append(item.id) }
            currentByID[item.id] = item
        }

        var inserted: [String] = []
        var updated: [String] = []
        var unchanged: [String] = []
        for id in currentOrder {
            guard let next = currentByID[id] else { continue }
            guard let prev = previousByID[id] else {
                inserted.append(id)
                continue
            }
            if prev == next {
                unchanged.append(id)
            } else {
                updated.append(id)
            }
        }

        let removed = previousOrder.filter { currentByID[$0] == nil }
        return Delta(inserted: inserted, removed: removed, updated: updated, unchanged: unchanged)
    }
}

/// Errors raised when exporting or importing a `MiraditaPresetExport` envelope.
public enum PresetExportError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case emptyPresetName
    case invalidConfiguration
    case tooLarge
    case containsCredentials

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            return "Unsupported preset schema version \(version)."
        case .emptyPresetName:
            return "Preset name must not be empty."
        case .invalidConfiguration:
            return "Preset configuration failed validation."
        case .tooLarge:
            return "Preset export exceeds the maximum allowed byte budget."
        case .containsCredentials:
            return "Preset export must not contain credentials, tokens, or URL userinfo."
        }
    }
}

/// Versioned, credential-free JSON envelope for exporting and importing dashboard layout presets.
public struct MiraditaPresetExport: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let maximumBytes = DashboardConfiguration.maximumBytes + 4_096

    public let schemaVersion: Int
    public let exportedAt: Date
    public let presetName: String
    public let configuration: DashboardConfiguration

    public init(
        presetName: String,
        configuration: DashboardConfiguration,
        exportedAt: Date = Date(),
        schemaVersion: Int = Self.currentSchemaVersion
    ) throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw PresetExportError.unsupportedSchemaVersion(schemaVersion)
        }
        let trimmedName = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, trimmedName.count <= 120 else {
            throw PresetExportError.emptyPresetName
        }

        var stripped = configuration
        stripped.importEvidence = nil

        let validated: DashboardConfiguration
        do {
            validated = try stripped.validated()
        } catch ConfigurationError.tooLarge {
            throw PresetExportError.tooLarge
        } catch {
            throw PresetExportError.invalidConfiguration
        }

        try Self.validateCredentialFree(presetName: trimmedName, configuration: validated)

        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.presetName = trimmedName
        self.configuration = validated
    }

    private static let encoderThreadKey = "MiraditaPresetExport.ISO8601Encoder"
    private static let decoderThreadKey = "MiraditaPresetExport.ISO8601Decoder"
    private static let sensitiveMarkers = [
        "password=", "token=", "secret=", "api_key=", "apikey=", "authorization=", "bearer "
    ]

    private static func threadEncoder() -> JSONEncoder {
        let dictionary = Thread.current.threadDictionary
        if let cached = dictionary[encoderThreadKey] as? JSONEncoder {
            return cached
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        dictionary[encoderThreadKey] = encoder
        return encoder
    }

    private static func threadDecoder() -> JSONDecoder {
        let dictionary = Thread.current.threadDictionary
        if let cached = dictionary[decoderThreadKey] as? JSONDecoder {
            return cached
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        dictionary[decoderThreadKey] = decoder
        return decoder
    }

    public func encoded() throws -> Data {
        let data = try Self.threadEncoder().encode(self)
        guard data.count <= Self.maximumBytes else {
            throw PresetExportError.tooLarge
        }
        return data
    }

    public static func decode(_ data: Data) throws -> MiraditaPresetExport {
        guard data.count <= maximumBytes else {
            throw PresetExportError.tooLarge
        }
        let envelope: MiraditaPresetExport
        do {
            envelope = try threadDecoder().decode(MiraditaPresetExport.self, from: data)
        } catch {
            throw PresetExportError.invalidConfiguration
        }
        return try MiraditaPresetExport(
            presetName: envelope.presetName,
            configuration: envelope.configuration,
            exportedAt: envelope.exportedAt,
            schemaVersion: envelope.schemaVersion
        )
    }

    private static func validateCredentialFree(
        presetName: String,
        configuration: DashboardConfiguration
    ) throws {
        func inspect(_ value: String) throws {
            if let components = URLComponents(string: value),
               components.user != nil || components.password != nil {
                throw PresetExportError.containsCredentials
            }
            let lowercased = value.lowercased()
            if sensitiveMarkers.contains(where: { lowercased.contains($0) }) {
                throw PresetExportError.containsCredentials
            }
        }

        try inspect(presetName)
        try inspect(configuration.title)
        for card in configuration.cards {
            try inspect(card.binding.source)
            if let hostId = card.binding.hostId { try inspect(hostId) }
            if let title = card.title { try inspect(title) }
            if let notice = card.notice { try inspect(notice) }
        }
    }
}
