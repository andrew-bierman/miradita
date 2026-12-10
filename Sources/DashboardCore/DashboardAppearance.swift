/// Bounded, backend-neutral presentation preferences for one saved dashboard.
/// System follows the app/platform appearance; no remote assets or arbitrary colors.
public struct DashboardAppearance: Codable, Equatable, Sendable {
    public enum Background: String, Codable, CaseIterable, Sendable {
        case system, midnight, slate
        public var title: String {
            switch self {
            case .system: "System"
            case .midnight: "Midnight"
            case .slate: "Slate"
            }
        }
    }

    public enum Accent: String, Codable, CaseIterable, Sendable {
        case system, blue, teal, purple
        public var title: String {
            switch self {
            case .system: "System"
            case .blue: "Blue"
            case .teal: "Teal"
            case .purple: "Purple"
            }
        }
    }

    public var background: Background
    public var accent: Accent

    public init(background: Background = .system, accent: Accent = .system) {
        self.background = background
        self.accent = accent
    }

    public static let standard = DashboardAppearance()
}
