import Foundation

/// Presentation only. Beszel supplies percentages on a 0...100 scale and binary byte values.
/// Pass SwiftUI's environment locale so previews and in-app locale overrides match the UI.
enum MetricFormatting {
    enum Unit {
        case number, percent, gibibytes, mebibytesPerSecond, celsius, watts
    }

    static func value(_ value: Double?, unit: Unit, locale: Locale = .autoupdatingCurrent) -> String {
        guard let value, value.isFinite else { return String(localized: "Not reported", locale: locale) }
        let number = value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        switch unit {
        case .number: return number
        case .percent:
            return (value / 100).formatted(.percent.precision(.fractionLength(0...2)).locale(locale))
        case .gibibytes:
            let amount = (value / 1_073_741_824).formatted(.number.precision(.fractionLength(0...2)).locale(locale))
            return String(localized: "\(amount) GiB", locale: locale, comment: "Binary gibibytes: preserve the IEC GiB symbol; placeholder is a localized number.")
        case .mebibytesPerSecond:
            let amount = (value / 1_048_576).formatted(.number.precision(.fractionLength(2)).locale(locale))
            return String(localized: "\(amount) MiB/s", locale: locale, comment: "Binary mebibytes per second: preserve MiB/s; placeholder is a localized number.")
        case .celsius:
            return Measurement(value: value, unit: UnitTemperature.celsius).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))).locale(locale))
        case .watts:
            return Measurement(value: value, unit: UnitPower.watts).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))).locale(locale))
        }
    }

    static func percent(_ value: Double?, locale: Locale = .autoupdatingCurrent) -> String {
        guard let value, value.isFinite else { return "—" }
        return (value / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    static func network(_ bytesPerSecond: Double?, locale: Locale = .autoupdatingCurrent) -> String {
        guard let bytesPerSecond, bytesPerSecond.isFinite else { return String(localized: "Network unavailable", locale: locale) }
        return value(bytesPerSecond, unit: .mebibytesPerSecond, locale: locale)
    }

    static func uptime(_ seconds: Double?, locale: Locale = .autoupdatingCurrent) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else {
            return String(localized: "Not reported", locale: locale)
        }
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.allowedUnits = [.day, .hour]
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 2
        return formatter.string(from: seconds) ?? String(localized: "Not reported", locale: locale)
    }

    static func timestamp(_ date: Date, includeDate: Bool = false, locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        date.formatted(Date.FormatStyle(date: includeDate ? .abbreviated : .omitted, time: .standard, locale: locale, timeZone: timeZone))
    }
}
