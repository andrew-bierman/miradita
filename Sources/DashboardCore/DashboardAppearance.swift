import SwiftUI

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

/// Applies native Liquid Glass on iOS 26 / macOS 26 / tvOS 26+ with a material fallback on earlier releases.
public struct DashboardGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    public let shape: S
    public let isInteractive: Bool
    public let includeLegacyRim: Bool
    public let darkRim: Bool

    public init(
        in shape: S,
        isInteractive: Bool = false,
        includeLegacyRim: Bool = false,
        darkRim: Bool = true
    ) {
        self.shape = shape
        self.isInteractive = isInteractive
        self.includeLegacyRim = includeLegacyRim
        self.darkRim = darkRim
    }

    public func body(content: Content) -> some View {
        #if os(iOS) || os(macOS) || os(tvOS)
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, *) {
            content.glassEffect(isInteractive ? .regular.interactive() : .regular, in: shape)
        } else {
            legacySurface(content)
        }
        #else
        legacySurface(content)
        #endif
    }

    @ViewBuilder
    private func legacySurface(_ content: Content) -> some View {
        content
            .background(.regularMaterial, in: shape)
            .overlay {
                if includeLegacyRim {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: darkRim
                                ? [Color.white.opacity(0.20), Color.white.opacity(0.05)]
                                : [Color.black.opacity(0.10), Color.black.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                }
            }
    }
}

/// Groups sibling Liquid Glass surfaces into a `GlassEffectContainer` on iOS/macOS/tvOS 26+.
public struct DashboardGlassContainer<Content: View>: View {
    public let spacing: CGFloat
    private let content: Content

    public init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        #if os(iOS) || os(macOS) || os(tvOS)
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

public extension View {
    func dashboardGlassSurface<S: InsettableShape>(
        in shape: S,
        interactive: Bool = false,
        includeLegacyRim: Bool = false,
        darkRim: Bool = true
    ) -> some View {
        modifier(
            DashboardGlassSurfaceModifier(
                in: shape,
                isInteractive: interactive,
                includeLegacyRim: includeLegacyRim,
                darkRim: darkRim
            )
        )
    }
}
