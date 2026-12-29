import Foundation

/// Configuration for always-on Kiosk / Wall-Display Mode.
public struct KioskModeConfiguration: Codable, Equatable, Sendable {
    public static let minPageCycleInterval: TimeInterval = 5
    public static let maxPageCycleInterval: TimeInterval = 3600
    public static let defaultPageCycleInterval: TimeInterval = 30

    public static let minPixelShiftInterval: TimeInterval = 10
    public static let maxPixelShiftInterval: TimeInterval = 3600
    public static let defaultPixelShiftInterval: TimeInterval = 60

    public static let maxAllowedPixelShiftOffset: Double = 24
    public static let defaultPixelShiftOffset: Double = 6

    public struct DimSchedule: Codable, Equatable, Sendable {
        public static let minDimmedOpacity: Double = 0.05
        public static let maxDimmedOpacity: Double = 1.0
        public static let defaultDimmedOpacity: Double = 0.25

        public var isEnabled: Bool
        public var startHour: Int {
            didSet {
                let clamped = Self.clampHour(startHour)
                if startHour != clamped { startHour = clamped }
            }
        }
        public var startMinute: Int {
            didSet {
                let clamped = Self.clampMinute(startMinute)
                if startMinute != clamped { startMinute = clamped }
            }
        }
        public var endHour: Int {
            didSet {
                let clamped = Self.clampHour(endHour)
                if endHour != clamped { endHour = clamped }
            }
        }
        public var endMinute: Int {
            didSet {
                let clamped = Self.clampMinute(endMinute)
                if endMinute != clamped { endMinute = clamped }
            }
        }
        public var dimmedOpacity: Double {
            didSet {
                let clamped = Self.clampOpacity(dimmedOpacity)
                if dimmedOpacity != clamped { dimmedOpacity = clamped }
            }
        }

        public init(
            isEnabled: Bool = false,
            startHour: Int = 23,
            startMinute: Int = 0,
            endHour: Int = 6,
            endMinute: Int = 0,
            dimmedOpacity: Double = DimSchedule.defaultDimmedOpacity
        ) {
            self.isEnabled = isEnabled
            self.startHour = Self.clampHour(startHour)
            self.startMinute = Self.clampMinute(startMinute)
            self.endHour = Self.clampHour(endHour)
            self.endMinute = Self.clampMinute(endMinute)
            self.dimmedOpacity = Self.clampOpacity(dimmedOpacity)
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
            let startHour = try container.decodeIfPresent(Int.self, forKey: .startHour) ?? 23
            let startMinute = try container.decodeIfPresent(Int.self, forKey: .startMinute) ?? 0
            let endHour = try container.decodeIfPresent(Int.self, forKey: .endHour) ?? 6
            let endMinute = try container.decodeIfPresent(Int.self, forKey: .endMinute) ?? 0
            let dimmedOpacity = try container.decodeIfPresent(Double.self, forKey: .dimmedOpacity) ?? Self.defaultDimmedOpacity

            self.init(
                isEnabled: isEnabled,
                startHour: startHour,
                startMinute: startMinute,
                endHour: endHour,
                endMinute: endMinute,
                dimmedOpacity: dimmedOpacity
            )
        }

        public static let standard = DimSchedule()

        fileprivate static func clampHour(_ value: Int) -> Int {
            min(max(value, 0), 23)
        }

        fileprivate static func clampMinute(_ value: Int) -> Int {
            min(max(value, 0), 59)
        }

        fileprivate static func clampOpacity(_ value: Double) -> Double {
            guard value.isFinite else { return defaultDimmedOpacity }
            return min(max(value, minDimmedOpacity), maxDimmedOpacity)
        }
    }

    public var isEnabled: Bool
    public var pageCycleInterval: TimeInterval {
        didSet {
            let clamped = Self.clampPageCycleInterval(pageCycleInterval)
            if pageCycleInterval != clamped { pageCycleInterval = clamped }
        }
    }
    public var pixelShiftEnabled: Bool
    public var pixelShiftMaxOffset: Double {
        didSet {
            let clamped = Self.clampPixelShiftOffset(pixelShiftMaxOffset)
            if pixelShiftMaxOffset != clamped { pixelShiftMaxOffset = clamped }
        }
    }
    public var pixelShiftInterval: TimeInterval {
        didSet {
            let clamped = Self.clampPixelShiftInterval(pixelShiftInterval)
            if pixelShiftInterval != clamped { pixelShiftInterval = clamped }
        }
    }
    public var dimSchedule: DimSchedule

    public init(
        isEnabled: Bool = false,
        pageCycleInterval: TimeInterval = KioskModeConfiguration.defaultPageCycleInterval,
        pixelShiftEnabled: Bool = true,
        pixelShiftMaxOffset: Double = KioskModeConfiguration.defaultPixelShiftOffset,
        pixelShiftInterval: TimeInterval = KioskModeConfiguration.defaultPixelShiftInterval,
        dimSchedule: DimSchedule = .standard
    ) {
        self.isEnabled = isEnabled
        self.pageCycleInterval = Self.clampPageCycleInterval(pageCycleInterval)
        self.pixelShiftEnabled = pixelShiftEnabled
        self.pixelShiftMaxOffset = Self.clampPixelShiftOffset(pixelShiftMaxOffset)
        self.pixelShiftInterval = Self.clampPixelShiftInterval(pixelShiftInterval)
        self.dimSchedule = dimSchedule
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        let pageCycleInterval = try container.decodeIfPresent(TimeInterval.self, forKey: .pageCycleInterval)
            ?? Self.defaultPageCycleInterval
        let pixelShiftEnabled = try container.decodeIfPresent(Bool.self, forKey: .pixelShiftEnabled) ?? true
        let pixelShiftMaxOffset = try container.decodeIfPresent(Double.self, forKey: .pixelShiftMaxOffset)
            ?? Self.defaultPixelShiftOffset
        let pixelShiftInterval = try container.decodeIfPresent(TimeInterval.self, forKey: .pixelShiftInterval)
            ?? Self.defaultPixelShiftInterval
        let dimSchedule = try container.decodeIfPresent(DimSchedule.self, forKey: .dimSchedule) ?? .standard

        self.init(
            isEnabled: isEnabled,
            pageCycleInterval: pageCycleInterval,
            pixelShiftEnabled: pixelShiftEnabled,
            pixelShiftMaxOffset: pixelShiftMaxOffset,
            pixelShiftInterval: pixelShiftInterval,
            dimSchedule: dimSchedule
        )
    }

    public static let standard = KioskModeConfiguration()

    public static func clampPageCycleInterval(_ value: TimeInterval) -> TimeInterval {
        guard value.isFinite else { return defaultPageCycleInterval }
        return min(max(value, minPageCycleInterval), maxPageCycleInterval)
    }

    public static func clampPixelShiftOffset(_ value: Double) -> Double {
        guard value.isFinite else { return defaultPixelShiftOffset }
        return min(max(value, 0), maxAllowedPixelShiftOffset)
    }

    public static func clampPixelShiftInterval(_ value: TimeInterval) -> TimeInterval {
        guard value.isFinite else { return defaultPixelShiftInterval }
        return min(max(value, minPixelShiftInterval), maxPixelShiftInterval)
    }
}

public typealias KioskConfiguration = KioskModeConfiguration

/// Bounded 2D pixel-shift offset in logical points.
public struct KioskPixelOffset: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = KioskPixelOffset(x: 0, y: 0)
}

/// Snapshot of computed kiosk display state for a given point in time.
public struct KioskDisplayState: Equatable, Sendable {
    public var pageIndex: Int
    public var pixelOffset: KioskPixelOffset
    public var isDimmed: Bool
    public var contentOpacity: Double

    public init(
        pageIndex: Int,
        pixelOffset: KioskPixelOffset,
        isDimmed: Bool,
        contentOpacity: Double
    ) {
        self.pageIndex = pageIndex
        self.pixelOffset = pixelOffset
        self.isDimmed = isDimmed
        self.contentOpacity = contentOpacity
    }

    public static let inactive = KioskDisplayState(
        pageIndex: 0,
        pixelOffset: .zero,
        isDimmed: false,
        contentOpacity: 1.0
    )
}

/// Deterministic, pure functions for Kiosk / Wall-Display Mode scheduling.
public enum KioskModeController: Sendable {
    /// Computes the active page index at `timestamp` relative to `startedAt`.
    public static func activePageIndex(
        at timestamp: TimeInterval,
        startedAt: TimeInterval = 0,
        pageCount: Int,
        interval: TimeInterval
    ) -> Int {
        guard pageCount > 1, timestamp.isFinite, startedAt.isFinite else { return 0 }
        let clampedInterval = KioskModeConfiguration.clampPageCycleInterval(interval)
        let elapsed = max(0, timestamp - startedAt)
        let cycles = floor(elapsed / clampedInterval)
        guard cycles.isFinite else { return 0 }
        let index = Int(cycles.truncatingRemainder(dividingBy: Double(pageCount)))
        return ((index % pageCount) + pageCount) % pageCount
    }

    /// Computes the next page index with wrap-around.
    public static func nextPageIndex(after current: Int, pageCount: Int) -> Int {
        guard pageCount > 1 else { return 0 }
        let normalized = current >= 0 ? (current % pageCount) : 0
        return (normalized + 1) % pageCount
    }

    /// Computes a smooth, bounded burn-in protection offset in `[-maxOffset, +maxOffset]`.
    /// Starts at `(0, 0)` when `timestamp == startedAt` and traces a figure-eight Lissajous
    /// trajectory across all four quadrants over `2 * interval`.
    public static func pixelShiftOffset(
        at timestamp: TimeInterval,
        startedAt: TimeInterval = 0,
        maxOffset: Double,
        interval: TimeInterval = KioskModeConfiguration.defaultPixelShiftInterval,
        enabled: Bool = true
    ) -> KioskPixelOffset {
        let clampedOffset = KioskModeConfiguration.clampPixelShiftOffset(maxOffset)
        guard enabled, clampedOffset > 0, timestamp.isFinite, startedAt.isFinite else { return .zero }

        let clampedInterval = KioskModeConfiguration.clampPixelShiftInterval(interval)
        let elapsed = max(0, timestamp - startedAt)
        let period = clampedInterval * 2.0
        let wrappedElapsed = elapsed.truncatingRemainder(dividingBy: period)
        let phase = (wrappedElapsed / clampedInterval) * 2.0 * .pi

        let x = sin(phase) * clampedOffset
        let y = sin(phase * 0.5) * clampedOffset
        return KioskPixelOffset(x: x, y: y)
    }

    /// Evaluates whether `hour:minute` falls within `schedule` (supports same-day and overnight ranges).
    public static func isDimmed(
        hour: Int,
        minute: Int,
        schedule: KioskModeConfiguration.DimSchedule
    ) -> Bool {
        guard schedule.isEnabled else { return false }

        let startMinutes = KioskModeConfiguration.DimSchedule.clampHour(schedule.startHour) * 60
            + KioskModeConfiguration.DimSchedule.clampMinute(schedule.startMinute)
        let endMinutes = KioskModeConfiguration.DimSchedule.clampHour(schedule.endHour) * 60
            + KioskModeConfiguration.DimSchedule.clampMinute(schedule.endMinute)
        guard startMinutes != endMinutes else { return false }

        let clampedHour = KioskModeConfiguration.DimSchedule.clampHour(hour)
        let clampedMinute = KioskModeConfiguration.DimSchedule.clampMinute(minute)
        let currentMinutes = clampedHour * 60 + clampedMinute

        if startMinutes < endMinutes {
            return currentMinutes >= startMinutes && currentMinutes < endMinutes
        } else {
            return currentMinutes >= startMinutes || currentMinutes < endMinutes
        }
    }

    /// Evaluates whether `date` falls within `schedule` using `calendar`.
    public static func isDimmed(
        at date: Date,
        schedule: KioskModeConfiguration.DimSchedule,
        calendar: Calendar = .current
    ) -> Bool {
        guard schedule.isEnabled else { return false }
        let components = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = components.hour, let minute = components.minute else { return false }
        return isDimmed(hour: hour, minute: minute, schedule: schedule)
    }

    /// Evaluates the full kiosk display state at `date`.
    public static func evaluate(
        at date: Date,
        startedAt: Date,
        pageCount: Int,
        configuration: KioskModeConfiguration,
        calendar: Calendar = .current,
        isWakeOverrideActive: Bool = false
    ) -> KioskDisplayState {
        guard configuration.isEnabled else { return .inactive }

        let timestamp = date.timeIntervalSinceReferenceDate
        let startTimestamp = startedAt.timeIntervalSinceReferenceDate

        let pageIndex = activePageIndex(
            at: timestamp,
            startedAt: startTimestamp,
            pageCount: pageCount,
            interval: configuration.pageCycleInterval
        )
        let pixelOffset = pixelShiftOffset(
            at: timestamp,
            startedAt: startTimestamp,
            maxOffset: configuration.pixelShiftMaxOffset,
            interval: configuration.pixelShiftInterval,
            enabled: configuration.pixelShiftEnabled
        )
        let scheduledDim = isDimmed(at: date, schedule: configuration.dimSchedule, calendar: calendar)
        let dimmed = scheduledDim && !isWakeOverrideActive
        let opacity = dimmed ? KioskModeConfiguration.DimSchedule.clampOpacity(configuration.dimSchedule.dimmedOpacity) : 1.0

        return KioskDisplayState(
            pageIndex: pageIndex,
            pixelOffset: pixelOffset,
            isDimmed: dimmed,
            contentOpacity: opacity
        )
    }
}
