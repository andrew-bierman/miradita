import Foundation

public enum DashboardLayoutResolver {
    public static func resolve(_ preview: DashboardLayoutReconciliation) throws -> DashboardOwnedLayout {
        guard preview.conflicts.isEmpty else { throw DashboardOwnershipError.unresolvedIdentity }
        var configuration = preview.original.configuration
        let originalIDs = configuration.cards.map(\.id)
        let originals = Dictionary(uniqueKeysWithValues: configuration.cards.map { ($0.id, $0) })
        let entities = Dictionary(uniqueKeysWithValues: preview.baseline.cards.map { ($0.id, $0) })
        let sourceOrder = preview.baseline.sections?.flatMap(\.cardIDs) ?? preview.baseline.cards.map(\.id)
        var importedOrder = sourceOrder.compactMap { preview.cardMappings[$0] }
        if preview.mode == .dataOnly {
            let chosen = preview.choices.additionOrder.compactMap { preview.cardMappings[$0] }
            importedOrder = importedOrder.filter { originals[$0] != nil } + chosen + importedOrder.filter { originals[$0] == nil && !chosen.contains($0) }
        }
        let incomingExisting = preview.mode == .dataOnly ? originalIDs.filter { importedOrder.contains($0) } : importedOrder.filter { originals[$0] != nil }
        var incomingCards: [String: DashboardConfiguration.Card] = [:]
        for sourceID in sourceOrder {
            guard let nativeID = preview.cardMappings[sourceID], let entity = entities[sourceID] else { continue }
            var card = entity.card; card.id = nativeID
            let adoptsNativeMissing = preview.original.ownership.missingSourceCards[nativeID]?.recoveryDisposition == .nativePresentationOnly && !preview.choices.resetCardOverrides.contains(nativeID)
            if preview.mode == .dataOnly || adoptsNativeMissing, var existing = originals[nativeID] {
                existing.binding.source = card.binding.source; existing.binding.hostId = card.binding.hostId
                card = existing
            }
            incomingCards[nativeID] = card
        }
        if preview.mode != .dataOnly {
            configuration.title = preview.baseline.hints.title ?? configuration.title
            configuration.columns = preview.baseline.hints.columns ?? configuration.columns
        }
        var replacementIndex = 0
        let existingSet = Set(incomingExisting)
        var orderedIDs: [String] = []
        for id in originalIDs where !preview.removedCardIDs.contains(id) {
            if existingSet.contains(id) {
                orderedIDs.append(incomingExisting[replacementIndex]); replacementIndex += 1
            } else { orderedIDs.append(id) }
        }
        orderedIDs += importedOrder.filter { originals[$0] == nil }
        var cards = originals.merging(incomingCards) { _, incoming in incoming }
        for id in preview.removedCardIDs { cards[id] = nil }
        configuration.cards = try orderedIDs.map { id in
            guard let card = cards[id] else { throw DashboardOwnershipError.invalidSelection }; return card
        }
        let needsSections = configuration.sections != nil || (preview.mode != .dataOnly && preview.baseline.sections != nil) || !preview.destinations.isEmpty
        if needsSections {
            var sections = configuration.orderedSections
            var assignment: [String: String] = [:]
            if preview.mode != .dataOnly {
                for sourceSection in preview.baseline.sections ?? [] {
                    guard let nativeSection = preview.sectionMappings[sourceSection.id] else { continue }
                    if let index = sections.firstIndex(where: { $0.id == nativeSection }) { sections[index].title = sourceSection.title }
                    else { sections.append(.init(id: nativeSection, title: sourceSection.title, cardIDs: [])) }
                    for sourceID in sourceSection.cardIDs {
                        if let native = preview.cardMappings[sourceID] { assignment[native] = nativeSection }
                    }
                }
            }
            assignment.merge(preview.destinations) { _, explicit in explicit }
            let sectionIDs = Set(sections.map(\.id))
            guard assignment.values.allSatisfy({ sectionIDs.contains($0) }) else { throw DashboardOwnershipError.invalidSelection }
            let allowed = Set(orderedIDs)
            for index in sections.indices {
                let sectionID = sections[index].id
                sections[index].cardIDs = sections[index].cardIDs.filter { allowed.contains($0) && (assignment[$0] == nil || assignment[$0] == sectionID) }
            }
            for id in orderedIDs {
                let assigned = assignment[id]
                if let assigned {
                    if let index = sections.firstIndex(where: { $0.id == assigned }), !sections[index].cardIDs.contains(id) { sections[index].cardIDs.append(id) }
                } else if !sections.contains(where: { $0.cardIDs.contains(id) }) {
                    throw DashboardOwnershipError.invalidSelection
                }
            }
            // Reorder imported slots by the source order, leaving native-only slots where they were.
            for index in sections.indices {
                let ids = sections[index].cardIDs
                var queue = (preview.mode == .dataOnly ? ids : importedOrder).filter { ids.contains($0) && importedOrder.contains($0) }
                let importedInSection = Set(queue)
                sections[index].cardIDs = ids.map { importedInSection.contains($0) ? queue.removeFirst() : $0 }
            }
            if preview.mode != .dataOnly, let sourceSections = preview.baseline.sections {
                let sourceNativeOrder = sourceSections.compactMap { preview.sectionMappings[$0.id] }
                let mapped = Set(sourceNativeOrder)
                let byID = Dictionary(uniqueKeysWithValues: sections.map { ($0.id, $0) })
                var queue = sourceNativeOrder
                sections = sections.map { mapped.contains($0.id) ? byID[queue.removeFirst()]! : $0 }
                if preview.original.configuration.sections == nil {
                    sections.removeAll { $0.id == "dashboard" && $0.cardIDs.isEmpty && !mapped.contains($0.id) }
                }
            }
            configuration.sections = sections
        }
        configuration = preview.overrides.apply(to: configuration)
        var overrides = preview.overrides
        for (id, var override) in overrides.cards {
            guard var placement = override.placement, let anchor = placement.afterCardID,
                  preview.removedCardIDs.contains(anchor) else { continue }
            let originalDestination = preview.original.configuration.sections == nil && placement.sectionID == nil
                ? preview.original.configuration.cards.map(\.id)
                : preview.original.configuration.sections?.first { $0.id == placement.sectionID }?.cardIDs
            guard let originalDestination, let index = originalDestination.firstIndex(of: anchor) else {
                throw DashboardOwnershipError.invalidSelection
            }
            // Native moves are applied below, so use their destination rather than temporary source grouping.
            let remaining = Set(configuration.cards.filter { card in
                guard let destination = placement.sectionID else { return true }
                if let nativeDestination = overrides.cards[card.id]?.placement?.sectionID {
                    return nativeDestination == destination
                }
                return configuration.sections?.first { $0.cardIDs.contains(card.id) }?.id == destination
            }.map(\.id))
            placement.afterCardID = originalDestination[..<index].last { $0 != id && remaining.contains($0) }
            override.placement = placement
            overrides.cards[id] = override
        }
        // Native-only and retained-unmapped cards already have their saved arrangement in
        // configuration. Materializing source groups must not relocate/reset their old flat intent.
        let preservedFlatIDs = preview.mode == .dataOnly ? Set(originalIDs) : Set(originalIDs).subtracting(preview.cardMappings.values)
        try applyPlacements(overrides.cards, preservingFlatIDs: preservedFlatIDs, to: &configuration)
        if let sections = configuration.sections {
            let byID = Dictionary(uniqueKeysWithValues: configuration.cards.map { ($0.id, $0) })
            configuration.cards = try sections.flatMap(\.cardIDs).map {
                guard let card = byID[$0] else { throw DashboardOwnershipError.invalidSelection }; return card
            }
        }
        _ = try configuration.validated()
        let ownership = DashboardLayoutOwnership(baseline: preview.baseline, cardMappings: preview.cardMappings,
            sectionMappings: preview.sectionMappings,
            overrides: overrides, missingSourceCards: preview.missingSourceCards)
        var owned = DashboardOwnedLayout(configuration: configuration, ownership: ownership)
        try preserveAdoptedNativeIntent(in: &owned, preview: preview)
        return try owned.validated()
    }

    private static func preserveAdoptedNativeIntent(in owned: inout DashboardOwnedLayout, preview: DashboardLayoutReconciliation) throws {
        let previouslyImported = Set(preview.original.ownership.cardMappings.values).union(preview.original.ownership.missingSourceCards.filter { $0.value.recoveryDisposition == .sourceRecoverable }.keys)
        let originals = Set(preview.original.configuration.cards.map(\.id))
        let candidates = preview.mode == .dataOnly ? originals : Set(preview.original.ownership.missingSourceCards.filter { $0.value.recoveryDisposition == .nativePresentationOnly }.keys).subtracting(preview.choices.resetCardOverrides)
        let adopted = Set(preview.cardMappings.values).intersection(candidates).subtracting(previouslyImported)
        // Data-only adoption must not turn preexisting native presentation into accidental inheritance.
        var inherited = owned.configuration
        for entity in preview.baseline.cards {
            guard let nativeID = preview.cardMappings[entity.id], adopted.contains(nativeID),
                  let index = inherited.cards.firstIndex(where: { $0.id == nativeID }) else { continue }
            var source = entity.card; source.id = nativeID; inherited.cards[index] = source
        }
        owned.ownership = try owned.ownership.recordingNativeChanges(from: inherited, to: owned.configuration)
        if preview.mode == .dataOnly, preview.original.ownership.baseline == nil {
            owned.ownership.overrides.title = .set(owned.configuration.title)
            owned.ownership.overrides.columns = .set(owned.configuration.columns)
            owned.ownership.overrides.visualDensity = .set(owned.configuration.visualDensity)
            owned.ownership.overrides.appearance = .set(owned.configuration.appearance)
            owned.ownership.overrides.screenPaging = .set(owned.configuration.screenPaging)
        }
        for id in adopted {
            guard let section = owned.configuration.orderedSections.first(where: { $0.cardIDs.contains(id) }),
                  let index = section.cardIDs.firstIndex(of: id) else { throw DashboardOwnershipError.invalidSelection }
            var override = owned.ownership.overrides.cards[id] ?? .init()
            override.placement = .init(sectionID: owned.configuration.sections == nil ? nil : section.id,
                                       afterCardID: index > 0 ? section.cardIDs[index - 1] : nil)
            owned.ownership.overrides.cards[id] = override
        }
    }

    private static func applyPlacements(_ overrides: [String: NativeLayoutOverrides.Card], preservingFlatIDs: Set<String>, to configuration: inout DashboardConfiguration) throws {
        var pending = overrides.compactMapValues(\.placement)
        let ids = Set(configuration.cards.map(\.id))
        guard Set(pending.keys).isSubset(of: ids) else { throw DashboardOwnershipError.invalidSelection }
        while !pending.isEmpty {
            guard let id = pending.keys.sorted().first(where: { pending[$0]!.afterCardID.map { pending[$0] == nil } ?? true }),
                  let placement = pending.removeValue(forKey: id), placement.afterCardID != id else { throw DashboardOwnershipError.invalidSelection }
            guard placement.afterCardID.map({ ids.contains($0) }) ?? true else { throw DashboardOwnershipError.invalidSelection }
            if configuration.sections != nil, placement.sectionID == nil, preservingFlatIDs.contains(id) { continue }
            if configuration.sections != nil {
                guard let destination = placement.sectionID,
                      let index = configuration.sections!.firstIndex(where: { $0.id == destination }) else { throw DashboardOwnershipError.invalidSelection }
                for section in configuration.sections!.indices { configuration.sections![section].cardIDs.removeAll { $0 == id } }
                let after = try insertionIndex(after: placement.afterCardID, in: configuration.sections![index].cardIDs)
                configuration.sections![index].cardIDs.insert(id, at: after)
            } else {
                guard placement.sectionID == nil, let index = configuration.cards.firstIndex(where: { $0.id == id }) else { throw DashboardOwnershipError.invalidSelection }
                let card = configuration.cards.remove(at: index)
                let after = try insertionIndex(after: placement.afterCardID, in: configuration.cards.map(\.id))
                configuration.cards.insert(card, at: after)
            }
        }
    }
    private static func insertionIndex(after anchor: String?, in ids: [String]) throws -> Int {
        guard let anchor else { return 0 }
        guard let index = ids.firstIndex(of: anchor) else { throw DashboardOwnershipError.invalidSelection }
        return index + 1
    }
}
