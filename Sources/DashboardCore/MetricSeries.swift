import Foundation

public struct MetricSeriesPoint: Identifiable, Sendable, Equatable {
    public let id: Int
    public let date: Date
    public let value: Double
    public let segment: Int
}

/// Allow half an interval of collection jitter, but never draw through a
/// missing interval or value.
public enum MetricSeries {
    public static func oneMinutePoints(from samples: [MetricPoint], value: (MetricPoint) -> Double?) -> [MetricSeriesPoint] {
        points(from: samples, interval: 60, value: value)
    }
    /// The highest value, and when it was first reached.
    public static func peak(of points: [MetricSeriesPoint]) -> MetricSeriesPoint? {
        points.max { $0.value < $1.value || ($0.value == $1.value && $0.date > $1.date) }
    }
    public static func points(from samples: [MetricPoint], interval: TimeInterval, value: (MetricPoint) -> Double?) -> [MetricSeriesPoint] {
        var result: [MetricSeriesPoint] = []
        var segment = 0
        var previousDate: Date?
        for (index, sample) in samples.sorted(by: { $0.date < $1.date }).enumerated() {
            if let previousDate, sample.date.timeIntervalSince(previousDate) > interval * 1.5 { segment += 1 }
            previousDate = sample.date
            guard let measurement = value(sample), measurement.isFinite else { segment += 1; continue }
            result.append(MetricSeriesPoint(id: index, date: sample.date, value: measurement, segment: segment))
        }
        return result
    }
}
