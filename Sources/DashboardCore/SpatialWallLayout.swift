import Foundation

/// Named ergonomic presets for arranging Miradita host panels on a spatial wall in visionOS.
public enum SpatialWallPreset: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case compactArc
    case studioWall
    case commandPanorama

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .compactArc: "Compact Arc"
        case .studioWall: "Studio Wall"
        case .commandPanorama: "Command Panorama"
        }
    }

    public var maxColumns: Int {
        switch self {
        case .compactArc: 2
        case .studioWall: 3
        case .commandPanorama: 4
        }
    }

    public var maxYawDegrees: Double {
        switch self {
        case .compactArc: 8.0
        case .studioWall: 12.0
        case .commandPanorama: 16.0
        }
    }

    public var arcDepthPoints: Double {
        switch self {
        case .compactArc: 22.0
        case .studioWall: 36.0
        case .commandPanorama: 54.0
        }
    }

    public var preferredPanelWidth: Double {
        switch self {
        case .compactArc: 320.0
        case .studioWall: 300.0
        case .commandPanorama: 272.0
        }
    }
}

/// Geometry parameters controlling spatial wall curvature, spacing, and column count.
public struct SpatialWallConfiguration: Equatable, Codable, Sendable {
    public var preset: SpatialWallPreset
    public var panelWidth: Double
    public var panelHeight: Double
    public var horizontalSpacing: Double
    public var verticalSpacing: Double
    public var maxYawDegrees: Double
    public var arcDepthPoints: Double
    public var maxColumns: Int
    public var elevationDepthBoost: Double

    public init(
        preset: SpatialWallPreset = .studioWall,
        panelWidth: Double? = nil,
        panelHeight: Double = 260.0,
        horizontalSpacing: Double = 20.0,
        verticalSpacing: Double = 20.0,
        maxYawDegrees: Double? = nil,
        arcDepthPoints: Double? = nil,
        maxColumns: Int? = nil,
        elevationDepthBoost: Double = 18.0
    ) {
        self.preset = preset
        self.panelWidth = panelWidth ?? preset.preferredPanelWidth
        self.panelHeight = panelHeight
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
        self.maxYawDegrees = maxYawDegrees ?? preset.maxYawDegrees
        self.arcDepthPoints = arcDepthPoints ?? preset.arcDepthPoints
        self.maxColumns = maxColumns ?? preset.maxColumns
        self.elevationDepthBoost = elevationDepthBoost
    }

    public static func forPreset(_ preset: SpatialWallPreset) -> SpatialWallConfiguration {
        SpatialWallConfiguration(preset: preset)
    }
}

/// Computed spatial position, yaw angle, and depth offset for one host panel on the wall.
public struct SpatialPanelPose: Identifiable, Equatable, Sendable {
    public let id: String
    public let index: Int
    public let row: Int
    public let column: Int
    /// Horizontal position normalized to `[-1, 1]` across the active row (`0` at center).
    public let normalizedHorizontalPosition: Double
    /// Centered X offset in points relative to the horizontal midline of the wall.
    public let offsetX: Double
    /// Vertical Y offset from the top of the wall in points.
    public let offsetY: Double
    /// Forward Z offset in points combining arc curvature and attention elevation.
    public let depthZ: Double
    /// Y-axis yaw rotation in degrees angling outer panels smoothly toward the viewer.
    public let yawDegrees: Double
    public let isElevated: Bool

    public init(
        id: String,
        index: Int,
        row: Int,
        column: Int,
        normalizedHorizontalPosition: Double,
        offsetX: Double,
        offsetY: Double,
        depthZ: Double,
        yawDegrees: Double,
        isElevated: Bool
    ) {
        self.id = id
        self.index = index
        self.row = row
        self.column = column
        self.normalizedHorizontalPosition = normalizedHorizontalPosition
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.depthZ = depthZ
        self.yawDegrees = yawDegrees
        self.isElevated = isElevated
    }
}

/// Ergonomic sizing and depth metrics for a bottom-anchored visionOS glass ornament bar.
public struct SpatialOrnamentPlacement: Equatable, Sendable {
    public let width: Double
    public let verticalGap: Double
    public let depthZ: Double
    public let compactMetrics: Bool

    public init(width: Double, verticalGap: Double, depthZ: Double, compactMetrics: Bool) {
        self.width = width
        self.verticalGap = verticalGap
        self.depthZ = depthZ
        self.compactMetrics = compactMetrics
    }
}

/// Complete spatial wall layout plan including panel poses and ornament sizing.
public struct SpatialWallPlan: Equatable, Sendable {
    public let columns: Int
    public let rows: Int
    public let totalWidth: Double
    public let totalHeight: Double
    public let panels: [SpatialPanelPose]
    public let ornament: SpatialOrnamentPlacement

    public init(
        columns: Int,
        rows: Int,
        totalWidth: Double,
        totalHeight: Double,
        panels: [SpatialPanelPose],
        ornament: SpatialOrnamentPlacement
    ) {
        self.columns = columns
        self.rows = rows
        self.totalWidth = totalWidth
        self.totalHeight = totalHeight
        self.panels = panels
        self.ornament = ornament
    }

    public func pose(for id: String) -> SpatialPanelPose? {
        panels.first { $0.id == id }
    }
}

/// Pure Swift 6 spatial layout engine computing curved multi-column host panel poses and ornament metrics.
public enum SpatialWallLayout: Sendable {
    public static func plan(
        itemIDs: [String],
        elevatedIDs: Set<String> = [],
        availableWidth: Double,
        configuration: SpatialWallConfiguration = .forPreset(.studioWall),
        accessibilityTextScale: Bool = false
    ) -> SpatialWallPlan {
        let safeWidth = availableWidth.isFinite ? max(0.0, availableWidth) : 0.0
        let safePanelWidth = configuration.panelWidth.isFinite ? max(180.0, configuration.panelWidth) : 280.0
        let safePanelHeight = configuration.panelHeight.isFinite ? max(120.0, configuration.panelHeight) : 240.0
        let hGap = configuration.horizontalSpacing.isFinite ? max(0.0, configuration.horizontalSpacing) : 20.0
        let vGap = configuration.verticalSpacing.isFinite ? max(0.0, configuration.verticalSpacing) : 20.0
        let maxYaw = configuration.maxYawDegrees.isFinite ? max(0.0, configuration.maxYawDegrees) : 0.0
        let arcDepth = configuration.arcDepthPoints.isFinite ? max(0.0, configuration.arcDepthPoints) : 0.0
        let elevationBoost = configuration.elevationDepthBoost.isFinite ? max(0.0, configuration.elevationDepthBoost) : 0.0

        let requestedMaxColumns = max(1, configuration.maxColumns)
        let accessibilityCap = accessibilityTextScale ? min(2, requestedMaxColumns) : requestedMaxColumns
        let effectivePanelWidth = accessibilityTextScale ? max(safePanelWidth, 420.0) : safePanelWidth

        let fittingColumns: Int
        if safeWidth <= effectivePanelWidth {
            fittingColumns = 1
        } else {
            let denominator = effectivePanelWidth + hGap
            fittingColumns = max(1, Int(((safeWidth + hGap) / denominator).rounded(.down)))
        }
        let columns = min(accessibilityCap, fittingColumns)

        guard !itemIDs.isEmpty else {
            let ornament = SpatialOrnamentPlacement(
                width: min(max(320.0, safeWidth * 0.65), 680.0),
                verticalGap: 24.0,
                depthZ: 20.0,
                compactMetrics: safeWidth < 720.0 || accessibilityTextScale
            )
            return SpatialWallPlan(
                columns: columns,
                rows: 0,
                totalWidth: 0.0,
                totalHeight: 0.0,
                panels: [],
                ornament: ornament
            )
        }

        let effectiveColumns = min(columns, itemIDs.count)
        let rows = (itemIDs.count + effectiveColumns - 1) / effectiveColumns
        let totalWidth = Double(effectiveColumns) * effectivePanelWidth + Double(max(0, effectiveColumns - 1)) * hGap
        let totalHeight = Double(rows) * safePanelHeight + Double(max(0, rows - 1)) * vGap

        var poses: [SpatialPanelPose] = []
        poses.reserveCapacity(itemIDs.count)

        let maxSpan = max(1, effectiveColumns - 1)
        let pitchX = effectivePanelWidth + hGap
        let pitchY = safePanelHeight + vGap

        for (index, id) in itemIDs.enumerated() {
            let row = index / effectiveColumns
            let column = index % effectiveColumns
            let itemsInRow = min(effectiveColumns, itemIDs.count - row * effectiveColumns)
            let centeredColumnOffset = Double(column) - Double(itemsInRow - 1) / 2.0
            let offsetX = centeredColumnOffset * pitchX
            let offsetY = Double(row) * pitchY

            let normalizedX: Double
            if effectiveColumns <= 1 {
                normalizedX = 0.0
            } else {
                let raw = (centeredColumnOffset * 2.0) / Double(maxSpan)
                normalizedX = min(1.0, max(-1.0, raw))
            }

            let isElevated = elevatedIDs.contains(id)
            // Negative yaw on right (+x) and positive yaw on left (-x) angles panels inward toward the viewer.
            let yawDegrees = effectiveColumns <= 1 ? 0.0 : -normalizedX * maxYaw
            let curvatureDepth = effectiveColumns <= 1 ? 0.0 : (normalizedX * normalizedX) * arcDepth
            let depthZ = curvatureDepth + (isElevated ? elevationBoost : 0.0)

            poses.append(SpatialPanelPose(
                id: id,
                index: index,
                row: row,
                column: column,
                normalizedHorizontalPosition: normalizedX,
                offsetX: offsetX,
                offsetY: offsetY,
                depthZ: depthZ,
                yawDegrees: yawDegrees,
                isElevated: isElevated
            ))
        }

        let ornament = SpatialOrnamentPlacement(
            width: min(max(360.0, totalWidth * 0.72), 760.0),
            verticalGap: 24.0,
            depthZ: 20.0,
            compactMetrics: safeWidth < 720.0 || accessibilityTextScale
        )

        return SpatialWallPlan(
            columns: effectiveColumns,
            rows: rows,
            totalWidth: totalWidth,
            totalHeight: totalHeight,
            panels: poses,
            ornament: ornament
        )
    }
}
