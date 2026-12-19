/// Shared measurements in logical points, independent of SwiftUI and provider schemas.
/// The caller subtracts page insets before supplying availableWidth.
public struct DashboardPresentationRules: Equatable, Sendable {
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

    /// Saved columns remain a ceiling, never an instruction to shrink past the
    /// readable minimum. A narrow viewport still gets one scrollable column.
    /// `minimumCardWidth` overrides the 10-foot default for desktop and touch layouts.
    public func columnCount(availableWidth: Double, requestedColumns: Int,
                            isAccessibilitySize: Bool = false, minimumCardWidth: Double? = nil) -> Int {
        guard !isAccessibilitySize, availableWidth.isFinite, availableWidth > 0 else { return 1 }
        let minimumCardWidth = minimumCardWidth ?? self.minimumCardWidth
        let ceiling = min(4, max(1, requestedColumns))
        for count in stride(from: ceiling, through: 1, by: -1) {
            let required = Double(count) * minimumCardWidth + Double(count - 1) * gridSpacing
            if availableWidth >= required { return count }
        }
        return 1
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
        struct Cell: Hashable { let row: Int; let column: Int }
        var occupied = Set<Cell>()
        var cursor = 0
        return sizes.map { size in
            let span = size.span(inColumns: columns)
            while true {
                let row = cursor / columns
                let column = cursor % columns
                if column + span.columns <= columns {
                    let cells = (row..<(row + span.rows)).flatMap { r in
                        (column..<(column + span.columns)).map { Cell(row: r, column: $0) }
                    }
                    if cells.allSatisfy({ !occupied.contains($0) }) {
                        occupied.formUnion(cells)
                        cursor += span.columns
                        return Self(row: row, column: column, span: span)
                    }
                }
                cursor += 1
            }
        }
    }
}
