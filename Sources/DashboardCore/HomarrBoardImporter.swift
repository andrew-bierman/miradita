import Foundation

/// Imports a decoded v2.6.0 board projection, not arbitrary web widgets or executable content.
public enum HomarrBoardImporter {
    public static func decode(_ data: Data) throws -> DashboardConfiguration {
        guard data.count <= DashboardConfiguration.maximumBytes else { throw ConfigurationError.tooLarge }
        do {
            let board = try JSONDecoder().decode(Board.self, from: data)
            guard board.version == nil, board.items.count <= 32,
                  Set(board.items.map(\.id)).count == board.items.count,
                  Set(board.layouts.map(\.id)).count == board.layouts.count,
                  let base = board.layouts.first(where: { $0.role == "base" }),
                  (1...64).contains(base.columnCount) else { throw ConfigurationError.invalid }
            let layoutIDs = Set(board.layouts.map(\.id))
            for item in board.items {
                guard item.layouts.allSatisfy({ layoutIDs.contains($0.layoutId) && $0.xOffset >= 0 && $0.yOffset >= 0 }),
                      item.layouts.contains(where: { $0.layoutId == base.id }) else { throw ConfigurationError.invalid }
            }
            func position(_ item: Item) -> (String, Int, Int, String) {
                let layout = item.layouts.first { $0.layoutId == base.id }!
                return (layout.sectionId, layout.yOffset, layout.xOffset, item.id)
            }
            var cards: [DashboardConfiguration.Card] = []
            for item in board.items.sorted(by: { position($0) < position($1) }) {
                let title = item.advancedOptions?.title
                if item.kind == "stats", let entries = item.options?.entries {
                    guard entries.count <= 100, Set(entries.map(\.id)).count == entries.count else { throw ConfigurationError.invalid }
                    for entry in entries where !entry.hidden {
                        guard !entry.integrationId.isEmpty, !entry.metric.isEmpty, !entry.id.isEmpty else { throw ConfigurationError.invalid }
                        cards.append(.init(id: "\(item.id):\(entry.id)", type: "statistics", title: title,
                                           binding: .init(source: "homarr:\(entry.integrationId)", fieldKeys: [entry.metric], fieldLabels: entry.label.isEmpty ? nil : [entry.metric: entry.label]), compact: entry.compact))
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
