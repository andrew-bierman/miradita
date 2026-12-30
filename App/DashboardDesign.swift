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
        // tvOS cards rely on .regularMaterial + .dashboardCardStyle() rather than .glassEffect,
        // which alters tvOS focus routing and accessibility frames inside card buttons.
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

    /// Applies native Liquid Glass on iOS 26 / macOS 26+ when Reduce Transparency is off,
    /// falling back to a crisp semantic surface on earlier OSes, tvOS, visionOS, and Reduce Transparency.
    /// Named apart from DashboardCore's untinted `dashboardGlassSurface(in:)`: app targets compile
    /// `App/` and `Sources/DashboardCore` as one module, so a shared name would be ambiguous.
    func dashboardTintedGlassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(DashboardTintedGlassSurfaceModifier(shape: shape, tint: tint, interactive: interactive))
    }
}

/// Applies native Liquid Glass on iOS 26 / macOS 26+ with Reduce Transparency and cross-platform fallbacks.
struct DashboardTintedGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        #if (os(iOS) || os(macOS)) && compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *), !reduceTransparency {
            if let tint {
                let tinted = tint.opacity(colorScheme == .dark ? 0.24 : 0.14)
                content.glassEffect(
                    interactive ? .regular.tint(tinted).interactive() : .regular.tint(tinted),
                    in: shape
                )
            } else {
                content.glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: shape
                )
            }
        } else {
            fallbackSurface(content)
        }
        #else
        fallbackSurface(content)
        #endif
    }

    @ViewBuilder
    private func fallbackSurface(_ content: Content) -> some View {
        let fillTint = tint.map { $0.opacity(colorScheme == .dark ? 0.20 : 0.12) }
        #if os(macOS)
        content
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay {
                if let fillTint { shape.fill(fillTint) }
            }
            .overlay {
                shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
            }
        #elseif os(tvOS)
        content
            .background(.regularMaterial, in: shape)
            .overlay {
                if let fillTint { shape.fill(fillTint) }
            }
        #else
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                if let fillTint { shape.fill(fillTint) }
            }
            .overlay {
                shape.strokeBorder(
                    Color(uiColor: .separator).opacity(colorScheme == .dark ? 0.45 : 0.3),
                    lineWidth: 0.5
                )
            }
        #endif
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
struct MetricUtilizationBar: View, Equatable {
    let percent: Double?
    var height: CGFloat = 5
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.percent == rhs.percent && lhs.height == rhs.height
    }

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
            .overlay {
                if differentiateWithoutColor {
                    Capsule()
                        .strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.35 : 0.25),
                            lineWidth: 0.75
                        )
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Compact Apple-style tinted status pill (UP / DOWN / STALE / DEMO).
struct StatusBadgePill: View, Equatable {
    let text: String
    var systemImage: String? = nil
    let tint: Color
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.text == rhs.text && lhs.systemImage == rhs.systemImage && lhs.tint == rhs.tint
    }

    var body: some View {
        let label = HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption2.weight(.semibold))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        }
        .foregroundStyle(foregroundTint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)

        pillSurface(label)
            .overlay {
                if reduceTransparency || differentiateWithoutColor {
                    Capsule()
                        .strokeBorder(
                            foregroundTint.opacity(colorScheme == .dark ? 0.45 : 0.35),
                            lineWidth: 1
                        )
                }
            }
    }

    @ViewBuilder
    private func pillSurface<LabelContent: View>(_ label: LabelContent) -> some View {
        #if (os(iOS) || os(macOS)) && compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *), !reduceTransparency {
            label.glassEffect(.regular.tint(tint.opacity(colorScheme == .dark ? 0.28 : 0.16)), in: Capsule())
        } else {
            label.background(tint.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
        }
        #else
        label.background(tint.opacity(colorScheme == .dark ? 0.20 : 0.12), in: Capsule())
        #endif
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
    var divisionHeight: CGFloat = 0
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
            divisionHeight = frame.height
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

    struct Placement {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
    }

    struct CacheKey: Equatable {
        let width: CGFloat
        let spacing: CGFloat
        let minimumCardWidth: CGFloat
        let fold: DashboardFoldMetrics
        let direction: LayoutDirection
        let subviewCount: Int
    }

    struct Cache {
        var key: CacheKey?
        var placements: [Placement] = []
        var contentHeight: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.key = nil
    }

    private func metrics(for width: CGFloat) -> Metrics {
        let resolvedWidth = max(0, width)
        let division: DashboardDivisionGeometry? = {
            guard fold.hasDivision,
                  let leading = fold.leadingEdge, let trailing = fold.trailingEdge,
                  trailing > leading else { return nil }
            return DashboardDivisionGeometry(
                minX: Double(leading), maxX: Double(trailing),
                minY: 0, maxY: Double(fold.divisionHeight),
                isActive: fold.isActive,
                leadingMargin: Double(fold.leadingMargin),
                trailingMargin: Double(fold.trailingMargin))
        }()
        let rules = DashboardPresentationRules(density: .compact, visualDensity: .standard)
        let regions = rules.reflowRegions(
            width: Double(resolvedWidth),
            minimumCardWidth: Double(minimumCardWidth),
            spacing: Double(gap),
            division: division)
        let fullX = direction == .rightToLeft
            ? resolvedWidth - CGFloat(regions.contentStart + regions.contentWidth)
            : CGFloat(regions.contentStart)
        let fullWidth = CGFloat(regions.contentWidth)
        guard regions.columnCount == 2 else {
            return Metrics(leftX: fullX, leftWidth: fullWidth, rightX: 0, rightWidth: 0,
                           fullX: fullX, fullWidth: fullWidth, columns: 1)
        }
        // Core regions use layout-direction coordinates; mirror them once into
        // physical left/right so unequal fold sides stay anchored.
        let leftX: CGFloat
        let leftWidth = CGFloat(direction == .rightToLeft ? regions.trailingWidth : regions.leadingWidth)
        let rightX: CGFloat
        let rightWidth = CGFloat(direction == .rightToLeft ? regions.leadingWidth : regions.trailingWidth)
        if direction == .rightToLeft {
            leftX = resolvedWidth - CGFloat(regions.trailingStart + regions.trailingWidth)
            rightX = resolvedWidth - CGFloat(regions.leadingStart + regions.leadingWidth)
        } else {
            leftX = CGFloat(regions.leadingStart)
            rightX = CGFloat(regions.trailingStart)
        }
        return Metrics(leftX: leftX, leftWidth: leftWidth,
                       rightX: rightX, rightWidth: rightWidth,
                       fullX: fullX, fullWidth: fullWidth, columns: 2)
    }

    private func placements(for subviews: Subviews, width: CGFloat) -> ([Placement], CGFloat) {
        let layout = metrics(for: width)
        // Column heights track physical left/right so unequal fold sides stay anchored.
        var leftY: CGFloat = 0
        var rightY: CGFloat = 0
        var result: [Placement] = []
        result.reserveCapacity(subviews.count)
        for subview in subviews {
            let requested = subview[DashboardReflowColumnKey.self]
            let column: Int? = layout.columns == 2 ? requested.map { $0 == 1 ? 1 : 0 } : nil
            if let column {
                let side = direction == .rightToLeft ? 1 - column : column
                let childWidth = side == 0 ? layout.leftWidth : layout.rightWidth
                let x = side == 0 ? layout.leftX : layout.rightX
                let y = side == 0 ? leftY : rightY
                let height = subview.sizeThatFits(ProposedViewSize(width: childWidth, height: nil)).height
                result.append(Placement(x: x, y: y, width: childWidth))
                if side == 0 {
                    leftY = y + height + gap
                } else {
                    rightY = y + height + gap
                }
            } else {
                let y = max(leftY, rightY)
                let childWidth = layout.fullWidth
                let height = subview.sizeThatFits(ProposedViewSize(width: childWidth, height: nil)).height
                result.append(Placement(x: layout.fullX, y: y, width: childWidth))
                let nextY = y + height + gap
                leftY = nextY
                rightY = nextY
            }
        }
        let contentHeight = max(0, max(leftY, rightY) - gap)
        return (result, contentHeight)
    }

    private func cachedPlacements(for subviews: Subviews, width: CGFloat, cache: inout Cache) -> ([Placement], CGFloat) {
        let resolvedWidth = max(0, width)
        let key = CacheKey(
            width: resolvedWidth,
            spacing: gap,
            minimumCardWidth: minimumCardWidth,
            fold: fold,
            direction: direction,
            subviewCount: subviews.count
        )
        if cache.key == key {
            return (cache.placements, cache.contentHeight)
        }
        let (items, height) = placements(for: subviews, width: resolvedWidth)
        cache.key = key
        cache.placements = items
        cache.contentHeight = height
        return (items, height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width: CGFloat
        if let proposed = proposal.width {
            width = max(0, proposed)
        } else {
            var widest: CGFloat = 0
            for subview in subviews {
                let candidate = subview.sizeThatFits(.unspecified).width
                if candidate > widest { widest = candidate }
            }
            width = widest
        }
        let (_, height) = cachedPlacements(for: subviews, width: width, cache: &cache)
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let (items, _) = cachedPlacements(for: subviews, width: bounds.width, cache: &cache)
        for (index, item) in items.enumerated() where index < subviews.count {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + item.y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: item.width, height: nil)
            )
        }
    }
}

private struct DashboardVisualDensityKey: EnvironmentKey {
    static let defaultValue = DashboardConfiguration.VisualDensity.standard
}
extension EnvironmentValues {
    var dashboardVisualDensity: DashboardConfiguration.VisualDensity {
        get { self[DashboardVisualDensityKey.self] }
        set { self[DashboardVisualDensityKey.self] = newValue }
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
    @Environment(\.dashboardVisualDensity) private var visualDensity
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content
    @State private var fold = DashboardFoldMetrics()

    private var minimumCardWidth: CGFloat {
        CGFloat(DashboardPresentationRules.touchMinimumCardWidth(for: visualDensity))
    }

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
