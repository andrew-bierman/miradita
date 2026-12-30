/// An editor transaction. Nothing persists until the owner explicitly applies
/// current to its ConfigurationStore after checking original for conflicts.
public struct DashboardLayoutDraft: Sendable {
    public let original: DashboardConfiguration
    public private(set) var current: DashboardConfiguration
    public private(set) var selectedCardID: String?
    private var beforeMove: DashboardConfiguration?
    private var reboundCardIDs = Set<String>()
    private var duplicateOrigins: [String: String] = [:]

    public init(configuration: DashboardConfiguration) {
        original = configuration
        current = configuration
    }

    public var hasChanges: Bool { current != original }
    public var isMoving: Bool { selectedCardID != nil }

    @discardableResult public mutating func beginMove(cardID: String) -> Bool {
        guard !isMoving, current.cards.contains(where: { $0.id == cardID }) else { return false }
        beforeMove = current
        selectedCardID = cardID
        return true
    }

    @discardableResult public mutating func moveSelected(by offset: Int) -> Bool {
        guard offset == -1 || offset == 1, let cardID = selectedCardID else { return false }
        var candidate = current
        if let sectionIndex = candidate.sections?.firstIndex(where: { $0.cardIDs.contains(cardID) }) {
            guard let index = candidate.sections?[sectionIndex].cardIDs.firstIndex(of: cardID),
                  let count = candidate.sections?[sectionIndex].cardIDs.count,
                  (0..<count).contains(index + offset) else { return false }
            candidate.sections?[sectionIndex].cardIDs.swapAt(index, index + offset)
        } else {
            guard candidate.sections == nil,
                  let index = candidate.cards.firstIndex(where: { $0.id == cardID }),
                  candidate.cards.indices.contains(index + offset) else { return false }
            candidate.cards.swapAt(index, index + offset)
        }
        return accept(candidate)
    }

    public enum MoveDirection: Sendable { case up, down, left, right }

    /// Neighbors are measured from the same mixed-span placements used by the
    /// renderer. A move swaps reading-order positions inside the current section;
    /// it never silently moves a widget into a different source group.
    @discardableResult public mutating func moveSelected(toward direction: MoveDirection, columns: Int) -> Bool {
        guard (1...4).contains(columns), let selectedCardID else { return false }
        let ids = current.orderedSections.first { $0.cardIDs.contains(selectedCardID) }?.cardIDs ?? []
        guard let selectedIndex = ids.firstIndex(of: selectedCardID) else { return false }
        let sizeByID = Dictionary(current.cards.map { ($0.id, $0.size ?? .medium) }, uniquingKeysWith: { first, _ in first })
        let sizes = ids.map { sizeByID[$0] ?? .medium }
        let placements = WidgetGridPlacement.place(sizes: sizes, columns: columns)
        let origin = placements[selectedIndex]
        let ox = Double(origin.column) + Double(origin.span.columns) / 2
        let oy = Double(origin.row) + Double(origin.span.rows) / 2
        var bestIndex: Int?
        var bestLane = Int.max
        var bestDistanceSq = Double.greatestFiniteMagnitude
        for index in placements.indices where index != selectedIndex {
            let target = placements[index]
            let x = Double(target.column) + Double(target.span.columns) / 2
            let y = Double(target.row) + Double(target.span.rows) / 2
            let primary: Double
            let secondary: Double
            switch direction {
            case .left:
                guard target.column + target.span.columns <= origin.column else { continue }
                primary = ox - x; secondary = abs(oy - y)
            case .right:
                guard target.column >= origin.column + origin.span.columns else { continue }
                primary = x - ox; secondary = abs(oy - y)
            case .up:
                guard target.row + target.span.rows <= origin.row else { continue }
                primary = oy - y; secondary = abs(ox - x)
            case .down:
                guard target.row >= origin.row + origin.span.rows else { continue }
                primary = y - oy; secondary = abs(ox - x)
            }
            guard primary > 0 else { continue }
            let overlap: Bool
            switch direction {
            case .left, .right:
                overlap = max(origin.row, target.row) < min(origin.row + origin.span.rows, target.row + target.span.rows)
            case .up, .down:
                overlap = max(origin.column, target.column) < min(origin.column + origin.span.columns, target.column + target.span.columns)
            }
            // Prefer the same visual lane, then the nearest center. Stable index breaks ties.
            let lane = overlap ? 0 : 1
            let distanceSq = primary * primary + secondary * secondary
            if lane < bestLane || (lane == bestLane && distanceSq < bestDistanceSq) {
                bestLane = lane
                bestDistanceSq = distanceSq
                bestIndex = index
            }
        }
        guard let targetIndex = bestIndex else { return false }
        var candidate = current
        if let sectionIndex = candidate.sections?.firstIndex(where: { $0.cardIDs.contains(selectedCardID) }) {
            candidate.sections?[sectionIndex].cardIDs.swapAt(selectedIndex, targetIndex)
        } else {
            guard candidate.sections == nil else { return false }
            candidate.cards.swapAt(selectedIndex, targetIndex)
        }
        return accept(candidate)
    }

    @discardableResult public mutating func drop() -> Bool {
        guard isMoving else { return false }
        beforeMove = nil
        selectedCardID = nil
        return true
    }

    @discardableResult public mutating func cancelMove() -> Bool {
        guard let beforeMove else { return false }
        current = beforeMove
        self.beforeMove = nil
        selectedCardID = nil
        return true
    }

    // Finish or cancel a move before changing presentation so Cancel has one
    // clear meaning and never unexpectedly undoes a separate resize operation.
    @discardableResult public mutating func setSize(_ size: WidgetSize?, cardID: String) -> Bool {
        guard !isMoving, let index = current.cards.firstIndex(where: { $0.id == cardID }) else { return false }
        var candidate = current
        candidate.cards[index].size = size
        return accept(candidate)
    }

    @discardableResult public mutating func setDensity(_ density: DashboardConfiguration.Density, cardID: String) -> Bool {
        guard !isMoving, let index = current.cards.firstIndex(where: { $0.id == cardID }) else { return false }
        var candidate = current
        candidate.cards[index].density = density
        candidate.cards[index].compact = nil
        return accept(candidate)
    }

    @discardableResult public mutating func setColumns(_ columns: Int) -> Bool {
        guard !isMoving, (1...4).contains(columns) else { return false }
        var candidate = current
        candidate.columns = columns
        return accept(candidate)
    }

    @discardableResult public mutating func setVisualDensity(_ density: DashboardConfiguration.VisualDensity) -> Bool {
        guard !isMoving else { return false }
        var candidate = current
        candidate.visualDensity = density
        return accept(candidate)
    }

    @discardableResult public mutating func setAppearance(_ appearance: DashboardAppearance) -> Bool {
        guard !isMoving else { return false }
        var candidate = current
        candidate.appearance = appearance
        return accept(candidate)
    }

    /// Reset only background, accent and board typography/spacing. Card detail,
    /// sizes, columns, paging, sections, sources and import evidence are preserved.
    /// Nil restores legacy defaults without materializing new saved preferences.
    @discardableResult public mutating func resetAppearance() -> Bool {
        guard !isMoving else { return false }
        var candidate = current
        candidate.appearance = nil
        candidate.visualDensity = nil
        return accept(candidate)
    }

    @discardableResult public mutating func setScreenPaging(_ enabled: Bool) -> Bool {
        guard !isMoving else { return false }
        var candidate = current
        candidate.screenPaging = enabled
        return accept(candidate)
    }

    public enum Recommendation: String, CaseIterable, Sendable {
        case overview, balanced, informationDense
        public var title: String {
            switch self {
            case .overview: "Comfortable overview"
            case .balanced: "Balanced board"
            case .informationDense: "Compact monitoring"
            }
        }
        public var summary: String {
            switch self {
            case .overview: "Two columns, comfortable text and screen-fitting pages."
            case .balanced: "Up to three columns, default text and smaller cards."
            case .informationDense: "Up to four columns, compact text and smaller cards."
            }
        }
    }

    /// Explicit draft-only presentation changes. No source, binding, field, section,
    /// order or imported evidence is replaced, and Cancel leaves the saved board intact.
    @discardableResult public mutating func applyRecommendation(_ recommendation: Recommendation) -> Bool {
        guard !isMoving else { return false }
        var candidate = current
        candidate.screenPaging = true
        candidate.columns = recommendation == .overview ? 2 : recommendation == .balanced ? 3 : 4
        candidate.visualDensity = recommendation == .overview ? .comfortable : recommendation == .balanced ? .standard : .compact
        for index in candidate.cards.indices {
            let card = candidate.cards[index]
            if card.chart != nil || card.type == "timeSeries" {
                candidate.cards[index].size = .medium
            } else {
                candidate.cards[index].size = .small
            }
        }
        return accept(candidate)
    }

    /// Cards and section references are validated and accepted as one value.
    @discardableResult public mutating func addCard(_ card: DashboardConfiguration.Card, sectionID: String? = nil) -> Bool {
        guard !isMoving, !current.cards.contains(where: { $0.id == card.id }),
              !original.cards.contains(where: { $0.id == card.id }) else { return false }
        var candidate = current
        candidate.cards.append(card)
        if candidate.sections?.isEmpty == true, sectionID == nil {
            candidate.sections = nil
        } else if let sections = candidate.sections {
            guard let index = sectionID.flatMap({ id in sections.firstIndex { $0.id == id } }) ?? (sectionID == nil ? sections.indices.first : nil) else { return false }
            candidate.sections?[index].cardIDs.append(card.id)
        } else if sectionID != nil { return false }
        return accept(candidate)
    }

    @discardableResult public mutating func duplicateCard(cardID: String, newID: String, sectionID: String? = nil) -> Bool {
        guard var card = current.cards.first(where: { $0.id == cardID }) else { return false }
        card.id = newID
        let destination = sectionID ?? current.sections?.first(where: { $0.cardIDs.contains(cardID) })?.id
        guard addCard(card, sectionID: destination) else { return false }
        if !reboundCardIDs.contains(cardID) { duplicateOrigins[newID] = duplicateOrigins[cardID] ?? cardID }
        return true
    }

    @discardableResult public mutating func removeCard(cardID: String) -> Bool {
        guard !isMoving, current.cards.contains(where: { $0.id == cardID }) else { return false }
        var candidate = current
        candidate.cards.removeAll { $0.id == cardID }
        for index in candidate.sections?.indices ?? [].indices { candidate.sections?[index].cardIDs.removeAll { $0 == cardID } }
        guard accept(candidate) else { return false }
        reboundCardIDs.remove(cardID); duplicateOrigins[cardID] = nil
        return true
    }

    @discardableResult public mutating func updateCard(_ card: DashboardConfiguration.Card, sectionID: String? = nil, explicitRebind: Bool = false) -> Bool {
        guard !isMoving, let index = current.cards.firstIndex(where: { $0.id == card.id }) else { return false }
        let previous = current.cards[index]
        guard card.type == previous.type else { return false }
        var candidate = current
        candidate.cards[index] = card
        if let sectionID {
            guard let destination = candidate.sections?.firstIndex(where: { $0.id == sectionID }) else { return false }
            if candidate.sections?[destination].cardIDs.contains(card.id) == false {
                for index in candidate.sections!.indices { candidate.sections?[index].cardIDs.removeAll { $0 == card.id } }
                candidate.sections?[destination].cardIDs.append(card.id)
            }
        }
        guard accept(candidate) else { return false }
        if explicitRebind || previous.binding.source != card.binding.source || previous.binding.hostId != card.binding.hostId {
            reboundCardIDs.insert(card.id)
            duplicateOrigins[card.id] = nil
        }
        return true
    }

    /// Ownership is part of the same parent editor transaction; no store writes occur here.
    public func ownedLayout(ownership: DashboardLayoutOwnership) throws -> DashboardOwnedLayout {
        var recorded = try ownership.recordingNativeChanges(from: original, to: current)
        if !reboundCardIDs.isEmpty {
            recorded.cardMappings = recorded.cardMappings.filter { !reboundCardIDs.contains($0.value) }
            for id in reboundCardIDs {
                recorded.missingSourceCards[id] = nil
            }
        }
        for (id, origin) in duplicateOrigins {
            if var missing = ownership.missingSourceCards[origin] {
                missing.recoveryDisposition = .nativePresentationOnly
                recorded.missingSourceCards[id] = missing
            }
        }
        return try DashboardOwnedLayout(configuration: current, ownership: recorded).validated()
    }

    /// Chart and other card editors share the same transaction and validation.
    @discardableResult public mutating func upsertCard(_ card: DashboardConfiguration.Card) -> Bool {
        if current.cards.contains(where: { $0.id == card.id }) { return updateCard(card) }
        // Legacy chart insertion requires a section; the new Add flow can explicitly ungroup an empty board.
        guard current.sections?.isEmpty != true else { return false }
        return addCard(card)
    }

    @discardableResult public mutating func setTitle(_ title: String) -> Bool {
        guard !isMoving else { return false }
        var candidate = current
        candidate.title = title
        return accept(candidate)
    }

    @discardableResult public mutating func addSection(id: String, title: String) -> Bool {
        guard !isMoving, current.sections?.contains(where: { $0.id == id }) != true else { return false }
        var candidate = current
        let cardIDs = candidate.sections == nil ? candidate.cards.map(\.id) : []
        candidate.sections = (candidate.sections ?? []) + [.init(id: id, title: title, cardIDs: cardIDs)]
        return accept(candidate)
    }

    @discardableResult public mutating func renameSection(sectionID: String, title: String) -> Bool {
        guard !isMoving, let index = current.sections?.firstIndex(where: { $0.id == sectionID }) else { return false }
        var candidate = current
        candidate.sections?[index].title = title
        return accept(candidate)
    }

    @discardableResult public mutating func moveSection(sectionID: String, by offset: Int) -> Bool {
        guard !isMoving, offset == -1 || offset == 1, let sections = current.sections,
              let index = sections.firstIndex(where: { $0.id == sectionID }),
              sections.indices.contains(index + offset) else { return false }
        var candidate = current
        candidate.sections?.swapAt(index, index + offset)
        return accept(candidate)
    }

    @discardableResult public mutating func removeSection(sectionID: String, destinationSectionID: String?) -> Bool {
        guard !isMoving, let sections = current.sections,
              let section = sections.first(where: { $0.id == sectionID }) else { return false }
        var candidate = current
        if sections.count == 1 {
            guard destinationSectionID == nil else { return false }
            // Flatten in the user's visible order, rather than the backing card array.
            let cardsByID = Dictionary(current.cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            candidate.cards = section.cardIDs.compactMap { cardsByID[$0] }
            candidate.sections = nil
        } else {
            if let destinationSectionID {
                guard destinationSectionID != sectionID,
                      let destination = sections.firstIndex(where: { $0.id == destinationSectionID }) else { return false }
                candidate.sections?[destination].cardIDs.append(contentsOf: section.cardIDs)
            } else if !section.cardIDs.isEmpty { return false }
            candidate.sections?.removeAll { $0.id == sectionID }
        }
        return accept(candidate)
    }

    private mutating func accept(_ candidate: DashboardConfiguration) -> Bool {
        guard (try? candidate.validated()) != nil else { return false }
        current = candidate
        return true
    }
}
