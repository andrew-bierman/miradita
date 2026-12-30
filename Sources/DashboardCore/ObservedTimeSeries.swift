import Foundation

public struct TimeSeriesPoint: Identifiable, Sendable {
    public var id: Date { date }
    public let date: Date
    public let value: Double
    public let segment: Int
    public init(date: Date, value: Double, segment: Int = 0) {
        self.date = date; self.value = value; self.segment = segment
    }
}
public struct TimeSeriesItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let unit: String
    public let points: [TimeSeriesPoint]
    public init(id: String, title: String, unit: String, points: [TimeSeriesPoint]) {
        self.id = id; self.title = title; self.unit = unit; self.points = points
    }
}

/// Actual observations from this app session only; no backfill or interpolation.
struct ObservedTimeSeries {
    let source: OperationalSource
    private var history: [String: [TimeSeriesPoint]] = [:]
    private var interrupted: Set<String> = []
    init(source: OperationalSource) { self.source = source }
    mutating func markInterrupted() { interrupted.formUnion(source.fields.map(\.key)) }
    mutating func ingest(_ snapshot: WidgetSnapshot, now: Date) -> WidgetSnapshot {
        let usable = snapshot.issue == nil && !snapshot.isStale(at: now)
        var latestByID: [String: TimeSeriesPoint] = [:]
        if usable, case .timeSeries(let samples) = snapshot.value, !samples.isEmpty {
            latestByID.reserveCapacity(samples.count)
            for item in samples where latestByID[item.id] == nil {
                if let last = item.points.last {
                    latestByID[item.id] = last
                }
            }
        }
        let values = source.fields.map { field -> TimeSeriesItem in
            var points = history[field.key] ?? []
            if let first = points.first, now.timeIntervalSince(first.date) > 1800 {
                if let firstValid = points.firstIndex(where: { now.timeIntervalSince($0.date) <= 1800 }) {
                    points.removeFirst(firstValid)
                } else {
                    points.removeAll(keepingCapacity: true)
                }
            }
            let candidate = latestByID[field.key]
            if usable, let candidate, candidate.value.isFinite,
               candidate.date.timeIntervalSince1970.isFinite,
               now.timeIntervalSince(candidate.date) >= -60,
               now.timeIntervalSince(candidate.date) < source.staleAfter {
                // Relative age strings round to seconds; reject apparent repeats within that jitter.
                if points.last.map({ candidate.date.timeIntervalSince($0.date) > 2 }) ?? true {
                    let previous = points.last
                    let gap = previous.map { candidate.date.timeIntervalSince($0.date) > 90 } ?? false
                    let segment = (previous?.segment ?? 0) + ((gap || interrupted.contains(field.key)) ? 1 : 0)
                    points.append(.init(date: candidate.date, value: candidate.value, segment: segment))
                    interrupted.remove(field.key)
                }
            } else { interrupted.insert(field.key) }
            if points.count > 60 {
                points.removeFirst(points.count - 60)
            }
            history[field.key] = points
            return .init(id: field.key, title: field.label, unit: field.unit, points: points)
        }
        return WidgetSnapshot(config: snapshot.config, value: .timeSeries(values), sampledAt: snapshot.sampledAt,
                              issue: snapshot.issue, sourceIsStale: snapshot.sourceIsStale, sourceDocument: snapshot.sourceDocument, failedResponse: snapshot.failedResponse, failureValuePolicy: snapshot.failureValuePolicy, fieldNotices: snapshot.fieldNotices)
    }
}
