import Foundation

/// Curated starting boards with preset column counts, visual densities, and card configurations.
public enum DashboardLayoutPreset: String, CaseIterable, Identifiable, Sendable {
    case kitchenSink
    case opsWall
    case compactGrid
    case focus

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .kitchenSink: "Kitchen Sink"
        case .opsWall: "Ops Wall"
        case .compactGrid: "Compact Grid"
        case .focus: "Focus"
        }
    }

    public var subtitle: String {
        switch self {
        case .kitchenSink: "2 columns · Default density · Hosts and sample services"
        case .opsWall: "3 columns · Compact density · Multi-section monitoring wall"
        case .compactGrid: "4 columns · Compact density · High-density host overview"
        case .focus: "1 column · Comfortable density · Single-column detail view"
        }
    }

    public var systemImage: String {
        switch self {
        case .kitchenSink: "square.grid.2x2"
        case .opsWall: "rectangle.3.group"
        case .compactGrid: "square.grid.3x3"
        case .focus: "rectangle.portrait"
        }
    }

    public var requiresHealthyDemo: Bool {
        self == .kitchenSink
    }

    public var configuration: DashboardConfiguration {
        switch self {
        case .kitchenSink:
            return DashboardConfiguration(
                title: "Kitchen Sink",
                columns: 2,
                cards: [
                    .init(id: "computers", type: "hosts", title: "Computers", binding: .init(source: "beszel"), density: .detailed, size: .large),
                    .init(id: "books", type: "statistics", title: "Audiobooks", binding: .init(source: "demo:audiobookshelf"), density: .compact, size: .small),
                    .init(id: "media", type: "statistics", title: "Media", binding: .init(source: "demo:jellyfin"), density: .standard, size: .small),
                    .init(id: "services", type: "list", title: "Services", binding: .init(source: "demo:services"), density: .standard, size: .medium)
                ],
                sections: [
                    .init(id: "overview", title: "Overview", cardIDs: ["computers"]),
                    .init(id: "demo-services", title: "Sample services", cardIDs: ["books", "media", "services"])
                ],
                visualDensity: .standard
            )

        case .opsWall:
            return DashboardConfiguration(
                title: "Ops Wall",
                columns: 3,
                cards: [
                    .init(id: "hosts-primary", type: "hosts", title: "Infrastructure", binding: .init(source: "beszel"), density: .detailed, size: .large),
                    .init(id: "hosts-watch", type: "hosts", title: "Quick watch", binding: .init(source: "beszel"), density: .compact, size: .medium)
                ],
                sections: [
                    .init(id: "infrastructure", title: "Infrastructure", cardIDs: ["hosts-primary"]),
                    .init(id: "watch", title: "Watch", cardIDs: ["hosts-watch"])
                ],
                visualDensity: .compact
            )

        case .compactGrid:
            return DashboardConfiguration(
                title: "Compact Grid",
                columns: 4,
                cards: [
                    .init(id: "computers", type: "hosts", title: "Hosts", binding: .init(source: "beszel"), density: .compact, size: .small)
                ],
                sections: [
                    .init(id: "grid", title: "Compact grid", cardIDs: ["computers"])
                ],
                visualDensity: .compact
            )

        case .focus:
            return DashboardConfiguration(
                title: "Focus",
                columns: 1,
                cards: [
                    .init(id: "computers", type: "hosts", title: "Primary hosts", binding: .init(source: "beszel"), density: .detailed, size: .large)
                ],
                sections: [
                    .init(id: "focus", title: "Focus", cardIDs: ["computers"])
                ],
                visualDensity: .comfortable
            )
        }
    }
}

extension ConfigurationStore {
    /// Suggests a unique layout name for a preset without overwriting existing saved layouts.
    public func suggestedName(for preset: DashboardLayoutPreset) -> String {
        let base = preset.title
        if !layouts.contains(where: { $0.name.caseInsensitiveCompare(base) == .orderedSame }) {
            return base
        }
        for number in 2...(DashboardLayoutCollection.maximumLayouts + 1) {
            let candidate = "\(base) \(number)"
            if !layouts.contains(where: { $0.name.caseInsensitiveCompare(candidate) == .orderedSame }) {
                return candidate
            }
        }
        return base
    }

    /// Creates a new isolated saved layout from a built-in preset.
    @discardableResult
    public func createLayout(from preset: DashboardLayoutPreset, name: String? = nil) -> Bool {
        let resolvedName = name ?? suggestedName(for: preset)
        if preset.requiresHealthyDemo, !policy.allows(.healthyDemo) {
            return createKitchenSinkLayout(name: resolvedName)
        }
        return createLayout(name: resolvedName, configuration: preset.configuration)
    }
}
