import Foundation

/// Imports a decoded v2.6.0 board projection, not arbitrary web widgets or executable content.
public enum HomarrBoardImporter {
    public static func decode(_ data: Data) throws -> DashboardConfiguration {
        guard data.count <= DashboardConfiguration.maximumBytes else { throw ConfigurationError.tooLarge }
        do {
            let board = try JSONDecoder().decode(Board.self, from: data)
            guard board.version == nil, board.items.count <= 32 else { throw ConfigurationError.invalid }
            var layoutIDs = Set<String>(minimumCapacity: board.layouts.count)
            var baseLayout: Layout?
            for layout in board.layouts {
                guard layoutIDs.insert(layout.id).inserted else { throw ConfigurationError.invalid }
                if baseLayout == nil && layout.role == "base" {
                    baseLayout = layout
                }
            }
            guard let base = baseLayout, (1...64).contains(base.columnCount) else { throw ConfigurationError.invalid }

            var seenItemIDs = Set<String>(minimumCapacity: board.items.count)
            var positionedItems: [(item: Item, sectionId: String, yOffset: Int, xOffset: Int)] = []
            positionedItems.reserveCapacity(board.items.count)
            for item in board.items {
                guard seenItemIDs.insert(item.id).inserted else { throw ConfigurationError.invalid }
                var basePlacement: Placement?
                for placement in item.layouts {
                    guard layoutIDs.contains(placement.layoutId), placement.xOffset >= 0, placement.yOffset >= 0 else {
                        throw ConfigurationError.invalid
                    }
                    if basePlacement == nil && placement.layoutId == base.id {
                        basePlacement = placement
                    }
                }
                guard let basePlacement else { throw ConfigurationError.invalid }
                positionedItems.append((item, basePlacement.sectionId, basePlacement.yOffset, basePlacement.xOffset))
            }
            if positionedItems.count > 1 {
                positionedItems.sort { left, right in
                    if left.sectionId != right.sectionId { return left.sectionId < right.sectionId }
                    if left.yOffset != right.yOffset { return left.yOffset < right.yOffset }
                    if left.xOffset != right.xOffset { return left.xOffset < right.xOffset }
                    return left.item.id < right.item.id
                }
            }
            var cards: [DashboardConfiguration.Card] = []
            cards.reserveCapacity(positionedItems.count)
            for entry in positionedItems {
                let item = entry.item
                let title = item.advancedOptions?.title
                if item.kind == "stats", let entries = item.options?.entries {
                    guard entries.count <= 100 else { throw ConfigurationError.invalid }
                    var seenEntryIDs = Set<String>(minimumCapacity: entries.count)
                    for statEntry in entries {
                        guard seenEntryIDs.insert(statEntry.id).inserted else { throw ConfigurationError.invalid }
                        if statEntry.hidden { continue }
                        guard !statEntry.integrationId.isEmpty, !statEntry.metric.isEmpty, !statEntry.id.isEmpty else {
                            throw ConfigurationError.invalid
                        }
                        cards.append(.init(id: "\(item.id):\(statEntry.id)", type: "statistics", title: title,
                                           binding: .init(source: "homarr:\(statEntry.integrationId)", fieldKeys: [statEntry.metric], fieldLabels: statEntry.label.isEmpty ? nil : [statEntry.metric: statEntry.label]), compact: statEntry.compact))
                    }
                } else {
                    // Unknown kinds and unimplemented provider bindings remain visible; never guess a direct-hub match.
                    cards.append(.init(id: item.id, type: "homarr:\(item.kind)", title: title,
                                       binding: .init(source: "homarr:unresolved")))
                }
            }
            let title = board.pageTitle.flatMap { $0.isEmpty ? nil : $0 } ?? board.name
            return try DashboardConfiguration(title: title, columns: min(4, max(1, (base.columnCount + 2) / 3)), cards: cards).validated()
        } catch let error as ConfigurationError { throw error }
        catch { throw ConfigurationError.invalid }
    }
    private struct Board: Decodable {
        let version: Int?
        let name: String
        let pageTitle: String?
        let layouts: [Layout]
        let items: [Item]
    }
    private struct Layout: Decodable { let id: String; let role: String; let columnCount: Int }
    private struct Placement: Decodable { let layoutId: String; let sectionId: String; let xOffset: Int; let yOffset: Int }
    private struct Item: Decodable {
        struct Advanced: Decodable { let title: String? }
        struct Options: Decodable { let entries: [Entry]? }
        let id: String; let kind: String
        let advancedOptions: Advanced?
        let layouts: [Placement]
        let options: Options?

        private enum CodingKeys: String, CodingKey { case id, kind, advancedOptions, layouts, options }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(String.self, forKey: .id)
            kind = try values.decode(String.self, forKey: .kind)
            advancedOptions = try values.decodeIfPresent(Advanced.self, forKey: .advancedOptions)
            layouts = try values.decode([Placement].self, forKey: .layouts)
            // Each widget owns its options schema. Unsupported widgets remain visible without parsing theirs.
            options = kind == "stats" ? try values.decodeIfPresent(Options.self, forKey: .options) : nil
        }
    }
    private struct Entry: Decodable {
        let id: String; let integrationId: String; let metric: String; let label: String
        let hidden: Bool; let compact: Bool
    }
}
