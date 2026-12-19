import SwiftUI

/// Shared Apple-native visual tokens and micro-components for Miradita across
/// tvOS, iOS, iPadOS, and macOS. Respects Dynamic Type, Light/Dark contrast,
/// reduced motion, and platform safe-area contracts.
enum DashboardDesign {
    static var cardCornerRadius: CGFloat {
        #if os(tvOS)
        22
        #else
        16
        #endif
    }

    static var badgeCornerRadius: CGFloat {
        #if os(tvOS)
        14
        #else
        8
        #endif
    }

    /// Semantic utilization color calibrated for Light and Dark mode contrast.
    static func utilizationColor(for percent: Double?, accent: Color = .accentColor) -> Color {
        guard let percent, percent.isFinite else { return .secondary }
        if percent >= 88 { return .red }
        if percent >= 70 { return .orange }
        return accent
    }

    /// System canvas background behind elevated dashboard cards.
    static func canvasBackground(for background: DashboardAppearance.Background, colorScheme: ColorScheme) -> Color {
        switch background {
        case .system:
            #if os(tvOS)
            return .clear
            #elseif os(macOS)
            return Color(nsColor: .windowBackgroundColor)
            #else
            return Color(uiColor: .systemGroupedBackground)
            #endif
        case .midnight:
            return Color(red: 0.04, green: 0.04, blue: 0.05)
        case .slate:
            return Color(red: 0.09, green: 0.11, blue: 0.14)
        }
    }
}

/// Elevated Apple-style card container with crisp semantic fill and hairline border.
struct DashboardCardSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = DashboardDesign.cardCornerRadius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(tvOS)
        content
            .background(.regularMaterial, in: shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.20), Color.white.opacity(0.05)]
                            : [Color.black.opacity(0.10), Color.black.opacity(0.03)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
        #elseif os(macOS)
        content
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay {
                shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
            }
        #else
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.strokeBorder(
                    Color(uiColor: .separator).opacity(colorScheme == .dark ? 0.45 : 0.3),
                    lineWidth: 0.5
                )
            }
        #endif
    }
}

extension View {
    func dashboardCardSurface(cornerRadius: CGFloat = DashboardDesign.cardCornerRadius) -> some View {
        modifier(DashboardCardSurfaceModifier(cornerRadius: cornerRadius))
    }
}

/// Clean semantic backdrop for dashboard surfaces.
struct DashboardCanvasBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    let appearance: DashboardAppearance

    var body: some View {
        DashboardDesign.canvasBackground(for: appearance.background, colorScheme: colorScheme)
            .ignoresSafeArea()
    }
}

/// Thin utilization capsule beneath CPU / RAM / Disk percentages; honours `height` on every platform.
struct MetricUtilizationBar: View {
    let percent: Double?
    var height: CGFloat = 5
    @Environment(\.colorScheme) private var colorScheme

    private var clampedFraction: Double {
        guard let percent, percent.isFinite else { return 0 }
        return min(max(percent / 100, 0), 1)
    }

    private var fillColor: Color {
        DashboardDesign.utilizationColor(for: percent)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08))
                if percent != nil {
                    Capsule()
                        .fill(fillColor)
                        .frame(width: max(height, proxy.size.width * clampedFraction))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Compact Apple-style tinted status pill (UP / DOWN / STALE / DEMO).
struct StatusBadgePill: View {
    let text: String
    var systemImage: String? = nil
    let tint: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(foregroundTint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
    }

    /// System green/orange/red on a light tinted pill fall below WCAG AA; darken them in light mode.
    private var foregroundTint: Color {
        if colorScheme == .light {
            if tint == .green { return Color(red: 0.08, green: 0.48, blue: 0.22) }
            if tint == .orange { return Color(red: 0.72, green: 0.34, blue: 0.0) }
            if tint == .red { return Color(red: 0.74, green: 0.12, blue: 0.12) }
        }
        return tint
    }
}

/// Soft tinted icon tile for host headers and metric cards.
struct DashboardIconBadge: View {
    let systemImage: String
    var tint: Color = .accentColor
    @Environment(\.colorScheme) private var colorScheme

    private var dimension: CGFloat {
        #if os(tvOS)
        44
        #else
        32
        #endif
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(dimension > 40 ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: dimension, height: dimension)
            .background(
                tint.opacity(colorScheme == .dark ? 0.20 : 0.12),
                in: RoundedRectangle(cornerRadius: DashboardDesign.badgeCornerRadius, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

#if !os(tvOS)
/// Apple Settings-style solid rounded square icon badge for iOS, iPadOS, and macOS.
struct SettingsIconBadge: View {
    let systemImage: String
    let tint: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 7))
            .accessibilityHidden(true)
    }
}
#endif
