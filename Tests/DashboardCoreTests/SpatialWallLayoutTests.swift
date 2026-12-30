import XCTest
@testable import DashboardCore

final class SpatialWallLayoutTests: XCTestCase {
    func testEmptyWallReturnsZeroRowsAndSafeOrnament() {
        let plan = SpatialWallLayout.plan(itemIDs: [], availableWidth: 1_000)
        XCTAssertEqual(plan.rows, 0)
        XCTAssertEqual(plan.totalWidth, 0)
        XCTAssertEqual(plan.totalHeight, 0)
        XCTAssertTrue(plan.panels.isEmpty)
        XCTAssertGreaterThanOrEqual(plan.ornament.width, 320)
        XCTAssertFalse(plan.ornament.compactMetrics)
    }

    func testThreeColumnArcIsSymmetricAroundCenterPanel() {
        let plan = SpatialWallLayout.plan(
            itemIDs: ["left", "center", "right"],
            availableWidth: 1_100,
            configuration: .forPreset(.studioWall)
        )
        XCTAssertEqual(plan.columns, 3)
        XCTAssertEqual(plan.rows, 1)
        XCTAssertEqual(plan.panels.count, 3)

        let left = plan.panels[0]
        let center = plan.panels[1]
        let right = plan.panels[2]

        XCTAssertEqual(center.normalizedHorizontalPosition, 0, accuracy: 1e-9)
        XCTAssertEqual(center.offsetX, 0, accuracy: 1e-9)
        XCTAssertEqual(center.yawDegrees, 0, accuracy: 1e-9)
        XCTAssertEqual(center.depthZ, 0, accuracy: 1e-9)

        XCTAssertEqual(left.normalizedHorizontalPosition, -1.0, accuracy: 1e-9)
        XCTAssertEqual(right.normalizedHorizontalPosition, 1.0, accuracy: 1e-9)
        XCTAssertEqual(left.offsetX, -right.offsetX, accuracy: 1e-9)
        XCTAssertGreaterThan(left.yawDegrees, 0)
        XCTAssertEqual(left.yawDegrees, -right.yawDegrees, accuracy: 1e-9)
        XCTAssertEqual(left.depthZ, right.depthZ, accuracy: 1e-9)
        XCTAssertEqual(left.depthZ, SpatialWallPreset.studioWall.arcDepthPoints, accuracy: 1e-9)
    }

    func testPartialFinalRowCentersSymmetrically() {
        let plan = SpatialWallLayout.plan(
            itemIDs: ["h1", "h2", "h3", "h4", "h5"],
            availableWidth: 1_200,
            configuration: .forPreset(.studioWall)
        )
        XCTAssertEqual(plan.columns, 3)
        XCTAssertEqual(plan.rows, 2)

        let row1Left = plan.panels[3]
        let row1Right = plan.panels[4]
        XCTAssertEqual(row1Left.row, 1)
        XCTAssertEqual(row1Right.row, 1)
        XCTAssertEqual(row1Left.offsetX, -row1Right.offsetX, accuracy: 1e-9)
        XCTAssertEqual(row1Left.yawDegrees, -row1Right.yawDegrees, accuracy: 1e-9)
    }

    func testElevatedPanelsReceiveForwardDepthBoost() {
        let plan = SpatialWallLayout.plan(
            itemIDs: ["a", "b", "c"],
            elevatedIDs: ["b"],
            availableWidth: 1_100,
            configuration: .forPreset(.studioWall)
        )
        let elevated = plan.pose(for: "b")
        XCTAssertEqual(elevated?.isElevated, true)
        XCTAssertEqual(elevated?.depthZ ?? 0, 18.0, accuracy: 1e-9)
        XCTAssertEqual(plan.pose(for: "a")?.isElevated, false)
    }

    func testAccessibilityTextScaleAndNarrowWidthsCapColumnsSafely() {
        let narrow = SpatialWallLayout.plan(
            itemIDs: ["a", "b", "c", "d"],
            availableWidth: 320,
            configuration: .forPreset(.commandPanorama)
        )
        XCTAssertEqual(narrow.columns, 1)
        XCTAssertEqual(narrow.rows, 4)
        XCTAssertTrue(narrow.ornament.compactMetrics)
        for panel in narrow.panels {
            XCTAssertEqual(panel.yawDegrees, 0, accuracy: 1e-9)
            XCTAssertEqual(panel.depthZ, 0, accuracy: 1e-9)
        }

        let accessible = SpatialWallLayout.plan(
            itemIDs: ["a", "b", "c", "d"],
            availableWidth: 1_400,
            configuration: .forPreset(.commandPanorama),
            accessibilityTextScale: true
        )
        XCTAssertEqual(accessible.columns, 2)
        XCTAssertTrue(accessible.ornament.compactMetrics)
    }

    func testDegenerateConfigurationValuesDoNotProduceNaNOrCrash() {
        let weird = SpatialWallConfiguration(
            preset: .compactArc,
            panelWidth: .nan,
            panelHeight: -50,
            horizontalSpacing: .infinity,
            verticalSpacing: -10,
            maxYawDegrees: .nan,
            arcDepthPoints: -20,
            maxColumns: 0,
            elevationDepthBoost: .nan
        )
        let plan = SpatialWallLayout.plan(itemIDs: ["x", "y"], availableWidth: -100, configuration: weird)
        XCTAssertEqual(plan.columns, 1)
        XCTAssertEqual(plan.panels.count, 2)
        for panel in plan.panels {
            XCTAssertTrue(panel.offsetX.isFinite)
            XCTAssertTrue(panel.offsetY.isFinite)
            XCTAssertTrue(panel.depthZ.isFinite)
            XCTAssertTrue(panel.yawDegrees.isFinite)
        }
    }
}
