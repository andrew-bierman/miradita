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

/// Column placement for two-column card reflow. Cards without an explicit
/// column span both columns, matching the compact reading order.
struct DashboardReflowColumnKey: LayoutValueKey {
    static let defaultValue: Int? = nil
}

extension View {
    /// Assigns a card to a 0-based column for `DashboardReflowLayout`.
    func dashboardReflowColumn(_ column: Int?) -> some View {
        layoutValue(key: DashboardReflowColumnKey.self, value: column)
    }
}

/// Vertical fold geometry in the card layout's coordinate space. Earlier systems
/// and non-foldable displays report an empty value and get an even split.
struct DashboardFoldMetrics: Equatable, Sendable {
    var hasDivision = false
    var leadingEdge: CGFloat?
    var trailingEdge: CGFloat?
    var isActive = false
    var leadingMargin: CGFloat = 0
    var trailingMargin: CGFloat = 0

    init() {}

    /// Reads a vertical division in the geometry's coordinate space, shifting
    /// its edges by `horizontalInset` when the layout sits inside padded content.
    init(reading proxy: GeometryProxy, horizontalInset: CGFloat = 0) {
        #if os(iOS) && compiler(>=6.4)
        if #available(iOS 27.1, *) {
            // Include inactive regions so columns stay anchored to the same fold
            // while folding; only an active region widens the gutter.
            let divisions = proxy.reservedRegions(kind: .division, options: .includeInactive)
            guard let region = divisions.first(where: { region in
                let frame = region.frame
                return frame.height > frame.width && frame.width > 0 && frame.height > 0
            }) else { return }
            hasDivision = true
            let frame = region.frame
            leadingEdge = frame.minX - horizontalInset
            trailingEdge = frame.maxX - horizontalInset
            let margins = region.margins
            leadingMargin = max(0, margins.leading)
            trailingMargin = max(0, margins.trailing)
            isActive = region.isActive && frame.width > 0 && frame.height > 0
        }
        #endif
    }
}

/// Reflows a card screen into two columns around the fold, keeping source order
/// as the reading and VoiceOver order. Children marked with `.dashboardReflowColumn`
/// fill their column top-down; unmarked children span both columns. An active fold
/// sizes each side separately from the region's edges and margins so asymmetric
/// camera/fold insets are respected and no card crosses the hinge.
struct DashboardReflowLayout: Layout {
    var spacing: CGFloat
    var minimumCardWidth: CGFloat = 320
    var fold: DashboardFoldMetrics = DashboardFoldMetrics()
    var direction: LayoutDirection = .leftToRight

    private var gap: CGFloat { max(0, spacing) }

    private struct Metrics {
        let leftX: CGFloat
        let leftWidth: CGFloat
        let rightX: CGFloat
        let rightWidth: CGFloat
        let fullX: CGFloat
        let fullWidth: CGFloat
        let columns: Int
    }

    private struct Placement {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
    }

    private func metrics(for width: CGFloat) -> Metrics {
        let resolvedWidth = max(0, width)
        // Region frames are already layout-direction relative (the query
        // mirrors by default). Apply margins only while the fold is active.
        let leadingMargin = fold.isActive ? min(max(0, fold.leadingMargin), resolvedWidth / 2) : 0
        let trailingMargin = fold.isActive ? min(max(0, fold.trailingMargin), resolvedWidth / 2) : 0
        let contentStart = leadingMargin
        let contentWidth = max(0, resolvedWidth - leadingMargin - trailingMargin)
        let single = Metrics(
            leftX: direction == .rightToLeft ? trailingMargin : contentStart,
            leftWidth: contentWidth, rightX: 0, rightWidth: 0,
            fullX: direction == .rightToLeft ? trailingMargin : contentStart,
            fullWidth: contentWidth, columns: 1)
        if fold.hasDivision, let leading = fold.leadingEdge, let trailing = fold.trailingEdge,
           trailing > leading {
            // Match DashboardPresentationRules.reflowRegions: inactive divisions
            // anchor columns with the normal spacing, active folds widen the
            // gutter to clear the hinge, and asymmetric margins shape each side.
            let divisionWidth = trailing - leading
            let gutter = fold.isActive
                ? max(gap, divisionWidth + DashboardPresentationRules.activeFoldPadding)
                : gap
            let upper = resolvedWidth - trailingMargin
            let midX = min(max((leading + trailing) / 2, leadingMargin), max(leadingMargin, upper))
            let leadingEnd = min(max(midX - gutter / 2, leadingMargin), max(leadingMargin, upper))
            let trailingStart = min(max(midX + gutter / 2, leadingMargin), max(leadingMargin, upper))
            let leadingWidth = max(0, leadingEnd - leadingMargin)
            let trailingWidth = max(0, resolvedWidth - trailingMargin - trailingStart)
            if leadingWidth > 0, trailingWidth > 0,
               leadingWidth >= minimumCardWidth, trailingWidth >= minimumCardWidth {
                if direction == .rightToLeft {
                    return Metrics(leftX: trailingMargin, leftWidth: trailingWidth,
                                   rightX: resolvedWidth - leadingEnd, rightWidth: leadingWidth,
                                   fullX: trailingMargin, fullWidth: contentWidth, columns: 2)
                }
                return Metrics(leftX: contentStart, leftWidth: leadingWidth,
                               rightX: trailingStart, rightWidth: trailingWidth,
                               fullX: contentStart, fullWidth: contentWidth, columns: 2)
            }
            return single
        }
        guard minimumCardWidth > 0, contentWidth >= 2 * minimumCardWidth + gap else { return single }
        let leadingWidth = (contentWidth - gap) / 2
        let trailingStart = contentStart + leadingWidth + gap
        let trailingWidth = max(0, contentWidth - gap - leadingWidth)
        if direction == .rightToLeft {
            return Metrics(leftX: trailingMargin, leftWidth: trailingWidth,
                           rightX: resolvedWidth - leadingWidth, rightWidth: leadingWidth,
                           fullX: trailingMargin, fullWidth: contentWidth, columns: 2)
        }
        return Metrics(leftX: contentStart, leftWidth: leadingWidth,
                       rightX: trailingStart, rightWidth: trailingWidth,
                       fullX: contentStart, fullWidth: contentWidth, columns: 2)
    }

    private func placements(for subviews: Subviews, width: CGFloat) -> ([Placement], CGFloat) {
        let layout = metrics(for: width)
        // Column indices track physical left/right so unequal fold sides stay anchored.
        var columnY: [CGFloat] = [0, 0]
        var result: [Placement] = []
        result.reserveCapacity(subviews.count)
        for subview in subviews {
            let requested = subview[DashboardReflowColumnKey.self]
            let column: Int? = layout.columns == 2 ? requested.map { $0 == 1 ? 1 : 0 } : nil
            if let column {
                let side = direction == .rightToLeft ? 1 - column : column
                let childWidth = side == 0 ? layout.leftWidth : layout.rightWidth
                let x = side == 0 ? layout.leftX : layout.rightX
                let y = columnY[side]
                let height = subview.sizeThatFits(ProposedViewSize(width: childWidth, height: nil)).height
                result.append(Placement(x: x, y: y, width: childWidth))
                columnY[side] = y + height + gap
            } else {
                let y = max(columnY[0], columnY[1])
                let childWidth = layout.fullWidth
                let height = subview.sizeThatFits(ProposedViewSize(width: childWidth, height: nil)).height
                result.append(Placement(x: layout.fullX, y: y, width: childWidth))
                let nextY = y + height + gap
                columnY = [nextY, nextY]
            }
        }
        let contentHeight = max(0, max(columnY[0], columnY[1]) - gap)
        return (result, contentHeight)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat
        if let proposed = proposal.width {
            width = max(0, proposed)
        } else {
            width = max(0, subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0)
        }
        let (_, height) = placements(for: subviews, width: width)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (items, _) = placements(for: subviews, width: bounds.width)
        for (index, item) in items.enumerated() where index < subviews.count {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + item.y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: item.width, height: nil)
            )
        }
    }
}

/// Two-column card reflow on regular-width, non-accessibility contexts with a
/// single-column fallback for compact iPhone, narrow regular windows and
/// Dynamic Type sizes.
struct DashboardReflowCardGrid<Content: View>: View {
    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    let spacing: CGFloat
    var minimumCardWidth: CGFloat = 320
    @ViewBuilder let content: () -> Content
    @State private var fold = DashboardFoldMetrics()

    var body: some View {
        #if os(macOS)
        // macOS windows resize freely and have no horizontal size class; the
        // layout's own width guard picks one or two readable columns.
        if !dynamicTypeSize.isAccessibilitySize {
            reflow
        } else {
            singleColumn
        }
        #else
        if horizontalSizeClass != .compact && !dynamicTypeSize.isAccessibilitySize {
            reflow
        } else {
            singleColumn
        }
        #endif
    }

    private var reflow: some View {
        DashboardReflowLayout(spacing: spacing, minimumCardWidth: minimumCardWidth, fold: fold, direction: layoutDirection) {
            content()
        }
        .onGeometryChange(for: DashboardFoldMetrics.self) { proxy in
            DashboardFoldMetrics(reading: proxy)
        } action: { metrics in
            if metrics != fold { fold = metrics }
        }
    }

    private var singleColumn: some View {
        LazyVStack(alignment: .leading, spacing: spacing) {
            content()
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
