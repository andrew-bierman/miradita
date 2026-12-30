import Foundation

public enum SourceLayoutUpdate: Sendable {
    case available(SourceLayoutBaseline)
    case unavailable
}

/// A preview is a pure diff. Only unique adapter identities or explicit choices can bind entities.
public struct DashboardLayoutReconciliation: Sendable {
    public enum Mode: Sendable { case sourceLayout, dataOnly, reimport }
    public enum CardChoice: Sendable {
        case retain(nativeID: String)
        case add(nativeID: String, destinationSectionID: String?)
        case skip
    }
    public struct Choices: Sendable {
        public var cards: [String: CardChoice]
        public var sections: [String: String]
        public var removedCardIDs: Set<String>
        public var resetCardOverrides: Set<String>
        public var resetBoardOverrides: Bool
        public var additionOrder: [String]
        public init(cards: [String: CardChoice] = [:], sections: [String: String] = [:], removedCardIDs: Set<String> = [],
                    resetCardOverrides: Set<String> = [], resetBoardOverrides: Bool = false, additionOrder: [String] = []) {
            self.cards = cards; self.sections = sections; self.removedCardIDs = removedCardIDs
            self.resetCardOverrides = resetCardOverrides; self.resetBoardOverrides = resetBoardOverrides
            self.additionOrder = additionOrder
        }
    }
    public struct Change: Equatable, Sendable {
        public enum Kind: Sendable { case added, removed, renamed, updated, unselected, missingSource, unsupported }
        public var sourceID: String
        public var nativeID: String?
        public var kind: Kind
    }
    public struct Conflict: Equatable, Sendable {
        public enum Reason: Sendable { case ambiguousIdentity, identityUnavailable, sectionDestinationRequired, placementDestinationRequired }
        public var sourceID: String
        public var reason: Reason
    }
    public let original: DashboardOwnedLayout
    public let baseline: SourceLayoutBaseline
    public let mode: Mode
    public let choices: Choices
    public let cardMappings: [String: String]
    public let sectionMappings: [String: String]
    public let unselectedCardIDs: Set<String>
    public let conflicts: [Conflict]
    public let changes: [Change]
    public let missingSourceCards: [String: DashboardLayoutOwnership.MissingSource]
    public let removedCardIDs: Set<String>
    let destinations: [String: String]
    let overrides: NativeLayoutOverrides

    public var proposedCardCount: Int {
        let native = Set(original.configuration.cards.map(\.id))
        return native.count - removedCardIDs.count + cardMappings.values.filter { !native.contains($0) }.count
    }
    public var removalReviewCardIDs: Set<String> { Set(missingSourceCards.filter { $0.value.recoveryDisposition == .sourceRecoverable }.keys).union(choices.removedCardIDs) }

    public static func prepare(current: DashboardOwnedLayout, update: SourceLayoutUpdate, mode: Mode = .reimport,
                               choices: Choices = .init()) throws -> Self {
        guard case .available(let source) = update else { throw DashboardOwnershipError.unavailableSource }
        _ = try source.validated(); _ = try current.validated()
        var choices = choices
        if mode == .dataOnly { choices.resetCardOverrides = []; choices.resetBoardOverrides = false }
        let nativeIDs = Set(current.configuration.cards.map(\.id))
        let sourceIDs = Set(source.cards.map(\.id))
        guard Set(choices.cards.keys).isSubset(of: sourceIDs),
              Set(choices.sections.keys).isSubset(of: Set(source.sections?.map(\.id) ?? [])),
              choices.removedCardIDs.isSubset(of: nativeIDs), choices.resetCardOverrides.isSubset(of: nativeIDs)
        else { throw DashboardOwnershipError.invalidSelection }
        guard Set(choices.additionOrder).count == choices.additionOrder.count,
              choices.additionOrder.allSatisfy({ if case .add? = choices.cards[$0] { true } else { false } })
        else { throw DashboardOwnershipError.invalidSelection }
        var overrides = current.ownership.overrides
        for id in choices.resetCardOverrides { overrides.cards[id] = nil }
        if choices.resetBoardOverrides {
            overrides.title = .inherit; overrides.columns = .inherit; overrides.visualDensity = .inherit
            overrides.appearance = .inherit; overrides.screenPaging = .inherit
        }
        struct Previous {
            var connection: SourceLayoutConnection
            var card: SourceLayoutBaseline.Card
            var nativeID: String?
        }
        var previous = current.ownership.baseline.map { baseline in
            baseline.cards.map { Previous(connection: baseline.connection, card: $0, nativeID: current.ownership.cardMappings[$0.id]) }
        } ?? []
        previous += current.ownership.missingSourceCards.filter { $0.value.recoveryDisposition == .sourceRecoverable }.sorted(by: { $0.key < $1.key }).map {
            Previous(connection: $0.value.connection, card: $0.value.card, nativeID: $0.key)
        }
        let eligible = previous.filter { $0.connection == source.connection }
        var eligibleByNativeID: [String: Previous] = [:]
        eligibleByNativeID.reserveCapacity(eligible.count)
        for item in eligible {
            if let id = item.nativeID, eligibleByNativeID[id] == nil {
                eligibleByNativeID[id] = item
            }
        }
        var previousByNativeID: [String: Previous] = [:]
        previousByNativeID.reserveCapacity(previous.count)
        for item in previous {
            if let id = item.nativeID, previousByNativeID[id] == nil {
                previousByNativeID[id] = item
            }
        }
        let oldByKey = Dictionary(grouping: eligible.filter { $0.card.identity != nil }, by: { $0.card.identity! })
        let newByKey = Dictionary(grouping: source.cards.filter { $0.identity != nil }, by: { $0.identity! })
        var mappings: [String: String] = [:], destinations: [String: String] = [:]
        var conflicts: [Conflict] = [], changes: [Change] = []
        var unselected = Set<String>(), usedNativeIDs = Set<String>()
        for entity in source.cards {
            var target: String?
            if let explicit = choices.cards[entity.id] {
                switch explicit {
                case .retain(let id):
                    guard nativeIDs.contains(id) else { throw DashboardOwnershipError.invalidSelection }
                    target = id
                case .add(let id, let destination):
                    guard SourceLayoutBaseline.validID(id), !nativeIDs.contains(id) else { throw DashboardOwnershipError.invalidSelection }
                    target = id
                    if let destination { destinations[id] = destination }
                case .skip: break
                }
            } else if let key = entity.identity {
                if newByKey[key]?.count != 1 || (oldByKey[key]?.count ?? 0) > 1 {
                    conflicts.append(.init(sourceID: entity.id, reason: .ambiguousIdentity))
                } else { target = oldByKey[key]?.first?.nativeID }
            } else { conflicts.append(.init(sourceID: entity.id, reason: .identityUnavailable)) }
            guard let target else {
                unselected.insert(entity.id)
                changes.append(.init(sourceID: entity.id, nativeID: nil, kind: .unselected))
                continue
            }
            guard SourceLayoutBaseline.validID(target), usedNativeIDs.insert(target).inserted else { throw DashboardOwnershipError.invalidSelection }
            mappings[entity.id] = target
            if var override = overrides.cards[target], case .set(var binding) = override.binding {
                binding.source = entity.card.binding.source; binding.hostId = entity.card.binding.hostId
                override.binding = .set(binding); overrides.cards[target] = override
            }
            let old = eligibleByNativeID[target]
            let kind: Change.Kind = old == nil ? .added : old!.card.card.title != entity.card.title ? .renamed : .updated
            changes.append(.init(sourceID: entity.id, nativeID: target, kind: kind))
        }
        let oldImportedIDs = Set(current.ownership.cardMappings.values).union(current.ownership.missingSourceCards.filter { $0.value.recoveryDisposition == .sourceRecoverable }.keys)
        guard choices.removedCardIDs.isSubset(of: oldImportedIDs.subtracting(usedNativeIDs)) else { throw DashboardOwnershipError.invalidSelection }
        var missing = current.ownership.missingSourceCards
        var removed = Set<String>()
        for nativeID in oldImportedIDs.sorted() where !usedNativeIDs.contains(nativeID) {
            guard nativeIDs.contains(nativeID), let old = previousByNativeID[nativeID] else { throw DashboardOwnershipError.invalid }
            if !choices.removedCardIDs.contains(nativeID), mode == .dataOnly || overrides.cards[nativeID]?.isCustomized == true {
                missing[nativeID] = .init(connection: old.connection, card: old.card)
                changes.append(.init(sourceID: old.card.id, nativeID: nativeID, kind: .missingSource))
            } else {
                removed.insert(nativeID); missing[nativeID] = nil; overrides.cards[nativeID] = nil
                changes.append(.init(sourceID: old.card.id, nativeID: nativeID, kind: .removed))
            }
        }
        for id in usedNativeIDs { missing[id] = nil }
        var sectionMappings: [String: String] = [:]
        if let sections = source.sections {
            let prior = current.ownership.baseline?.connection == source.connection ? current.ownership.baseline?.sections ?? [] : []
            let oldSections = Dictionary(grouping: prior.filter { $0.identity != nil }, by: { $0.identity! })
            let newSections = Dictionary(grouping: sections.filter { $0.identity != nil }, by: { $0.identity! })
            for section in sections where section.cardIDs.contains(where: { mappings[$0] != nil }) {
                if mode != .dataOnly, let explicit = choices.sections[section.id] { sectionMappings[section.id] = explicit }
                else if let key = section.identity, newSections[key]?.count == 1, oldSections[key]?.count == 1,
                        let old = oldSections[key]?.first, let native = current.ownership.sectionMappings[old.id] {
                    sectionMappings[section.id] = native
                } else if mode != .dataOnly { conflicts.append(.init(sourceID: section.id, reason: .sectionDestinationRequired)) }
            }
            guard Set(sectionMappings.values).count == sectionMappings.count,
                  sectionMappings.values.allSatisfy(SourceLayoutBaseline.validID) else { throw DashboardOwnershipError.invalidSelection }
        }
        let willHaveSections = current.configuration.sections != nil || (mode != .dataOnly && source.sections != nil) || !destinations.isEmpty
        if willHaveSections, mode != .dataOnly {
            for (nativeID, override) in overrides.cards.sorted(by: { $0.key < $1.key }) where !removed.contains(nativeID) {
                if usedNativeIDs.contains(nativeID), let placement = override.placement, placement.sectionID == nil {
                    conflicts.append(.init(sourceID: nativeID, reason: .placementDestinationRequired))
                }
            }
        }
        changes += source.unsupported.enumerated().map { .init(sourceID: "unsupported-\($0.offset)", nativeID: nil, kind: .unsupported) }
        return Self(original: current, baseline: source, mode: mode, choices: choices, cardMappings: mappings,
                    sectionMappings: sectionMappings, unselectedCardIDs: unselected, conflicts: conflicts, changes: changes,
                    missingSourceCards: missing, removedCardIDs: removed, destinations: destinations, overrides: overrides)
    }
}
