import Foundation

public enum DashboardOwnershipError: Error, Equatable, LocalizedError {
    case invalid, tooLarge, unresolvedIdentity, stalePreview, unavailableSource, invalidSelection
    public var errorDescription: String? {
        switch self {
        case .invalid: "The source layout or its ownership is invalid. Saved layouts are unchanged."
        case .tooLarge: "Source ownership exceeds its storage budget. Nothing was partially saved."
        case .unresolvedIdentity: "Resolve ambiguous or unbound source items before applying this import."
        case .stalePreview: "The layout or source changed. Preview the import again before applying it."
        case .unavailableSource: "The source is unavailable. The previous baseline and layout are preserved."
        case .invalidSelection: "Choose valid items and destination sections before importing."
        }
    }
}

public struct DashboardLayoutOwnership: Codable, Equatable, Sendable {
    public static let maximumBytes = 262_144
    public struct MissingSource: Codable, Equatable, Sendable {
        public enum RecoveryDisposition: String, Codable, Sendable {
            case sourceRecoverable, nativePresentationOnly
        }
        public var connection: SourceLayoutConnection
        public var card: SourceLayoutBaseline.Card
        public var recoveryDisposition: RecoveryDisposition
        public init(connection: SourceLayoutConnection, card: SourceLayoutBaseline.Card,
                    recoveryDisposition: RecoveryDisposition = .sourceRecoverable) {
            self.connection = connection; self.card = card; self.recoveryDisposition = recoveryDisposition
        }
        private enum CodingKeys: String, CodingKey { case connection, card, recoveryDisposition }
        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            connection = try values.decode(SourceLayoutConnection.self, forKey: .connection)
            card = try values.decode(SourceLayoutBaseline.Card.self, forKey: .card)
            recoveryDisposition = try values.decodeIfPresent(RecoveryDisposition.self, forKey: .recoveryDisposition) ?? .sourceRecoverable
        }
    }
    public var version = 1
    public var baseline: SourceLayoutBaseline?
    /// Keys belong to the stored baseline snapshot; values are independent native IDs.
    public var cardMappings: [String: String]
    public var sectionMappings: [String: String]
    public var overrides: NativeLayoutOverrides
    public var missingSourceCards: [String: MissingSource]
    public init(baseline: SourceLayoutBaseline? = nil, cardMappings: [String: String] = [:],
                sectionMappings: [String: String] = [:], overrides: NativeLayoutOverrides = .init(), missingSourceCards: [String: MissingSource] = [:]) {
        self.baseline = baseline; self.cardMappings = cardMappings; self.sectionMappings = sectionMappings; self.overrides = overrides; self.missingSourceCards = missingSourceCards
    }
    public static func migrateNative(_ configuration: DashboardConfiguration) throws -> DashboardOwnedLayout {
        _ = try configuration.validated()
        return .init(configuration: configuration, ownership: .init())
    }
    private func validateFields() throws {
        guard version == 1 else { throw DashboardOwnershipError.invalid }
        if let baseline {
            _ = try baseline.validated()
            guard Set(cardMappings.keys).isSubset(of: Set(baseline.cards.map(\.id))),
                  Set(sectionMappings.keys).isSubset(of: Set(baseline.sections?.map(\.id) ?? [])) else { throw DashboardOwnershipError.invalid }
        } else if !cardMappings.isEmpty || !sectionMappings.isEmpty || !missingSourceCards.isEmpty || overrides != NativeLayoutOverrides() {
            throw DashboardOwnershipError.invalid
        }
        for mapping in [cardMappings, sectionMappings] {
            guard Set(mapping.values).count == mapping.count, mapping.values.allSatisfy(SourceLayoutBaseline.validID) else { throw DashboardOwnershipError.invalid }
        }
        guard missingSourceCards.keys.allSatisfy(SourceLayoutBaseline.validID),
              Set(missingSourceCards.keys).isDisjoint(with: Set(cardMappings.values)) else { throw DashboardOwnershipError.invalid }
        for missing in missingSourceCards.values {
            _ = try SourceLayoutBaseline(connection: missing.connection, cards: [missing.card]).validated()
        }
        guard overrides.cards.keys.allSatisfy(SourceLayoutBaseline.validID),
              overrides.sectionTitles.keys.allSatisfy(SourceLayoutBaseline.validID),
              overrides.sectionTitles.values.allSatisfy({ !$0.isEmpty && $0.count <= 120 }) else { throw DashboardOwnershipError.invalid }
        if let order = overrides.sectionOrder {
            guard Set(order).count == order.count, order.allSatisfy(SourceLayoutBaseline.validID) else { throw DashboardOwnershipError.invalid }
        }
    }
    @discardableResult public func validated() throws -> Self {
        try validateFields()
        guard try DashboardJSONCoders.sortedEncoder.encode(self).count <= Self.maximumBytes else { throw DashboardOwnershipError.tooLarge }
        return self
    }
    public func encoded() throws -> Data {
        try validateFields()
        let data = try DashboardJSONCoders.sortedEncoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw DashboardOwnershipError.tooLarge }
        return data
    }
    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw DashboardOwnershipError.tooLarge }
        return try DashboardJSONCoders.decoder.decode(Self.self, from: data).validated()
    }
}

public struct DashboardOwnedLayout: Equatable, Sendable {
    public var configuration: DashboardConfiguration
    public var ownership: DashboardLayoutOwnership
    public init(configuration: DashboardConfiguration, ownership: DashboardLayoutOwnership) {
        self.configuration = configuration; self.ownership = ownership
    }
}


extension DashboardLayoutOwnership {
    /// Only changed native fields become overrides. Unchanged fields continue to inherit.
    public func recordingNativeChanges(from original: DashboardConfiguration, to edited: DashboardConfiguration) throws -> Self {
        guard baseline != nil else { return self }
        var result = self
        let surviving = Set(edited.cards.map(\.id))
        let sections = Set(edited.sections?.map(\.id) ?? [])
        result.cardMappings = cardMappings.filter { surviving.contains($0.value) }
        result.sectionMappings = sectionMappings.filter { sections.contains($0.value) }
        result.missingSourceCards = missingSourceCards.filter { surviving.contains($0.key) }
        result.overrides.cards = overrides.cards.filter { surviving.contains($0.key) }
        result.overrides.sectionTitles = overrides.sectionTitles.filter { sections.contains($0.key) }
        if original.title != edited.title { result.overrides.title = .set(edited.title) }
        if original.columns != edited.columns { result.overrides.columns = .set(edited.columns) }
        if original.visualDensity != edited.visualDensity { result.overrides.visualDensity = .set(edited.visualDensity) }
        if original.appearance != edited.appearance { result.overrides.appearance = .set(edited.appearance) }
        if original.screenPaging != edited.screenPaging { result.overrides.screenPaging = .set(edited.screenPaging) }
        if original.sections?.map(\.id) != edited.sections?.map(\.id) { result.overrides.sectionOrder = edited.sections?.map(\.id) }
        for section in edited.sections ?? [] {
            let previous = original.sections?.first(where: { $0.id == section.id })
            if previous?.title != section.title {
                result.overrides.sectionTitles[section.id] = section.title
            }
        }
        func placement(_ id: String, in config: DashboardConfiguration) -> NativeLayoutOverrides.Placement? {
            guard let section = config.orderedSections.first(where: { $0.cardIDs.contains(id) }), let index = section.cardIDs.firstIndex(of: id) else { return nil }
            return .init(sectionID: config.sections == nil ? nil : section.id, afterCardID: index > 0 ? section.cardIDs[index - 1] : nil)
        }
        for card in edited.cards {
            var override = result.overrides.cards[card.id] ?? .init()
            if let previous = original.cards.first(where: { $0.id == card.id }) {
                if previous.title != card.title { override.title = .set(card.title) }
                if previous.binding.source != card.binding.source || previous.binding.hostId != card.binding.hostId {
                    // Native transport choices cease to participate in recovery of the old source.
                    result.cardMappings = result.cardMappings.filter { $0.value != card.id }
                    result.missingSourceCards[card.id] = nil
                }
                if previous.binding != card.binding { override.binding = .set(card.binding) }
                if previous.size != card.size { override.size = .set(card.size) }
                if previous.presentationDensity != card.presentationDensity { override.density = .set(card.density) }
                if previous.chart != card.chart { override.chart = .set(card.chart) }
                if previous.type != card.type { override.type = .set(card.type) }
                if previous.capability != card.capability { override.capability = .set(card.capability) }
                if previous.notice != card.notice { override.notice = .set(card.notice) }
            }
            if placement(card.id, in: original) != placement(card.id, in: edited) { override.placement = placement(card.id, in: edited) }
            if override.isCustomized { result.overrides.cards[card.id] = override }
        }
        // A deleted anchor must not strand a surviving card on the next reimport.
        for id in result.overrides.cards.keys {
            if let anchor = result.overrides.cards[id]?.placement?.afterCardID, !surviving.contains(anchor) {
                result.overrides.cards[id]?.placement = placement(id, in: edited)
            }
            if let section = result.overrides.cards[id]?.placement?.sectionID, !sections.contains(section) {
                result.overrides.cards[id]?.placement = placement(id, in: edited)
            }
        }
        return try DashboardOwnedLayout(configuration: edited, ownership: result).validated().ownership
    }
}
