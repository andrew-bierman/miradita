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

/// A card's preferred column in a two-column reflow. `nil` spans the full width.
struct DashboardColumnKey: LayoutValueKey {
    static let defaultValue: Int? = nil
}

extension View {
    /// Assigns a card to a 0-based column for `DashboardReflowLayout`.
    func dashboardColumn(_ column: Int?) -> some View {
        layoutValue(key: DashboardColumnKey.self, value: column)
    }
}

/// Vertical fold geometry in the laid-out view's local coordinate space.
/// Inactive divisions still report `hasDivision` so columns do not jump while folding.
struct DashboardFoldDivision: Equatable, Sendable {
    var hasDivision = false
    var leadingEdge: CGFloat?
    var trailingEdge: CGFloat?
    var isActive = false
    var leadingMargin: CGFloat = 0
    var trailingMargin: CGFloat = 0

    static let none = DashboardFoldDivision()
}

#if os(iOS) && compiler(>=6.4)
@available(iOS 27.1, *)
private func dashboardFoldDivision(from proxy: GeometryProxy) -> DashboardFoldDivision {
    // Keep only vertical divisions for column layouts, including zero-width
    // inactive regions so an even split survives the fold state changing.
    let divisions = proxy.reservedRegions(kind: .division, options: .includeInactive)
    guard let division = divisions.first(where: { region in
        let frame = region.frame
        return frame.height > frame.width || frame.width == 0
    }) else { return .none }
    let frame = division.frame
    guard division.isActive, frame.width > 0, frame.height > 0 else {
        return DashboardFoldDivision(hasDivision: true)
    }
    let margins = division.margins
    return DashboardFoldDivision(
        hasDivision: true,
        leadingEdge: frame.minX,
        trailingEdge: frame.maxX,
        isActive: true,
        leadingMargin: max(0, margins.leading),
        trailingMargin: max(0, margins.trailing)
    )
}
#endif

/// Row-major two-column reflow for scrolling card screens on iPhone Duo's inner
/// display and other regular-width contexts. Each child reads its column from
/// `DashboardColumnKey`; children without a column span the full width. Rows use
/// their tallest card height so reading and VoiceOver order stay single-column
/// order, and the gutter can sit over an active vertical fold.
struct DashboardReflowLayout: Layout {
    var spacing: CGFloat
    var fold: DashboardFoldDivision = .none
    var direction: LayoutDirection = .leftToRight

    private var gap: CGFloat { max(0, spacing) }

    private struct Segment {
        let leadingStart: CGFloat
        let trailingStart: CGFloat
        let leadingWidth: CGFloat
        let trailingWidth: CGFloat
        let contentStart: CGFloat
        let contentWidth: CGFloat
        let columns: Int
    }

    private struct Slot {
        let index: Int
        let column: Int?
        let width: CGFloat
        let height: CGFloat
    }

    private struct Row {
        var slots: [Slot] = []
        var height: CGFloat = 0

        mutating func append(_ slot: Slot) {
            slots.append(slot)
            height = max(height, slot.height)
        }
    }

    private func segment(for width: CGFloat) -> Segment {
        let resolvedWidth = max(0, width)
        // An active fold sizes each side separately so asymmetric camera/fold
        // margins are respected and no card spans the reserved division.
        if fold.isActive, let leading = fold.leadingEdge, let trailing = fold.trailingEdge {
            let leadingMargin = min(max(0, fold.leadingMargin), resolvedWidth / 2)
            let trailingMargin = min(max(0, fold.trailingMargin), resolvedWidth / 2)
            let leadingEnd = min(max(leadingMargin, leading - gap / 2), resolvedWidth)
            let trailingStart = max(min(resolvedWidth - trailingMargin, trailing + gap / 2), 0)
            let leadingWidth = leadingEnd - leadingMargin
            let trailingWidth = resolvedWidth - trailingMargin - trailingStart
            if leadingWidth >= 1, trailingWidth >= 1 {
                return Segment(leadingStart: leadingMargin, trailingStart: trailingStart,
                               leadingWidth: leadingWidth, trailingWidth: trailingWidth,
                               contentStart: leadingMargin,
                               contentWidth: resolvedWidth - leadingMargin - trailingMargin, columns: 2)
            }
        }
        let contentStart = fold.isActive ? min(max(0, fold.leadingMargin), resolvedWidth / 2) : 0
        let trailingInset = fold.isActive ? min(max(0, fold.trailingMargin), resolvedWidth / 2) : 0
        let contentWidth = max(0, resolvedWidth - contentStart - trailingInset)
        guard contentWidth >= 320 + gap else {
            return Segment(leadingStart: contentStart, trailingStart: contentStart,
                           leadingWidth: contentWidth, trailingWidth: 0,
                           contentStart: contentStart, contentWidth: contentWidth, columns: 1)
        }
        let leadingWidth = max(0, (contentWidth - gap) / 2)
        let trailingWidth = max(0, contentWidth - gap - leadingWidth)
        return Segment(leadingStart: contentStart, trailingStart: contentStart + leadingWidth + gap,
                       leadingWidth: leadingWidth, trailingWidth: trailingWidth,
                       contentStart: contentStart, contentWidth: contentWidth, columns: 2)
    }

    private func rows(for subviews: Subviews, width: CGFloat, segment: Segment) -> [Row] {
        var result: [Row] = []
        var pending = Row()
        func flush() {
            if !pending.slots.isEmpty {
                result.append(pending)
                pending = Row()
            }
        }
        for (index, subview) in subviews.enumerated() {
            let requested = subview[DashboardColumnKey.self]
            if let requested, segment.columns == 2 {
                let column = requested == 1 ? 1 : 0
                if pending.slots.contains(where: { $0.column == column }) { flush() }
                let cellWidth = column == 0 ? segment.leadingWidth : segment.trailingWidth
                let height = subview.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height
                pending.append(Slot(index: index, column: column, width: cellWidth, height: height))
                if pending.slots.count == 2 { flush() }
            } else {
                flush()
                let height = subview.sizeThatFits(ProposedViewSize(width: segment.contentWidth, height: nil)).height
                var row = Row()
                row.append(Slot(index: index, column: nil, width: segment.contentWidth, height: height))
                result.append(row)
            }
        }
        flush()
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat
        if let proposed = proposal.width {
            width = max(0, proposed)
        } else {
            width = max(0, subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0)
        }
        let segment = segment(for: width)
        let laidOutRows = rows(for: subviews, width: width, segment: segment)
        let height = laidOutRows.map(\.height).reduce(0, +) + CGFloat(max(0, laidOutRows.count - 1)) * gap
        return CGSize(width: width, height: max(0, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let segment = segment(for: bounds.width)
        let laidOutRows = rows(for: subviews, width: bounds.width, segment: segment)
        var y = bounds.minY
        for row in laidOutRows {
            for slot in row.slots {
                let localX: CGFloat
                if let column = slot.column, segment.columns == 2 {
                    localX = column == 0 ? segment.leadingStart : segment.trailingStart
                } else {
                    localX = segment.contentStart
                }
                let x = direction == .rightToLeft
                    ? bounds.maxX - localX - slot.width
                    : bounds.minX + localX
                subviews[slot.index].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: slot.width, height: row.height)
                )
            }
            y += row.height + gap
        }
    }
}

/// Two-column card reflow on regular-width, non-accessibility contexts with a
/// single-column LazyVStack fallback for compact iPhone and Dynamic Type sizes.
struct DashboardReflowCardGrid<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content
    @State private var fold = DashboardFoldDivision.none

    var body: some View {
        if horizontalSizeClass != .compact && !dynamicTypeSize.isAccessibilitySize {
            DashboardReflowLayout(spacing: spacing, fold: fold, direction: layoutDirection) {
                content()
            }
            .onGeometryChange(for: DashboardFoldDivision.self) { proxy in
                #if os(iOS) && compiler(>=6.4)
                if #available(iOS 27.1, *) {
                    return dashboardFoldDivision(from: proxy)
                }
                #endif
                return DashboardFoldDivision.none
            } action: { division in
                if division != fold { fold = division }
            }
        } else {
            LazyVStack(alignment: .leading, spacing: spacing) {
                content()
            }
        }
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
