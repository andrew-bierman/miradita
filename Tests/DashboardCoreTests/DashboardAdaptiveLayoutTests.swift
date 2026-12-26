import XCTest
@testable import DashboardCore

final class DashboardAdaptiveLayoutTests: XCTestCase {
    private let touchMinimum = 320.0

    func testCompactIPhoneWidthsStaySingleColumnForEveryDensity() {
        let compactWidths = [280.0, 335.0, 350.0, 390.0, 430.0]
        for density in DashboardConfiguration.Density.allCases {
            let rules = DashboardPresentationRules(density: density)
            for width in compactWidths {
                XCTAssertEqual(rules.columnCount(availableWidth: width, requestedColumns: 4,
                                                 minimumCardWidth: touchMinimum), 1,
                               "\(density) at \(width)pt should stay single-column")
                XCTAssertEqual(rules.columnCount(availableWidth: width, requestedColumns: 4,
                                                 minimumCardWidth: touchMinimum,
                                                 displayClass: .compact), 1)
            }
        }
        // A compact horizontal size class is single-column regardless of a wide
        // proposal, matching the single-column reflow grid on compact iPhone.
        for density in DashboardConfiguration.Density.allCases {
            let rules = DashboardPresentationRules(density: density)
            XCTAssertEqual(rules.columnCount(availableWidth: 1200, requestedColumns: 4,
                                             minimumCardWidth: touchMinimum,
                                             displayClass: .compact), 1)
        }
        XCTAssertFalse(DashboardPresentationRules.prefersTwoColumnReflow(displayClass: .compact))
        XCTAssertFalse(DashboardPresentationRules.prefersTwoColumnReflow(displayClass: .regular,
                                                                        isAccessibilitySize: true))
        XCTAssertTrue(DashboardPresentationRules.prefersTwoColumnReflow(displayClass: .regular))

        let compactRegions = DashboardPresentationRules(density: .compact, visualDensity: .compact)
            .reflowRegions(width: 350, minimumCardWidth: 280)
        XCTAssertEqual(compactRegions.columnCount, 1)
        XCTAssertEqual(compactRegions.leadingStart, 0)
        XCTAssertEqual(compactRegions.leadingWidth, 350)
        XCTAssertEqual(compactRegions.trailingWidth, 0)
        XCTAssertEqual(compactRegions.gutter, 0)
        XCTAssertFalse(compactRegions.anchorsToDivision)
    }

    func testRegularAndLargeDisplaysGrowColumnsWithinRequestedCeiling() {
        let standard = DashboardPresentationRules(density: .standard)
        // iPhone Duo inner display / iPad portrait content width.
        XCTAssertEqual(standard.columnCount(availableWidth: 844, requestedColumns: 2,
                                            minimumCardWidth: touchMinimum), 2)
        XCTAssertEqual(standard.columnCount(availableWidth: 844, requestedColumns: 4,
                                            minimumCardWidth: touchMinimum), 2)
        // iPad landscape: three touch columns fit, four do not.
        XCTAssertEqual(standard.columnCount(availableWidth: 1180, requestedColumns: 4,
                                            minimumCardWidth: touchMinimum), 3)
        // Large desktop / maximised window: saved column ceiling still applies.
        XCTAssertEqual(standard.columnCount(availableWidth: 1920, requestedColumns: 4,
                                            minimumCardWidth: touchMinimum), 4)
        XCTAssertEqual(standard.columnCount(availableWidth: 1920, requestedColumns: 2,
                                            minimumCardWidth: touchMinimum), 2)
        // Comfortable visual density raises the readable minimum on regular width.
        let comfortable = DashboardPresentationRules(density: .standard, visualDensity: .comfortable)
        XCTAssertEqual(comfortable.columnCount(availableWidth: 844, requestedColumns: 4,
                                               minimumCardWidth: 380), 2)
        XCTAssertEqual(comfortable.columnCount(availableWidth: 760, requestedColumns: 4,
                                               minimumCardWidth: 380), 1)
        // Touch minimums mirror the editor/runtime mapping per visual density.
        XCTAssertEqual(DashboardPresentationRules.touchMinimumCardWidth(for: .compact), 280)
        XCTAssertEqual(DashboardPresentationRules.touchMinimumCardWidth(for: .standard), 320)
        XCTAssertEqual(DashboardPresentationRules.touchMinimumCardWidth(for: .comfortable), 380)
        // Accessibility Dynamic Type stays single-column even on large displays.
        XCTAssertEqual(standard.columnCount(availableWidth: 1920, requestedColumns: 4,
                                            isAccessibilitySize: true, minimumCardWidth: touchMinimum), 1)
    }

    func testReflowRegionsSplitEvenlyWithoutUsableVerticalDivision() {
        let rules = DashboardPresentationRules(density: .standard)
        let even = rules.reflowRegions(width: 844, minimumCardWidth: touchMinimum)
        XCTAssertEqual(even.columnCount, 2)
        XCTAssertEqual(even.leadingStart, 0)
        XCTAssertEqual(even.leadingWidth, 410)
        XCTAssertEqual(even.trailingStart, 434)
        XCTAssertEqual(even.trailingWidth, 410)
        XCTAssertEqual(even.contentStart, 0)
        XCTAssertEqual(even.contentWidth, 844)
        XCTAssertEqual(even.gutter, 24)
        XCTAssertFalse(even.anchorsToDivision)

        // A horizontal fold through scrolling cards needs no column displacement.
        let horizontal = DashboardDivisionGeometry(minX: 0, maxX: 844, minY: 400, maxY: 448, isActive: true)
        XCTAssertFalse(horizontal.isVertical)
        XCTAssertFalse(horizontal.hasUsableFrame)
        XCTAssertEqual(rules.reflowRegions(width: 844, minimumCardWidth: touchMinimum,
                                           division: horizontal), even)

        // Narrow regular width below two readable columns collapses to one.
        let narrow = rules.reflowRegions(width: 600, minimumCardWidth: touchMinimum)
        XCTAssertEqual(narrow.columnCount, 1)
        XCTAssertEqual(narrow.leadingWidth, 600)
        XCTAssertEqual(narrow.trailingWidth, 0)
        XCTAssertEqual(narrow.gutter, 0)
        XCTAssertFalse(narrow.anchorsToDivision)

        // Exactly two readable columns plus the gutter is the breakpoint.
        let threshold = rules.reflowRegions(width: 664, minimumCardWidth: touchMinimum)
        XCTAssertEqual(threshold.columnCount, 2)
        XCTAssertEqual(threshold.leadingWidth, 320)
        XCTAssertEqual(threshold.trailingStart, 344)
        XCTAssertEqual(threshold.trailingWidth, 320)
        XCTAssertEqual(rules.reflowRegions(width: 663.5, minimumCardWidth: touchMinimum).columnCount, 1)

        // Compact visual density uses its narrower spacing and minimum.
        let compact = DashboardPresentationRules(density: .compact, visualDensity: .compact)
            .reflowRegions(width: 600, minimumCardWidth: 280)
        XCTAssertEqual(compact.columnCount, 2)
        XCTAssertEqual(compact.gutter, 16)
        XCTAssertEqual(compact.leadingWidth, 292)
        XCTAssertEqual(compact.trailingWidth, 292)
    }

    func testActiveFoldWidensGutterAndRespectsAsymmetricMargins() {
        let rules = DashboardPresentationRules(density: .standard)
        let division = DashboardDivisionGeometry(minX: 430, maxX: 454, minY: 0, maxY: 884,
                                                 isActive: true, leadingMargin: 12, trailingMargin: 36)
        XCTAssertTrue(division.isVertical)
        XCTAssertTrue(division.hasUsableFrame)
        let regions = rules.reflowRegions(width: 884, minimumCardWidth: touchMinimum, division: division)
        XCTAssertEqual(regions.columnCount, 2)
        XCTAssertTrue(regions.anchorsToDivision)
        XCTAssertEqual(regions.leadingStart, 12)
        XCTAssertEqual(regions.leadingWidth, 412)
        XCTAssertEqual(regions.trailingStart, 460)
        XCTAssertEqual(regions.trailingWidth, 388)
        XCTAssertEqual(regions.contentStart, 12)
        XCTAssertEqual(regions.contentWidth, 836)
        // The active gutter covers the 24pt fold plus 12pt clearance.
        XCTAssertEqual(regions.gutter, 36)
        // Cards stay clear of the fold frame on both sides.
        XCTAssertLessThanOrEqual(regions.leadingStart + regions.leadingWidth, division.minX)
        XCTAssertGreaterThanOrEqual(regions.trailingStart, division.maxX)
        // Asymmetric margins are preserved, never averaged to equal insets.
        XCTAssertNotEqual(regions.leadingWidth, regions.trailingWidth)

        // If one side cannot hold a readable column, fall back to one column
        // inside the active margins instead of squeezing cards beside the fold.
        let narrowSide = DashboardDivisionGeometry(minX: 442, maxX: 466, minY: 0, maxY: 884,
                                                   isActive: true, leadingMargin: 300, trailingMargin: 12)
        let single = rules.reflowRegions(width: 884, minimumCardWidth: touchMinimum, division: narrowSide)
        XCTAssertEqual(single.columnCount, 1)
        XCTAssertFalse(single.anchorsToDivision)
        XCTAssertEqual(single.leadingStart, 300)
        XCTAssertEqual(single.leadingWidth, 572)
        XCTAssertEqual(single.contentStart, 300)
        XCTAssertEqual(single.contentWidth, 572)
        XCTAssertEqual(single.trailingWidth, 0)
        XCTAssertEqual(single.gutter, 0)
    }

    func testInactiveFoldKeepsAnchorWhileZeroSizedOrHorizontalFramesFallBack() {
        let rules = DashboardPresentationRules(density: .standard)
        // Inactive division with a real frame keeps columns anchored and only
        // widens the gutter while the fold is active.
        let inactive = DashboardDivisionGeometry(minX: 400, maxX: 424, minY: 0, maxY: 884,
                                                 isActive: false, leadingMargin: 12, trailingMargin: 36)
        let anchored = rules.reflowRegions(width: 884, minimumCardWidth: touchMinimum, division: inactive)
        XCTAssertEqual(anchored.columnCount, 2)
        XCTAssertTrue(anchored.anchorsToDivision)
        XCTAssertEqual(anchored.leadingStart, 0)
        XCTAssertEqual(anchored.leadingWidth, 400)
        XCTAssertEqual(anchored.trailingStart, 424)
        XCTAssertEqual(anchored.trailingWidth, 460)
        XCTAssertEqual(anchored.gutter, 24)
        XCTAssertEqual(anchored.contentStart, 0)
        XCTAssertEqual(anchored.contentWidth, 884)

        // Zero-sized inactive frames and active frames without width fall back
        // to an even split rather than anchoring at an unknown origin.
        for degenerate in [
            DashboardDivisionGeometry(minX: 100, maxX: 100, minY: 0, maxY: 0, isActive: false),
            DashboardDivisionGeometry(minX: 100, maxX: 124, minY: 0, maxY: 0, isActive: false),
            DashboardDivisionGeometry(minX: 100, maxX: 100, minY: 0, maxY: 884, isActive: true)
        ] {
            XCTAssertFalse(degenerate.hasUsableFrame)
            let regions = rules.reflowRegions(width: 884, minimumCardWidth: touchMinimum, division: degenerate)
            XCTAssertEqual(regions.columnCount, 2)
            XCTAssertFalse(regions.anchorsToDivision)
            XCTAssertEqual(regions.leadingWidth, 430)
            XCTAssertEqual(regions.trailingStart, 454)
            XCTAssertEqual(regions.trailingWidth, 430)
            XCTAssertEqual(regions.gutter, 24)
        }

        // A non-finite or unmeasured width stays safe and single-column.
        let unmeasured = [Double.nan, Double.infinity, -Double.infinity, -10]
        for width in unmeasured {
            let regions = rules.reflowRegions(width: width, minimumCardWidth: touchMinimum)
            XCTAssertEqual(regions.columnCount, 1)
            XCTAssertEqual(regions.leadingWidth, 0)
            XCTAssertEqual(regions.trailingWidth, 0)
            XCTAssertEqual(regions.gutter, 0)
        }
    }

    func testVerticalDivisionPrefersEvenColumnCounts() {
        let standard = DashboardPresentationRules(density: .standard)
        let vertical = DashboardDivisionGeometry(minX: 578, maxX: 602, minY: 0, maxY: 1180, isActive: true)
        XCTAssertTrue(vertical.isVertical)
        // Requested three columns become two around a fold when two fit.
        XCTAssertEqual(standard.columnCount(availableWidth: 1920, requestedColumns: 3,
                                            minimumCardWidth: touchMinimum), 3)
        XCTAssertEqual(standard.columnCount(availableWidth: 1920, requestedColumns: 3,
                                            minimumCardWidth: touchMinimum, division: vertical), 2)
        // Four columns still fit on a large display with a division.
        XCTAssertEqual(standard.columnCount(availableWidth: 1352, requestedColumns: 4,
                                            minimumCardWidth: touchMinimum, division: vertical), 4)
        // 1180pt fits two even columns but not four; never returns three.
        XCTAssertEqual(standard.columnCount(availableWidth: 1180, requestedColumns: 4,
                                            minimumCardWidth: touchMinimum, division: vertical), 2)
        // A single requested column or compact/accessibility context stays one.
        XCTAssertEqual(standard.columnCount(availableWidth: 1920, requestedColumns: 1,
                                            minimumCardWidth: touchMinimum, division: vertical), 1)
        XCTAssertEqual(standard.columnCount(availableWidth: 1920, requestedColumns: 4,
                                            minimumCardWidth: touchMinimum, displayClass: .compact,
                                            division: vertical), 1)
        XCTAssertEqual(standard.columnCount(availableWidth: 1920, requestedColumns: 4,
                                            isAccessibilitySize: true, minimumCardWidth: touchMinimum,
                                            division: vertical), 1)
        // A horizontal division does not force even grid columns.
        let horizontal = DashboardDivisionGeometry(minX: 0, maxX: 1180, minY: 560, maxY: 608, isActive: true)
        XCTAssertEqual(standard.columnCount(availableWidth: 1180, requestedColumns: 3,
                                            minimumCardWidth: touchMinimum, division: horizontal), 3)
    }

    func testReflowRegionsHonorsRuntimeSpacingOverride() {
        let standard = DashboardPresentationRules(density: .standard)
        // Runtime spacing (16 in the gallery) narrows the gutter and threshold
        // even though the rules' own grid spacing is 24.
        let tight = standard.reflowRegions(width: 600, minimumCardWidth: 280, spacing: 16)
        XCTAssertEqual(tight.columnCount, 2)
        XCTAssertEqual(tight.leadingWidth, 292)
        XCTAssertEqual(tight.trailingStart, 308)
        XCTAssertEqual(tight.trailingWidth, 292)
        XCTAssertEqual(tight.gutter, 16)
        XCTAssertFalse(tight.anchorsToDivision)

        // Comfortable runtime spacing of 28 on standard rules.
        let loose = standard.reflowRegions(width: 844, minimumCardWidth: 380, spacing: 28)
        XCTAssertEqual(loose.columnCount, 2)
        XCTAssertEqual(loose.leadingWidth, 408)
        XCTAssertEqual(loose.trailingStart, 436)
        XCTAssertEqual(loose.trailingWidth, 408)
        XCTAssertEqual(loose.gutter, 28)

        // Nil spacing keeps using the rules' gridSpacing for existing callers.
        XCTAssertEqual(standard.reflowRegions(width: 600, minimumCardWidth: 280),
                       standard.reflowRegions(width: 600, minimumCardWidth: 280, spacing: 24))
        XCTAssertEqual(standard.reflowRegions(width: 844, minimumCardWidth: 320, division: nil).gutter, 24)

        // Active folds use the wider of runtime spacing and fold clearance.
        let division = DashboardDivisionGeometry(minX: 438, maxX: 462, minY: 0, maxY: 900, isActive: true)
        let wideSpacing = standard.reflowRegions(width: 900, minimumCardWidth: 320,
                                                 spacing: 40, division: division)
        XCTAssertEqual(wideSpacing.columnCount, 2)
        XCTAssertEqual(wideSpacing.leadingWidth, 430)
        XCTAssertEqual(wideSpacing.trailingStart, 470)
        XCTAssertEqual(wideSpacing.trailingWidth, 430)
        XCTAssertEqual(wideSpacing.gutter, 40)
        XCTAssertTrue(wideSpacing.anchorsToDivision)

        let narrowSpacing = standard.reflowRegions(width: 900, minimumCardWidth: 320,
                                                   spacing: 16, division: division)
        XCTAssertEqual(narrowSpacing.columnCount, 2)
        XCTAssertEqual(narrowSpacing.leadingWidth, 432)
        XCTAssertEqual(narrowSpacing.trailingStart, 468)
        XCTAssertEqual(narrowSpacing.trailingWidth, 432)
        XCTAssertEqual(narrowSpacing.gutter, 36)
        XCTAssertTrue(narrowSpacing.anchorsToDivision)

        // Inactive folds keep their anchor and use the runtime spacing as gutter.
        let inactive = DashboardDivisionGeometry(minX: 438, maxX: 462, minY: 0, maxY: 900, isActive: false)
        let anchored = standard.reflowRegions(width: 900, minimumCardWidth: 320,
                                              spacing: 16, division: inactive)
        XCTAssertEqual(anchored.columnCount, 2)
        XCTAssertEqual(anchored.leadingWidth, 442)
        XCTAssertEqual(anchored.trailingStart, 458)
        XCTAssertEqual(anchored.trailingWidth, 442)
        XCTAssertEqual(anchored.gutter, 16)
        XCTAssertTrue(anchored.anchorsToDivision)

        // Negative or non-finite spacing clamps to zero instead of inverting columns.
        for badSpacing in [-10.0, Double.nan, -Double.infinity] {
            let clamped = standard.reflowRegions(width: 660, minimumCardWidth: 320,
                                                 spacing: badSpacing)
            XCTAssertEqual(clamped.columnCount, 2)
            XCTAssertEqual(clamped.leadingWidth, 330)
            XCTAssertEqual(clamped.trailingStart, 330)
            XCTAssertEqual(clamped.trailingWidth, 330)
            XCTAssertEqual(clamped.gutter, 0)
        }
    }
}
