import XCTest
@testable import DashboardCore

final class DashboardPresentationRulesTests: XCTestCase {
    func testTVViewportMakesDensityMeaningfulWithoutOverridingSavedColumns() {
        // 1920 logical points after native TV safe areas and dashboard page insets.
        let available = 1632.0
        XCTAssertEqual(DashboardPresentationRules(density: .compact).columnCount(availableWidth: available, requestedColumns: 4), 4)
        XCTAssertEqual(DashboardPresentationRules(density: .standard).columnCount(availableWidth: available, requestedColumns: 4), 3)
        XCTAssertEqual(DashboardPresentationRules(density: .detailed).columnCount(availableWidth: available, requestedColumns: 4), 2)
        for density in DashboardConfiguration.Density.allCases {
            XCTAssertEqual(DashboardPresentationRules(density: density).columnCount(availableWidth: available, requestedColumns: 2), 2)
        }
    }

    func testIntercolumnSpacingIsIncludedAtEachThreshold() {
        for density in DashboardConfiguration.Density.allCases {
            let rules = DashboardPresentationRules(density: density)
            for count in 2...4 {
                let threshold = Double(count) * rules.minimumCardWidth + Double(count - 1) * rules.gridSpacing
                XCTAssertEqual(rules.columnCount(availableWidth: threshold, requestedColumns: count), count)
                XCTAssertEqual(rules.columnCount(availableWidth: threshold - 0.5, requestedColumns: count), count - 1)
            }
        }
    }

    func testMinimumCardWidthOverrideGivesDesktopAndTouchMultipleColumns() {
        let rules = DashboardPresentationRules(density: .standard)
        // A 1080-point Mac content area fits two 10-foot columns but three 320-point ones.
        XCTAssertEqual(rules.columnCount(availableWidth: 1080, requestedColumns: 4), 2)
        XCTAssertEqual(rules.columnCount(availableWidth: 1080, requestedColumns: 4, minimumCardWidth: 320), 3)
        let threshold = 2 * 320 + rules.gridSpacing
        XCTAssertEqual(rules.columnCount(availableWidth: threshold, requestedColumns: 4, minimumCardWidth: 320), 2)
        XCTAssertEqual(rules.columnCount(availableWidth: threshold - 0.5, requestedColumns: 4, minimumCardWidth: 320), 1)
        XCTAssertEqual(rules.columnCount(availableWidth: 4000, requestedColumns: 4, isAccessibilitySize: true, minimumCardWidth: 320), 1)
    }

    func testNarrowAccessibilityAndUnmeasuredViewportsRemainUsable() {
        for density in DashboardConfiguration.Density.allCases {
            let rules = DashboardPresentationRules(density: density)
            for width in [0, -1, 200, Double.nan, Double.infinity, -Double.infinity] {
                XCTAssertEqual(rules.columnCount(availableWidth: width, requestedColumns: 4), 1)
            }
            XCTAssertEqual(rules.columnCount(availableWidth: 4000, requestedColumns: 4, isAccessibilitySize: true), 1)
            XCTAssertEqual(rules.columnCount(availableWidth: 4000, requestedColumns: Int.min), 1)
            XCTAssertEqual(rules.columnCount(availableWidth: 4000, requestedColumns: Int.max), 4)
        }
    }

    func testMixedWidgetSizesPackWithoutOverlapOrReordering() {
        let result = WidgetGridPlacement.place(sizes: [.large, .small, .medium, .small], columns: 4)
        XCTAssertEqual(result.map(\.row), [0, 0, 1, 2])
        XCTAssertEqual(result.map(\.column), [0, 2, 2, 0])
        var occupied = Set<String>()
        for placement in result {
            for row in placement.row..<(placement.row + placement.span.rows) {
                for column in placement.column..<(placement.column + placement.span.columns) {
                    XCTAssertTrue(occupied.insert("\(row):\(column)").inserted)
                }
            }
        }
    }

    func testWidgetShapesAdaptToOneColumnWithoutLosingItems() {
        let result = WidgetGridPlacement.place(sizes: [.small, .medium, .large], columns: 1)
        XCTAssertEqual(result.map(\.row), [0, 1, 2])
        XCTAssertEqual(result.map(\.column), [0, 0, 0])
        XCTAssertTrue(result.allSatisfy { $0.span.columns == 1 && $0.span.rows == 1 })
        XCTAssertTrue(WidgetGridPlacement.place(sizes: [], columns: 4).isEmpty)
        XCTAssertEqual(WidgetSize.large.span(inColumns: 4), WidgetGridSpan(columns: 2, rows: 2))
        XCTAssertEqual(WidgetSize.medium.span(inColumns: 4), WidgetGridSpan(columns: 2, rows: 1))
    }

    func testPackingDoesNotBackfillEarlierHoles() {
        let result = WidgetGridPlacement.place(sizes: [.small, .medium, .small], columns: 2)
        XCTAssertEqual(result.map(\.row), [0, 1, 2])
        XCTAssertEqual(result.map(\.column), [0, 0, 0])
    }

    func testBoundedHeaderRulesMatchBetweenLoadingAndSummaryCards() {
        let compact = DashboardPresentationRules(density: .compact, visualDensity: .standard)
        XCTAssertEqual(compact.boundedCardPadding(for: .small), 14)
        XCTAssertEqual(compact.boundedCardPadding(for: .medium), 16)
        XCTAssertEqual(compact.boundedContentSpacing(for: .small), 4)
        XCTAssertEqual(compact.boundedTitleLineLimit(for: .small), 1)
        XCTAssertEqual(compact.boundedContentSpacing(for: .medium), 8)
        XCTAssertEqual(compact.boundedTitleLineLimit(for: .medium), 2)

        let detailed = DashboardPresentationRules(density: .detailed, visualDensity: .comfortable)
        XCTAssertEqual(detailed.boundedCardPadding(for: .small), 14)
        XCTAssertEqual(detailed.boundedCardPadding(for: .large), 18)
        XCTAssertEqual(detailed.boundedContentSpacing(for: .large, expanded: true), 12)
        XCTAssertEqual(detailed.boundedContentSpacing(for: .large, expanded: false), 4)
        XCTAssertEqual(detailed.boundedTitleLineLimit(for: .large, expanded: false), 1)
    }
}
