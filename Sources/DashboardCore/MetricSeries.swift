import Foundation

public struct MetricSeriesPoint: Identifiable, Sendable, Equatable {
    public let id: Int
    public let date: Date
    public let value: Double
    public let segment: Int
}

public struct MetricSeriesSummary: Sendable, Equatable {
    public let minimum: Double
    public let maximum: Double
    public let average: Double
    public let peak: MetricSeriesPoint
    public let latest: MetricSeriesPoint
    public let count: Int
}

/// Allow half an interval of collection jitter, but never draw through a
/// missing interval or value.
public enum MetricSeries {
    public static func oneMinutePoints(from samples: [MetricPoint], value: (MetricPoint) -> Double?) -> [MetricSeriesPoint] {
        points(from: samples, interval: 60, value: value)
    }
    /// The highest value, and when it was first reached.
    public static func peak(of points: [MetricSeriesPoint]) -> MetricSeriesPoint? {
        summary(of: points)?.peak
    }
    /// Computes minimum, maximum, average, earliest peak, and latest sample in a single pass.
    public static func summary(of points: [MetricSeriesPoint]) -> MetricSeriesSummary? {
        guard let first = points.first else { return nil }
        var minimum = first.value
        var maximum = first.value
        var sum = first.value
        var peak = first
        var latest = first
        for point in points.dropFirst() {
            if point.value < minimum { minimum = point.value }
            if point.value > maximum { maximum = point.value }
            sum += point.value
            if point.value > peak.value || (point.value == peak.value && point.date < peak.date) {
                peak = point
            }
            if point.date >= latest.date {
                latest = point
            }
        }
        return MetricSeriesSummary(
            minimum: minimum,
            maximum: maximum,
            average: sum / Double(points.count),
            peak: peak,
            latest: latest,
            count: points.count
        )
    }
    /// Binary-searches chronologically ordered `points` for the sample closest to `date`.
    public static func nearest(
        to date: Date,
        in points: [MetricSeriesPoint],
        maximumDistance: TimeInterval? = nil
    ) -> MetricSeriesPoint? {
        guard !points.isEmpty else { return nil }
        var low = 0
        var high = points.count
        while low < high {
            let mid = low + (high - low) / 2
            if points[mid].date < date {
                low = mid + 1
            } else {
                high = mid
            }
        }
        let candidate: MetricSeriesPoint
        if low == 0 {
            candidate = points[0]
        } else if low >= points.count {
            candidate = points[points.count - 1]
        } else {
            let before = points[low - 1]
            let after = points[low]
            let beforeDistance = abs(date.timeIntervalSince(before.date))
            let afterDistance = abs(after.date.timeIntervalSince(date))
            candidate = beforeDistance <= afterDistance ? before : after
        }
        if let maximumDistance, abs(candidate.date.timeIntervalSince(date)) > maximumDistance {
            return nil
        }
        return candidate
    }
    public static func points(from samples: [MetricPoint], interval: TimeInterval, value: (MetricPoint) -> Double?) -> [MetricSeriesPoint] {
        guard !samples.isEmpty else { return [] }
        var isSorted = true
        for index in 1..<samples.count where samples[index].date < samples[index - 1].date {
            isSorted = false
            break
        }
        let ordered = isSorted ? samples : samples.sorted(by: { $0.date < $1.date })
        var result: [MetricSeriesPoint] = []
        result.reserveCapacity(ordered.count)
        var segment = 0
        var previousDate: Date?
        for (index, sample) in ordered.enumerated() {
            if let previousDate, sample.date.timeIntervalSince(previousDate) > interval * 1.5 { segment += 1 }
            previousDate = sample.date
            guard let measurement = value(sample), measurement.isFinite else { segment += 1; continue }
            result.append(MetricSeriesPoint(id: index, date: sample.date, value: measurement, segment: segment))
        }
        return result
    }
}
