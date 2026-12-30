import XCTest
@testable import DashboardCore

final class KioskModeTests: XCTestCase {
    func testConfigurationClampsOutOfRangeValues() {
        let schedule = KioskModeConfiguration.DimSchedule(
            isEnabled: true,
            startHour: 29,
            startMinute: -5,
            endHour: -2,
            endMinute: 90,
            dimmedOpacity: 0.0
        )
        XCTAssertEqual(schedule.startHour, 23)
        XCTAssertEqual(schedule.startMinute, 0)
        XCTAssertEqual(schedule.endHour, 0)
        XCTAssertEqual(schedule.endMinute, 59)
        XCTAssertEqual(schedule.dimmedOpacity, KioskModeConfiguration.DimSchedule.minDimmedOpacity)

        let config = KioskModeConfiguration(
            isEnabled: true,
            pageCycleInterval: 1,
            pixelShiftEnabled: true,
            pixelShiftMaxOffset: 100,
            pixelShiftInterval: 2,
            dimSchedule: schedule
        )
        XCTAssertEqual(config.pageCycleInterval, KioskModeConfiguration.minPageCycleInterval)
        XCTAssertEqual(config.pixelShiftMaxOffset, KioskModeConfiguration.maxAllowedPixelShiftOffset)
        XCTAssertEqual(config.pixelShiftInterval, KioskModeConfiguration.minPixelShiftInterval)

        let highConfig = KioskModeConfiguration(
            pageCycleInterval: 99_999,
            pixelShiftMaxOffset: -10,
            pixelShiftInterval: 99_999
        )
        XCTAssertEqual(highConfig.pageCycleInterval, KioskModeConfiguration.maxPageCycleInterval)
        XCTAssertEqual(highConfig.pixelShiftMaxOffset, 0)
        XCTAssertEqual(highConfig.pixelShiftInterval, KioskModeConfiguration.maxPixelShiftInterval)

        // Post-init property mutations also clamp to safe bounds.
        var mutable = KioskModeConfiguration.standard
        mutable.pageCycleInterval = 0.1
        mutable.pixelShiftMaxOffset = 999
        mutable.pixelShiftInterval = .nan
        mutable.dimSchedule.startHour = 42
        mutable.dimSchedule.startMinute = -10
        mutable.dimSchedule.endHour = -1
        mutable.dimSchedule.endMinute = 99
        mutable.dimSchedule.dimmedOpacity = -5
        XCTAssertEqual(mutable.pageCycleInterval, KioskModeConfiguration.minPageCycleInterval)
        XCTAssertEqual(mutable.pixelShiftMaxOffset, KioskModeConfiguration.maxAllowedPixelShiftOffset)
        XCTAssertEqual(mutable.pixelShiftInterval, KioskModeConfiguration.defaultPixelShiftInterval)
        XCTAssertEqual(mutable.dimSchedule.startHour, 23)
        XCTAssertEqual(mutable.dimSchedule.startMinute, 0)
        XCTAssertEqual(mutable.dimSchedule.endHour, 0)
        XCTAssertEqual(mutable.dimSchedule.endMinute, 59)
        XCTAssertEqual(mutable.dimSchedule.dimmedOpacity, KioskModeConfiguration.DimSchedule.minDimmedOpacity)
    }

    func testCodableRoundTripAndDecodeClamping() throws {
        let original = KioskConfiguration(
            isEnabled: true,
            pageCycleInterval: 45,
            pixelShiftEnabled: true,
            pixelShiftMaxOffset: 8,
            pixelShiftInterval: 120,
            dimSchedule: .init(
                isEnabled: true,
                startHour: 22,
                startMinute: 30,
                endHour: 7,
                endMinute: 15,
                dimmedOpacity: 0.3
            )
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(KioskConfiguration.self, from: data)
        XCTAssertEqual(decoded, original)

        let rawJSON = """
        {
          "isEnabled": true,
          "pageCycleInterval": 0.5,
          "pixelShiftEnabled": true,
          "pixelShiftMaxOffset": 500,
          "pixelShiftInterval": 1,
          "dimSchedule": {
            "isEnabled": true,
            "startHour": 99,
            "startMinute": -3,
            "endHour": 6,
            "endMinute": 75,
            "dimmedOpacity": 5.0
          }
        }
        """
        let clamped = try JSONDecoder().decode(KioskModeConfiguration.self, from: Data(rawJSON.utf8))
        XCTAssertEqual(clamped.pageCycleInterval, KioskModeConfiguration.minPageCycleInterval)
        XCTAssertEqual(clamped.pixelShiftMaxOffset, KioskModeConfiguration.maxAllowedPixelShiftOffset)
        XCTAssertEqual(clamped.pixelShiftInterval, KioskModeConfiguration.minPixelShiftInterval)
        XCTAssertEqual(clamped.dimSchedule.startHour, 23)
        XCTAssertEqual(clamped.dimSchedule.startMinute, 0)
        XCTAssertEqual(clamped.dimSchedule.endMinute, 59)
        XCTAssertEqual(clamped.dimSchedule.dimmedOpacity, KioskModeConfiguration.DimSchedule.maxDimmedOpacity)
    }

    func testActivePageIndexWrapsAroundDeterministically() {
        XCTAssertEqual(KioskModeController.activePageIndex(at: 0, pageCount: 3, interval: 10), 0)
        XCTAssertEqual(KioskModeController.activePageIndex(at: 9.9, pageCount: 3, interval: 10), 0)
        XCTAssertEqual(KioskModeController.activePageIndex(at: 10, pageCount: 3, interval: 10), 1)
        XCTAssertEqual(KioskModeController.activePageIndex(at: 25, pageCount: 3, interval: 10), 2)
        XCTAssertEqual(KioskModeController.activePageIndex(at: 30, pageCount: 3, interval: 10), 0)
        XCTAssertEqual(KioskModeController.activePageIndex(at: 42, startedAt: 12, pageCount: 3, interval: 10), 0)
        XCTAssertEqual(KioskModeController.activePageIndex(at: 52, startedAt: 12, pageCount: 3, interval: 10), 1)

        // Single or zero pages always stay at 0; negative, non-finite, or huge timestamps never trap.
        XCTAssertEqual(KioskModeController.activePageIndex(at: 100, pageCount: 1, interval: 10), 0)
        XCTAssertEqual(KioskModeController.activePageIndex(at: 100, pageCount: 0, interval: 10), 0)
        XCTAssertEqual(KioskModeController.activePageIndex(at: 5, startedAt: 50, pageCount: 4, interval: 10), 0)
        XCTAssertEqual(KioskModeController.activePageIndex(at: .nan, pageCount: 3, interval: 10), 0)
        XCTAssertEqual(KioskModeController.activePageIndex(at: .infinity, pageCount: 3, interval: 10), 0)
        let farFuturePage = KioskModeController.activePageIndex(at: 1e20, pageCount: 3, interval: 10)
        XCTAssertTrue((0..<3).contains(farFuturePage))

        XCTAssertEqual(KioskModeController.nextPageIndex(after: 0, pageCount: 3), 1)
        XCTAssertEqual(KioskModeController.nextPageIndex(after: 2, pageCount: 3), 0)
        XCTAssertEqual(KioskModeController.nextPageIndex(after: 0, pageCount: 1), 0)
        XCTAssertEqual(KioskModeController.nextPageIndex(after: -5, pageCount: 3), 1)
        XCTAssertEqual(KioskModeController.nextPageIndex(after: Int.max, pageCount: 3), (Int.max % 3 + 1) % 3)
    }

    func testPixelShiftOffsetRemainsBoundedCoversAllQuadrantsAndDisablesCleanly() {
        let maxOffset = 8.0
        let interval = 60.0

        // Starts centered at (0, 0) with no initial jump when kiosk mode begins.
        let t0 = KioskModeController.pixelShiftOffset(at: 0, maxOffset: maxOffset, interval: interval)
        XCTAssertEqual(t0.x, 0, accuracy: 1e-9)
        XCTAssertEqual(t0.y, 0, accuracy: 1e-9)

        var sawPP = false
        var sawNP = false
        var sawPN = false
        var sawNN = false

        for step in 0..<48 {
            let t = Double(step) * 2.5
            let offset = KioskModeController.pixelShiftOffset(
                at: t,
                maxOffset: maxOffset,
                interval: interval,
                enabled: true
            )
            XCTAssertTrue(offset.x.isFinite && offset.y.isFinite)
            XCTAssertLessThanOrEqual(abs(offset.x), maxOffset + 1e-9)
            XCTAssertLessThanOrEqual(abs(offset.y), maxOffset + 1e-9)
            if offset.x > 0.1 && offset.y > 0.1 { sawPP = true }
            if offset.x < -0.1 && offset.y > 0.1 { sawNP = true }
            if offset.x > 0.1 && offset.y < -0.1 { sawPN = true }
            if offset.x < -0.1 && offset.y < -0.1 { sawNN = true }
        }
        XCTAssertTrue(sawPP && sawNP && sawPN && sawNN, "pixel shift should distribute across all four quadrants")

        let tQuarter = KioskModeController.pixelShiftOffset(at: 15, maxOffset: maxOffset, interval: interval)
        XCTAssertNotEqual(t0, tQuarter)

        XCTAssertEqual(
            KioskModeController.pixelShiftOffset(at: 15, maxOffset: maxOffset, interval: interval, enabled: false),
            .zero
        )
        XCTAssertEqual(
            KioskModeController.pixelShiftOffset(at: 15, maxOffset: 0, interval: interval, enabled: true),
            .zero
        )
        XCTAssertEqual(
            KioskModeController.pixelShiftOffset(at: .nan, maxOffset: maxOffset, interval: interval, enabled: true),
            .zero
        )
        XCTAssertEqual(
            KioskModeController.pixelShiftOffset(at: .infinity, maxOffset: maxOffset, interval: interval, enabled: true),
            .zero
        )
    }

    func testDimScheduleSameDayAndOvernightRanges() {
        let sameDay = KioskModeConfiguration.DimSchedule(
            isEnabled: true,
            startHour: 9,
            startMinute: 0,
            endHour: 17,
            endMinute: 30
        )
        XCTAssertFalse(KioskModeController.isDimmed(hour: 8, minute: 59, schedule: sameDay))
        XCTAssertTrue(KioskModeController.isDimmed(hour: 9, minute: 0, schedule: sameDay))
        XCTAssertTrue(KioskModeController.isDimmed(hour: 13, minute: 15, schedule: sameDay))
        XCTAssertTrue(KioskModeController.isDimmed(hour: 17, minute: 29, schedule: sameDay))
        XCTAssertFalse(KioskModeController.isDimmed(hour: 17, minute: 30, schedule: sameDay))

        let overnight = KioskModeConfiguration.DimSchedule(
            isEnabled: true,
            startHour: 23,
            startMinute: 0,
            endHour: 6,
            endMinute: 0
        )
        XCTAssertFalse(KioskModeController.isDimmed(hour: 22, minute: 59, schedule: overnight))
        XCTAssertTrue(KioskModeController.isDimmed(hour: 23, minute: 0, schedule: overnight))
        XCTAssertTrue(KioskModeController.isDimmed(hour: 2, minute: 30, schedule: overnight))
        XCTAssertTrue(KioskModeController.isDimmed(hour: 5, minute: 59, schedule: overnight))
        XCTAssertFalse(KioskModeController.isDimmed(hour: 6, minute: 0, schedule: overnight))

        let disabled = KioskModeConfiguration.DimSchedule(isEnabled: false, startHour: 0, startMinute: 0, endHour: 23, endMinute: 59)
        XCTAssertFalse(KioskModeController.isDimmed(hour: 12, minute: 0, schedule: disabled))

        let emptyWindow = KioskModeConfiguration.DimSchedule(isEnabled: true, startHour: 12, startMinute: 0, endHour: 12, endMinute: 0)
        XCTAssertFalse(KioskModeController.isDimmed(hour: 12, minute: 0, schedule: emptyWindow))
    }

    func testEvaluateDisabledEnabledAndWakeOverride() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!

        let start = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14 22:13:20 UTC
        let evalDate = start.addingTimeInterval(3600) // 23:13:20 UTC

        let disabledConfig = KioskModeConfiguration(isEnabled: false)
        XCTAssertEqual(
            KioskModeController.evaluate(at: evalDate, startedAt: start, pageCount: 3, configuration: disabledConfig, calendar: calendar),
            .inactive
        )

        let enabledConfig = KioskModeConfiguration(
            isEnabled: true,
            pageCycleInterval: 30,
            pixelShiftEnabled: true,
            pixelShiftMaxOffset: 6,
            pixelShiftInterval: 60,
            dimSchedule: .init(isEnabled: true, startHour: 23, startMinute: 0, endHour: 6, endMinute: 0, dimmedOpacity: 0.25)
        )
        let dimmedState = KioskModeController.evaluate(
            at: evalDate,
            startedAt: start,
            pageCount: 3,
            configuration: enabledConfig,
            calendar: calendar,
            isWakeOverrideActive: false
        )
        XCTAssertTrue(dimmedState.isDimmed)
        XCTAssertEqual(dimmedState.contentOpacity, 0.25)
        XCTAssertEqual(dimmedState.pageIndex, 0) // 3600 / 30 = 120; 120 % 3 = 0

        let wokenState = KioskModeController.evaluate(
            at: evalDate,
            startedAt: start,
            pageCount: 3,
            configuration: enabledConfig,
            calendar: calendar,
            isWakeOverrideActive: true
        )
        XCTAssertFalse(wokenState.isDimmed)
        XCTAssertEqual(wokenState.contentOpacity, 1.0)
    }
}
