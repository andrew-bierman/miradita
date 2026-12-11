import SwiftUI

/// Shared Apple-native visual tokens and micro-components for Miradita across
/// tvOS, iOS, iPadOS, and macOS. Respects Dynamic Type, Light/Dark contrast,
/// reduced motion, and platform safe-area contracts.
enum DashboardDesign {
    static var cardCornerRadius: CGFloat {
        #if os(tvOS)
        22
        #else
        20
        #endif
    }

    static var badgeCornerRadius: CGFloat {
        #if os(tvOS)
        14
        #else
        10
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
            return colorScheme == .dark ? Color(white: 0.08) : Color(red: 0.953, green: 0.957, blue: 0.969)
            #else
            return colorScheme == .dark ? .black : Color(red: 0.949, green: 0.949, blue: 0.969)
            #endif
        case .midnight:
            return Color(red: 0.03, green: 0.04, blue: 0.06)
        case .slate:
            return Color(red: 0.08, green: 0.11, blue: 0.16)
        }
    }
}

/// Elevated Apple-style card container with crisp hairline border and subtle depth.
struct DashboardCardSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var cornerRadius: CGFloat = DashboardDesign.cardCornerRadius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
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
        #else
        content
            .background(cardFill, in: shape)
            .overlay {
                shape.strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.06),
                    lineWidth: colorScheme == .dark ? 0.75 : 0.5
                )
            }
            .shadow(
                color: colorScheme == .dark ? .clear : Color.black.opacity(0.055),
                radius: 12,
                x: 0,
                y: 4
            )
        #endif
    }

    private var cardFill: AnyShapeStyle {
        #if os(macOS)
        if colorScheme == .dark {
            return AnyShapeStyle(Color(white: 0.135))
        }
        return AnyShapeStyle(Color.white)
        #else
        if colorScheme == .dark {
            return AnyShapeStyle(Color(red: 0.11, green: 0.11, blue: 0.12))
        }
        return AnyShapeStyle(Color.white)
        #endif
    }
}

extension View {
    func dashboardCardSurface(cornerRadius: CGFloat = DashboardDesign.cardCornerRadius) -> some View {
        modifier(DashboardCardSurfaceModifier(cornerRadius: cornerRadius))
    }
}

/// Subtle ambient backdrop for custom dark appearances and tvOS polish.
struct DashboardCanvasBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    let appearance: DashboardAppearance

    var body: some View {
        ZStack {
            DashboardDesign.canvasBackground(for: appearance.background, colorScheme: colorScheme)
            if appearance.background != .system {
                RadialGradient(
                    colors: [
                        (appearance.accentColor ?? .blue).opacity(0.14),
                        .clear
                    ],
                    center: .topLeading,
                    startRadius: 40,
                    endRadius: 680
                )
            }
        }
        .ignoresSafeArea()
    }
}

/// Thin Apple-style utilization capsule gauge beneath CPU / RAM / Disk percentages.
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
            let trackColor = colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                if percent != nil {
                    Capsule()
                        .fill(fillColor.gradient)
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
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(foregroundTint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(colorScheme == .dark ? 0.22 : 0.13), in: Capsule())
    }

    /// Keeps contrast comfortably above WCAG AA in light mode on white surfaces.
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
        48
        #else
        36
        #endif
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(dimension > 40 ? .title3.weight(.semibold) : .body.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: dimension, height: dimension)
            .background(
                tint.opacity(colorScheme == .dark ? 0.20 : 0.12),
                in: RoundedRectangle(cornerRadius: DashboardDesign.badgeCornerRadius)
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
