/// Horizontal size class used by the adaptive layout rules. Mirrors SwiftUI's
/// horizontal size class without importing SwiftUI so layout choices stay
/// testable without a view hierarchy.
public enum DashboardDisplayClass: String, Codable, Hashable, Sendable {
    case compact, regular
}

/// A fold or reserved division in the laid-out view's local coordinate space.
/// Pass the frame reported by `GeometryProxy.reservedRegions(kind: .division,
/// options: .includeInactive)` converted into the same content coordinates as
/// the width supplied to the layout rules. Coordinates are layout-direction
/// relative, matching SwiftUI's default mirrored reserved-region geometry.
public struct DashboardDivisionGeometry: Equatable, Sendable {
    public var minX: Double
    public var maxX: Double
    public var minY: Double
    public var maxY: Double
    public var isActive: Bool
    public var leadingMargin: Double
    public var trailingMargin: Double

    public init(minX: Double, maxX: Double, minY: Double = 0, maxY: Double = 0,
                isActive: Bool = true, leadingMargin: Double = 0, trailingMargin: Double = 0) {
        self.minX = minX
        self.maxX = maxX
        self.minY = minY
        self.maxY = maxY
        self.isActive = isActive
        self.leadingMargin = leadingMargin
        self.trailingMargin = trailingMargin
    }

    public var width: Double { max(0, maxX - minX) }
    public var height: Double { max(0, maxY - minY) }

    /// Only vertical divisions split a column layout; a horizontal fold through
    /// scrolling content needs no displacement.
    public var isVertical: Bool { height > width }

    /// A division can anchor columns only when it has a non-zero vertical frame.
    /// Inactive divisions with a real frame keep their position so columns do not
    /// jump while folding; zero-sized inactive frames fall back to an even split.
    public var hasUsableFrame: Bool { isVertical && width > 0 && height > 0 }
}

/// Resolved column geometry for one dashboard viewport in layout-direction
/// coordinates. `leadingStart` and `trailingStart` are measured from the leading
/// edge; right-to-left callers mirror them once. A single column reports
/// `columnCount == 1`, covers `leadingWidth`, and leaves `trailingWidth` and
/// `gutter` at zero.
public struct DashboardColumnRegions: Equatable, Sendable {
    public let columnCount: Int
    public let leadingStart: Double
    public let leadingWidth: Double
    public let trailingStart: Double
    public let trailingWidth: Double
    public let contentStart: Double
    public let contentWidth: Double
    public let gutter: Double
    public let anchorsToDivision: Bool

    public init(columnCount: Int, leadingStart: Double, leadingWidth: Double,
                trailingStart: Double, trailingWidth: Double, contentStart: Double,
                contentWidth: Double, gutter: Double, anchorsToDivision: Bool) {
        self.columnCount = columnCount
        self.leadingStart = leadingStart
        self.leadingWidth = leadingWidth
        self.trailingStart = trailingStart
        self.trailingWidth = trailingWidth
        self.contentStart = contentStart
        self.contentWidth = contentWidth
        self.gutter = gutter
        self.anchorsToDivision = anchorsToDivision
    }
}

private func dashboardClamped(_ value: Double, lower: Double, upper: Double) -> Double {
    guard value.isFinite else { return max(0, lower) }
    let low = max(0, lower)
    let high = max(low, upper)
    return min(max(value, low), high)
}

/// Shared measurements in logical points, independent of SwiftUI and provider schemas.
/// The caller subtracts page insets before supplying availableWidth.
public struct DashboardPresentationRules: Equatable, Sendable {
    /// Extra clearance added around an active fold so cards never touch the hinge.
    public static let activeFoldPadding: Double = 12

    public private(set) var minimumCardWidth: Double
    public private(set) var cardPadding: Double
    public private(set) var contentSpacing: Double
    public private(set) var gridSpacing: Double

    public init(density: DashboardConfiguration.Density, visualDensity: DashboardConfiguration.VisualDensity = .standard) {
        switch density {
        case .compact:
            minimumCardWidth = 380
            cardPadding = 16
            contentSpacing = 8
            gridSpacing = 16
        case .standard:
            minimumCardWidth = 520
            cardPadding = 24
            contentSpacing = 12
            gridSpacing = 24
        case .detailed:
            minimumCardWidth = 640
            cardPadding = 32
            contentSpacing = 16
            gridSpacing = 24
        }
        switch visualDensity {
        case .compact:
            minimumCardWidth = max(320, minimumCardWidth - 60)
            cardPadding = max(12, cardPadding - 4)
            contentSpacing = max(6, contentSpacing - 2)
            gridSpacing = 16
        case .standard: break
        case .comfortable:
            minimumCardWidth += 40
            cardPadding += 4
            contentSpacing += 4
            gridSpacing = 28
        }
    }

    /// Minimum card width used on desktop and touch layouts, independent of the
    /// 10-foot tvOS default. Visual density adjusts the readable minimum.
    public static func touchMinimumCardWidth(for visualDensity: DashboardConfiguration.VisualDensity) -> Double {
        switch visualDensity {
        case .compact: 280
        case .standard: 320
        case .comfortable: 380
        }
    }

    /// Compact iPhone widths and accessibility Dynamic Type sizes stay in a
    /// single scrollable column; regular widths reflow cards into two columns.
    public static func prefersTwoColumnReflow(displayClass: DashboardDisplayClass = .regular,
                                              isAccessibilitySize: Bool = false) -> Bool {
        displayClass == .regular && !isAccessibilitySize
    }

    /// Saved columns remain a ceiling, never an instruction to shrink past the
    /// readable minimum. Compact displays, accessibility sizes and narrow
    /// viewports stay in one scrollable column. `minimumCardWidth` overrides the
    /// 10-foot default for desktop and touch layouts. A vertical division prefers
    /// an even column count so no column straddles a fold.
    public func columnCount(availableWidth: Double, requestedColumns: Int,
                            isAccessibilitySize: Bool = false, minimumCardWidth: Double? = nil,
                            displayClass: DashboardDisplayClass = .regular,
                            division: DashboardDivisionGeometry? = nil) -> Int {
        guard !isAccessibilitySize, displayClass != .compact,
              availableWidth.isFinite, availableWidth > 0 else { return 1 }
        let minimumCardWidth = minimumCardWidth ?? self.minimumCardWidth
        guard minimumCardWidth.isFinite, minimumCardWidth > 0 else { return 1 }
        let ceiling = min(4, max(1, requestedColumns))
        if division?.isVertical == true, ceiling >= 2 {
            var count = ceiling - (ceiling % 2)
            while count >= 2 {
                let required = Double(count) * minimumCardWidth + Double(count - 1) * gridSpacing
                if availableWidth >= required { return count }
                count -= 2
            }
            return 1
        }
        for count in stride(from: ceiling, through: 1, by: -1) {
            let required = Double(count) * minimumCardWidth + Double(count - 1) * gridSpacing
            if availableWidth >= required { return count }
        }
        return 1
    }

    /// Resolves one- or two-column reflow geometry around an optional vertical
    /// fold. `spacing` overrides `gridSpacing` when a caller supplies a runtime
    /// spacing (for example 16 in a gallery or 28 for comfortable density).
    /// Active folds widen the gutter to cover the division and respect
    /// asymmetric margins on each side; inactive divisions with a real frame keep
    /// their anchor while zero-sized or horizontal divisions fall back to an even
    /// split. Narrow content and non-finite widths stay single-column.
    public func reflowRegions(width: Double, minimumCardWidth: Double? = nil,
                              spacing: Double? = nil,
                              division: DashboardDivisionGeometry? = nil) -> DashboardColumnRegions {
        let resolvedWidth = width.isFinite ? max(0, width) : 0
        let rawSpacing = spacing ?? gridSpacing
        let gap = rawSpacing.isFinite ? max(0, rawSpacing) : 0
        let rawMinimum = minimumCardWidth ?? self.minimumCardWidth
        let minimum = rawMinimum.isFinite ? max(0, rawMinimum) : 0
        let vertical = division?.hasUsableFrame == true ? division : nil
        let isActive = vertical?.isActive == true
        let leadingMargin = isActive ? dashboardClamped(vertical?.leadingMargin ?? 0, lower: 0, upper: resolvedWidth / 2) : 0
        let trailingMargin = isActive ? dashboardClamped(vertical?.trailingMargin ?? 0, lower: 0, upper: resolvedWidth / 2) : 0
        let contentStart = leadingMargin
        let contentWidth = max(0, resolvedWidth - leadingMargin - trailingMargin)
        let single = DashboardColumnRegions(columnCount: 1, leadingStart: contentStart,
            leadingWidth: contentWidth, trailingStart: contentStart, trailingWidth: 0,
            contentStart: contentStart, contentWidth: contentWidth, gutter: 0, anchorsToDivision: false)
        if let vertical {
            let activeGutter = max(gap, vertical.width + Self.activeFoldPadding)
            let gutter = isActive ? activeGutter : gap
            let midX = dashboardClamped((vertical.minX + vertical.maxX) / 2,
                                        lower: leadingMargin, upper: resolvedWidth - trailingMargin)
            let leadingEnd = dashboardClamped(midX - gutter / 2,
                                              lower: leadingMargin, upper: resolvedWidth - trailingMargin)
            let trailingStart = dashboardClamped(midX + gutter / 2,
                                                 lower: leadingMargin, upper: resolvedWidth - trailingMargin)
            let leadingWidth = max(0, leadingEnd - leadingMargin)
            let trailingWidth = max(0, resolvedWidth - trailingMargin - trailingStart)
            if leadingWidth > 0, trailingWidth > 0, leadingWidth >= minimum, trailingWidth >= minimum {
                return DashboardColumnRegions(columnCount: 2, leadingStart: leadingMargin,
                    leadingWidth: leadingWidth, trailingStart: trailingStart, trailingWidth: trailingWidth,
                    contentStart: contentStart, contentWidth: contentWidth,
                    gutter: max(0, trailingStart - leadingEnd), anchorsToDivision: true)
            }
            return single
        }
        guard minimum > 0, contentWidth >= 2 * minimum + gap else { return single }
        let leadingWidth = (contentWidth - gap) / 2
        let trailingStart = contentStart + leadingWidth + gap
        let trailingWidth = max(0, contentWidth - gap - leadingWidth)
        return DashboardColumnRegions(columnCount: 2, leadingStart: contentStart,
            leadingWidth: leadingWidth, trailingStart: trailingStart, trailingWidth: trailingWidth,
            contentStart: contentStart, contentWidth: contentWidth, gutter: gap, anchorsToDivision: false)
    }

    /// Inset used by fixed-size summary cards and their loading placeholders.
    public func boundedCardPadding(for widgetSize: WidgetSize) -> Double {
        min(cardPadding, widgetSize == .small ? 14 : 18)
    }

    /// Vertical stack spacing used by fixed-size summary cards and their loading placeholders.
    public func boundedContentSpacing(for widgetSize: WidgetSize, expanded: Bool = true) -> Double {
        (!expanded || widgetSize == .small) ? 4 : min(contentSpacing, 12)
    }

    /// Title line limit used by fixed-size summary cards and their loading placeholders.
    public func boundedTitleLineLimit(for widgetSize: WidgetSize, expanded: Bool = true) -> Int {
        (!expanded || widgetSize == .small) ? 1 : 2
    }
}

/// In-app widget geometry, independent of information density.
public enum WidgetSize: String, Codable, CaseIterable, Hashable, Sendable {
    case small, medium, large

    public func span(inColumns columns: Int) -> WidgetGridSpan {
        let wide = min(2, max(1, columns))
        switch self {
        case .small: return .init(columns: 1, rows: 1)
        case .medium: return .init(columns: wide, rows: 1)
        case .large: return .init(columns: wide, rows: wide)
        }
    }
}

public struct WidgetGridSpan: Equatable, Sendable {
    public let columns: Int
    public let rows: Int
}

public struct WidgetGridPlacement: Equatable, Sendable {
    public let row: Int
    public let column: Int
    public let span: WidgetGridSpan

    /// Result indices match input indices. Search only forward so later widgets
    /// never backfill above earlier widgets and alter the visible reading order.
    public static func place(sizes: [WidgetSize], columns requestedColumns: Int) -> [Self] {
        let columns = min(4, max(1, requestedColumns))
        // Columns are clamped to 1...4, so each row's occupancy fits in 4 bits.
        var rowMasks: [UInt8] = []
        rowMasks.reserveCapacity(sizes.count)
        var cursor = 0
        var placements: [Self] = []
        placements.reserveCapacity(sizes.count)
        for size in sizes {
            let span = size.span(inColumns: columns)
            while true {
                let row = cursor / columns
                let column = cursor % columns
                if column + span.columns <= columns {
                    let spanMask = UInt8(((1 << span.columns) - 1) << column)
                    let endRow = row + span.rows
                    var fits = true
                    for r in row..<endRow where r < rowMasks.count {
                        if (rowMasks[r] & spanMask) != 0 {
                            fits = false
                            break
                        }
                    }
                    if fits {
                        if rowMasks.count < endRow {
                            rowMasks.append(contentsOf: repeatElement(0, count: endRow - rowMasks.count))
                        }
                        for r in row..<endRow {
                            rowMasks[r] |= spanMask
                        }
                        cursor += span.columns
                        placements.append(Self(row: row, column: column, span: span))
                        break
                    }
                }
                cursor += 1
            }
        }
        return placements
    }
}
