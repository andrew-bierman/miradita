import Foundation

public enum SourceProvenance: String, Codable, Sendable { case live, fixture }

/// App-owned presentation configuration, separate from backend responses and refresh state.
public struct WidgetConfig: Identifiable, Sendable {
    public enum Family: String, Sendable { case metrics, statistics, list, health, gauges, timeSeries, unsupported }
    public let id: String
    public let title: String
    public let family: Family
    public let source: String
    public let provenance: SourceProvenance
    public let staleAfter: TimeInterval
    public init(id: String, title: String, family: Family, source: String, staleAfter: TimeInterval = 180, provenance: SourceProvenance = .live) {
        self.id = id; self.title = title; self.family = family; self.source = source
        self.provenance = provenance
        self.staleAfter = staleAfter.isFinite ? max(0, staleAfter) : 0
    }
}
public enum StatisticValue: Sendable, Equatable, Decodable {
    case number(Double), text(String), boolean(Bool), missing
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .missing }
        else if let value = try? container.decode(Bool.self) { self = .boolean(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else { self = .text(try container.decode(String.self)) }
    }
    public var displayText: String {
        switch self {
        case .number(let value): value.formatted(.number.precision(.fractionLength(0...1)))
        case .text(let value): value
        case .boolean(let value): value ? "Yes" : "No"
        case .missing: "Unavailable"
        }
    }
}
public struct Statistic: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let value: StatisticValue
    public let unit: String
    public init(id: String, label: String, value: StatisticValue, unit: String) {
        self.id = id; self.label = label; self.value = value; self.unit = unit
    }
}
public struct StatusItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let state: String
    public init(id: String, title: String, detail: String, state: String) {
        self.id = id; self.title = title; self.detail = detail; self.state = state
    }
}
public enum HealthState: String, Codable, Sendable { case healthy, warning, critical, unknown }
public struct HealthItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    public let state: HealthState
    public init(id: String, title: String, detail: String, state: HealthState) {
        self.id = id; self.title = title; self.detail = detail; self.state = state
    }
}
public struct GaugeRange: Codable, Hashable, Sendable {
    public var minimum: Double
    public var maximum: Double
    public init(minimum: Double, maximum: Double) { self.minimum = minimum; self.maximum = maximum }
    public var isValid: Bool { minimum.isFinite && maximum.isFinite && maximum > minimum && (maximum - minimum).isFinite }
}
public struct GaugeItem: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let value: Double?
    public let unit: String
    public let minimum: Double
    public let maximum: Double
    public init(id: String, title: String, value: Double?, unit: String, minimum: Double, maximum: Double) {
        self.id = id; self.title = title; self.value = value.flatMap { $0.isFinite ? $0 : nil }
        self.unit = unit; self.minimum = minimum; self.maximum = maximum
    }
    /// Only the visual fill is clamped; the measured value remains available to display.
    public var fraction: Double? {
        guard let value, GaugeRange(minimum: minimum, maximum: maximum).isValid else { return nil }
        if value <= minimum { return 0 }
        if value >= maximum { return 1 }
        return (value - minimum) / (maximum - minimum)
    }
}
public enum WidgetValue: Sendable {
    case metrics([HostSnapshot]), statistics([Statistic]), list([StatusItem]), health([HealthItem]), gauges([GaugeItem]), timeSeries([TimeSeriesItem]), unsupported(String)
    public var family: WidgetConfig.Family {
        switch self {
        case .metrics: .metrics
        case .statistics: .statistics
        case .list: .list
        case .health: .health
        case .gauges: .gauges
        case .timeSeries: .timeSeries
        case .unsupported: .unsupported
        }
    }
}
public enum WidgetIssue: String, Sendable { case unavailable, authentication, unsupported }
/// Latest refresh failure is separate from the last successful measurement.
public struct WidgetFailedResponse: Sendable {
    public let issue: WidgetIssue
    public let reason: String?
    public let document: SourceDocument?
    public let receivedAt: Date
    public let source: String
}

public enum FailureValuePolicy: Sendable { case preserveProvided, retainLastSuccessful }

public struct WidgetSnapshot: Identifiable, Sendable {
    public var id: String { config.id }
    public let config: WidgetConfig
    public let value: WidgetValue
    /// Source timestamp (measurement or provider cache-fetch time), never local download time.
    public let sampledAt: Date?
    public let issue: WidgetIssue?
    public let sourceIsStale: Bool
    public let sourceDocument: SourceDocument?
    public let fieldNotices: [String: String]
    public let failureValuePolicy: FailureValuePolicy
    public let failedResponse: WidgetFailedResponse?
    public init(config: WidgetConfig, value: WidgetValue, sampledAt: Date?, issue: WidgetIssue? = nil, sourceIsStale: Bool = false, sourceDocument: SourceDocument? = nil, failedResponse: WidgetFailedResponse? = nil, failureValuePolicy: FailureValuePolicy = .preserveProvided, fieldNotices: [String: String] = [:]) {
        self.config = config
        self.sourceIsStale = sourceIsStale
        self.sourceDocument = sourceDocument
        self.fieldNotices = fieldNotices
        self.failureValuePolicy = failureValuePolicy
        self.failedResponse = failedResponse
        if value.family != config.family {
            self.value = .unsupported("Unsupported value for \(config.title)")
            self.issue = .unsupported
        } else {
            self.value = value; self.issue = issue
        }
        self.sampledAt = sampledAt
    }
    public func isStale(at now: Date) -> Bool {
        guard !sourceIsStale, let sampledAt else { return true }
        let age = now.timeIntervalSince(sampledAt)
        return age < -60 || age >= config.staleAfter
    }
    /// A failed refresh keeps last-known values and measurement time, scoped to this card.
    public func failing(_ issue: WidgetIssue, receivedAt: Date = Date()) -> WidgetSnapshot {
        WidgetSnapshot(config: config, value: value, sampledAt: sampledAt, issue: issue,
            sourceIsStale: sourceIsStale, sourceDocument: sourceDocument,
            failedResponse: sampledAt == nil ? failedResponse : .init(issue: issue, reason: nil,
                document: nil, receivedAt: receivedAt, source: config.source),
            failureValuePolicy: failureValuePolicy, fieldNotices: fieldNotices)
    }
    public func retainingSample(after response: WidgetSnapshot, receivedAt: Date) -> WidgetSnapshot {
        guard let issue = response.issue else { return response }
        let reason: String?
        if case .unsupported(let description) = response.value { reason = description } else { reason = nil }
        return WidgetSnapshot(config: config, value: value, sampledAt: sampledAt, issue: issue,
            sourceIsStale: sourceIsStale, sourceDocument: sourceDocument,
            failedResponse: .init(issue: issue, reason: reason, document: response.sourceDocument,
                receivedAt: receivedAt, source: response.config.source), failureValuePolicy: failureValuePolicy, fieldNotices: fieldNotices)
    }
    public func refreshed(value: WidgetValue, sampledAt: Date) -> WidgetSnapshot {
        WidgetSnapshot(config: config, value: value, sampledAt: sampledAt)
    }
}
public enum WidgetFixtures {
    /// Deliberately invented values for a reversible presentation demo. No requests or persistence.
    public static func healthySamples(now: Date) -> [WidgetSnapshot] {
        func sample(_ id: String, _ title: String, _ value: WidgetValue) -> WidgetSnapshot {
            WidgetSnapshot(config: .init(id: id, title: title, family: value.family,
                source: "Synthetic examples — not actual services or agent tasks", provenance: .fixture),
                value: value, sampledAt: now)
        }
        return [
            sample("demo-queue", "Queue statistics", .statistics([
                .init(id: "pending", label: "Pending", value: .number(12), unit: "jobs"),
                .init(id: "completed", label: "Completed", value: .number(248), unit: "jobs")])),
            sample("demo-workers", "Workers", .list([
                .init(id: "worker-a", title: "Example worker A", detail: "Synthetic processing status", state: "Processing"),
                .init(id: "worker-b", title: "Example worker B", detail: "Synthetic ready status", state: "Ready")])),
            sample("demo-health", "Service health", .health([
                .init(id: "gateway", title: "Example gateway", detail: "Synthetic successful check", state: .healthy),
                .init(id: "storage", title: "Example storage", detail: "Synthetic successful check", state: .healthy)])),
            sample("demo-capacity", "Capacity", .gauges([
                .init(id: "disk", title: "Example disk usage", value: 42, unit: "%", minimum: 0, maximum: 100),
                .init(id: "memory", title: "Example memory usage", value: 63, unit: "%", minimum: 0, maximum: 100)])),
            sample("demo-activity", "Agent activity examples", .list([
                .init(id: "agent-a", title: "Example agent A", detail: "Invented task: organize a sample library", state: "Running example"),
                .init(id: "agent-b", title: "Example agent B", detail: "Invented task: review sample data", state: "Idle example")])),
            sample("demo-series", "Synthetic history", .timeSeries([
                .init(id: "throughput", title: "Example throughput", unit: "jobs/min", points:
                    [8.0, 12, 10, 18, 16, 24].enumerated().map { index, value in
                        TimeSeriesPoint(date: now.addingTimeInterval(Double(index - 5) * 60), value: value)
                    })]))
        ]
    }
    /// Synthetic provider examples, not recorded Homarr payloads or live connected services.
    public static func samples(now: Date) -> [WidgetSnapshot] {
        let statistics = HomarrStatisticsExamples.samples(now: now)
        let list = WidgetSnapshot(config: .init(id: "services", title: "Services", family: .list, source: "Status fixture", provenance: .fixture), value: .list([
            .init(id: "queue", title: "Queue", detail: "Example only", state: "Unknown"),
            .init(id: "worker", title: "Worker", detail: "Example only", state: "Idle")
        ]), sampledAt: now)
        let host = HostSnapshot(id: "example", name: "Example host", status: "up", sampledAt: now, cpu: 24, memory: 48, disk: 32, bytesPerSecond: 1048576, history: [MetricPoint(date: now.addingTimeInterval(-60), cpu: 18, memory: 47), MetricPoint(date: now, cpu: 24, memory: 48)])
        let metrics = WidgetSnapshot(config: .init(id: "metrics", title: "Computer", family: .metrics, source: "Beszel fixture", provenance: .fixture), value: .metrics([host]), sampledAt: now)
        let unknown = WidgetSnapshot(config: .init(id: "unknown", title: "Unsupported widget", family: .unsupported, source: "Board fixture", provenance: .fixture), value: .unsupported("This widget has no native view yet."), sampledAt: nil, issue: .unsupported)
        let outage = WidgetSnapshot(config: .init(id: "outage", title: "Unavailable service", family: .statistics, source: "Outage fixture", provenance: .fixture), value: .statistics([]), sampledAt: now.addingTimeInterval(-600), issue: .unavailable)
        let revoked = WidgetSnapshot(config: .init(id: "revoked", title: "Connection required", family: .list, source: "Revoked auth fixture", provenance: .fixture), value: .list([]), sampledAt: nil, issue: .authentication)
        return [metrics] + statistics + [list, unknown, outage, revoked]
    }
}
