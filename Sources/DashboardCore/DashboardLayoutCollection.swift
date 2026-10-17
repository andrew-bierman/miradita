import Foundation

/// Layouts contain source references, never session credentials. Active selection stays device-local.
public struct DashboardLayoutCollection: Codable, Equatable, Sendable {
    public static let maximumLayouts = 16
    public static let maximumBytes = 8 * 1_024 * 1_024
    public var version: Int = 1
    public var layouts: [NamedDashboardLayout]

    public init(layouts: [NamedDashboardLayout]) { self.layouts = layouts }

    public func validated() throws -> Self {
        guard version == 1, !layouts.isEmpty, layouts.count <= Self.maximumLayouts,
              Set(layouts.map(\.id)).count == layouts.count else { throw LayoutCollectionError.invalid }
        var names = Set<String>()
        for layout in layouts {
            guard !layout.id.isEmpty, layout.id.count <= 128,
                  !layout.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  layout.name.count <= 80,
                  names.insert(layout.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()).inserted
            else { throw LayoutCollectionError.invalid }
            _ = try layout.configuration.validated()
            if let ownership = layout.ownership {
                _ = try DashboardOwnedLayout(configuration: layout.configuration, ownership: ownership).validated()
            }
            // Reject over-budget boards rather than replacing or dropping their evidence.
            _ = try layout.configuration.encoded()
        }
        return self
    }

    public func encoded() throws -> Data {
        _ = try validated()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else { throw LayoutCollectionError.tooLarge }
        return data
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw LayoutCollectionError.tooLarge }
        return try JSONDecoder().decode(Self.self, from: data).validated()
    }
}

public enum LayoutCollectionError: LocalizedError {
    case invalid, tooLarge, missing, lastLayout, conflict, unreadable
    public var errorDescription: String? {
        switch self {
        case .invalid: "Use 1–16 layouts with unique names of 1–80 characters and supported configurations."
        case .tooLarge: "Saved layouts exceed the 8 MB collection limit. No layouts were changed."
        case .missing: "This layout no longer exists. Reopen the layout picker."
        case .lastLayout: "Keep at least one saved layout."
        case .conflict: "The active layout changed. Reopen the editor before saving."
        case .unreadable: "Saved layouts could not be read. Their original data is preserved on this device; changes are disabled until the collection is recovered."
        }
    }
}
