import Foundation
import Testing
@testable import AppFormatting

struct MetricFormattingTests {
    private let english = Locale(identifier: "en_US")
    private let german = Locale(identifier: "de_DE")

    @Test func percentagePointsAreNotMultipliedByOneHundred() {
        #expect(MetricFormatting.percent(25, locale: english) == "25%")
        #expect(MetricFormatting.percent(0, locale: english) == "0%")
        #expect(MetricFormatting.value(25.5, unit: .percent, locale: german).contains("25,5"))
        #expect(!MetricFormatting.value(25.5, unit: .percent, locale: german).contains("2.550"))
    }

    @Test func binaryUnitsPreserveTheirExactDivisorAndSymbols() {
        #expect(MetricFormatting.value(1_073_741_824, unit: .gibibytes, locale: english) == "1 GiB")
        #expect(MetricFormatting.network(1_048_576, locale: english) == "1.00 MiB/s")
        #expect(MetricFormatting.value(1_610_612_736, unit: .gibibytes, locale: german) == "1,5 GiB")
        #expect(MetricFormatting.network(1_572_864, locale: german) == "1,50 MiB/s")
        #expect(MetricFormatting.network(0, locale: english) == "0.00 MiB/s")
    }

    @Test func unavailableIsDistinctFromMeasuredZero() {
        for value: Double? in [nil, .nan, .infinity, -.infinity] {
            #expect(MetricFormatting.percent(value, locale: english) == "—")
            #expect(MetricFormatting.network(value, locale: english) == "Network unavailable")
            for unit: MetricFormatting.Unit in [.number, .percent, .gibibytes, .mebibytesPerSecond, .celsius, .watts] {
                #expect(MetricFormatting.value(value, unit: unit, locale: english) == "Not reported")
            }
        }
        #expect(MetricFormatting.value(0, unit: .number, locale: english) == "0")
    }

    @Test func sensorUnitsDoNotSilentlyConvertToRegionalDefaults() {
        let temperature = MetricFormatting.value(-12.5, unit: .celsius, locale: english)
        #expect(temperature.contains("12.5"))
        #expect(temperature.contains("C"))
        #expect(!temperature.contains("F"))
        let power = MetricFormatting.value(125.5, unit: .watts, locale: german)
        #expect(power.contains("125,5"))
        #expect(power.contains("W"))
    }

    @Test func formattingDoesNotCacheTheFirstLocale() {
        #expect(MetricFormatting.value(1234.5, unit: .number, locale: english) == "1,234.5")
        #expect(MetricFormatting.value(1234.5, unit: .number, locale: german) == "1.234,5")
        #expect(MetricFormatting.value(1234.5, unit: .number, locale: english) == "1,234.5")
    }

    @Test func uptimeRejectsInvalidIntervalsAndLocalizesUnitWords() {
        for value: Double? in [nil, -1, .nan, .infinity, Double.greatestFiniteMagnitude] {
            #expect(MetricFormatting.uptime(value, locale: english) == "Not reported")
        }
        let englishValue = MetricFormatting.uptime(93_600, locale: english)
        let germanValue = MetricFormatting.uptime(93_600, locale: german)
        #expect(englishValue.contains("1 day"))
        #expect(englishValue.contains("2 hours"))
        #expect(germanValue.contains("Tag"))
        #expect(germanValue.contains("Stunden"))
        #expect(MetricFormatting.uptime(0, locale: english) != "Not reported")
        // Verify repeated cached calls across alternating locales stay properly localized
        #expect(MetricFormatting.uptime(93_600, locale: english) == englishValue)
        #expect(MetricFormatting.uptime(93_600, locale: german) == germanValue)
    }

    @Test func timestampsUseRequestedLocaleAndTimeZone() {
        let date = Date(timeIntervalSince1970: 1_704_110_400) // 2024-01-01 12:00 UTC
        let utc = TimeZone(secondsFromGMT: 0)!
        let plusTwo = TimeZone(secondsFromGMT: 7_200)!
        let first = MetricFormatting.timestamp(date, locale: german, timeZone: utc)
        let second = MetricFormatting.timestamp(date, locale: german, timeZone: plusTwo)
        #expect(first.contains("12:00:00"))
        #expect(second.contains("14:00:00"))
        #expect(first != second)
        #expect(MetricFormatting.timestamp(date, includeDate: true, locale: german, timeZone: utc) != first)
    }
}
