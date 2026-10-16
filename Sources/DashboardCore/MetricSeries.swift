import Foundation

public struct MetricSeriesPoint: Identifiable, Sendable, Equatable {
    public let id: Int
    public let date: Date
    public let value: Double
    public let segment: Int
}

/// Charts use the Beszel one-minute history endpoint. Allow 30 seconds of
/// collection jitter, but never draw through a missing interval or value.
public enum MetricSeries {
    public static func oneMinutePoints(from samples: [MetricPoint], value: (MetricPoint) -> Double?) -> [MetricSeriesPoint] {
        var result: [MetricSeriesPoint] = []
        var segment = 0
        var previousDate: Date?
        for (index, sample) in samples.sorted(by: { $0.date < $1.date }).enumerated() {
            if let previousDate, sample.date.timeIntervalSince(previousDate) > 90 { segment += 1 }
            previousDate = sample.date
            guard let measurement = value(sample), measurement.isFinite else { segment += 1; continue }
            result.append(MetricSeriesPoint(id: index, date: sample.date, value: measurement, segment: segment))
        }
        return result
    }
}
