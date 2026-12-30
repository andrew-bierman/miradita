import Foundation

/// Host resource categories supported by configurable alert thresholds.
public enum MetricKind: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case cpu
    case ram
    case disk
    case temperature

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cpu: "CPU"
        case .ram: "RAM"
        case .disk: "Disk"
        case .temperature: "Temperature"
        }
    }

    public var unit: String {
        switch self {
        case .cpu, .ram, .disk: "%"
        case .temperature: "°C"
        }
    }

    public var allowedRange: ClosedRange<Double> {
        switch self {
        case .cpu, .ram, .disk: 0...100
        case .temperature: 0...150
        }
    }

    public var step: Double { 5 }

    public var defaultRule: MetricThresholdRule {
        switch self {
        case .cpu: MetricThresholdRule(warning: 75, critical: 90, in: allowedRange)
        case .ram: MetricThresholdRule(warning: 80, critical: 95, in: allowedRange)
        case .disk: MetricThresholdRule(warning: 80, critical: 90, in: allowedRange)
        case .temperature: MetricThresholdRule(warning: 70, critical: 85, in: allowedRange)
        }
    }
}

/// Warning and critical bounds for a single metric, normalized so `warning <= critical`.
public struct MetricThresholdRule: Codable, Equatable, Hashable, Sendable {
    public var warning: Double
    public var critical: Double

    public init(warning: Double, critical: Double) {
        let normalizedWarning = warning.isFinite ? warning : 0
        let normalizedCritical = critical.isFinite ? critical : normalizedWarning
        self.warning = min(normalizedWarning, normalizedCritical)
        self.critical = max(normalizedWarning, normalizedCritical)
    }

    public init(warning: Double, critical: Double, in range: ClosedRange<Double>) {
        self.init(warning: warning, critical: critical)
        self = clamped(to: range)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedWarning = try container.decode(Double.self, forKey: .warning)
        let decodedCritical = try container.decode(Double.self, forKey: .critical)
        self.init(warning: decodedWarning, critical: decodedCritical)
    }

    /// Clamps both bounds into `range` while preserving `warning <= critical`.
    public func clamped(to range: ClosedRange<Double>) -> MetricThresholdRule {
        let clampedWarning = Self.clamp(warning, to: range, fallback: range.lowerBound)
        let clampedCritical = Self.clamp(critical, to: range, fallback: range.upperBound)
        return MetricThresholdRule(
            warning: min(clampedWarning, clampedCritical),
            critical: max(clampedWarning, clampedCritical)
        )
    }

    /// Evaluates a single measured value against this rule.
    /// Non-finite or missing values (or non-finite bounds) return `.unknown` rather than `.healthy` or `.critical`.
    public func evaluate(_ value: Double?) -> HealthState {
        guard let value, value.isFinite, warning.isFinite, critical.isFinite else { return .unknown }
        let lower = min(warning, critical)
        let upper = max(warning, critical)
        if value >= upper { return .critical }
        if value >= lower { return .warning }
        return .healthy
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Evaluation result for a single metric kind.
public struct MetricReadingEvaluation: Equatable, Identifiable, Sendable {
    public let kind: MetricKind
    public var id: MetricKind { kind }
    public let value: Double?
    public let state: HealthState
    public let rule: MetricThresholdRule

    public var summary: String {
        guard let value, value.isFinite else {
            return "\(kind.title) unavailable"
        }
        let formattedValue = value.formatted(.number.precision(.fractionLength(0...1)))
        switch state {
        case .healthy:
            return "\(kind.title) \(formattedValue)\(kind.unit)"
        case .warning:
            let limit = rule.warning.formatted(.number.precision(.fractionLength(0...1)))
            return "\(kind.title) \(formattedValue)\(kind.unit) (warning ≥ \(limit)\(kind.unit))"
        case .critical:
            let limit = rule.critical.formatted(.number.precision(.fractionLength(0...1)))
            return "\(kind.title) \(formattedValue)\(kind.unit) (critical ≥ \(limit)\(kind.unit))"
        case .unknown:
            return "\(kind.title) unavailable"
        }
    }
}

/// Aggregate evaluation across CPU, RAM, Disk, and Temperature.
public struct MetricThresholdEvaluation: Equatable, Sendable {
    public let overallState: HealthState
    public let readings: [MetricReadingEvaluation]
    public let summary: String

    public func reading(for kind: MetricKind) -> MetricReadingEvaluation? {
        let preferredIndex: Int
        switch kind {
        case .cpu: preferredIndex = 0
        case .ram: preferredIndex = 1
        case .disk: preferredIndex = 2
        case .temperature: preferredIndex = 3
        }
        if readings.indices.contains(preferredIndex), readings[preferredIndex].kind == kind {
            return readings[preferredIndex]
        }
        return readings.first { $0.kind == kind }
    }
}

/// Configurable CPU, RAM, Disk, and Temperature alert thresholds.
public struct MetricThresholds: Codable, Equatable, Hashable, Sendable {
    public var cpu: MetricThresholdRule
    public var ram: MetricThresholdRule
    public var disk: MetricThresholdRule
    public var temperature: MetricThresholdRule

    public static let defaults = MetricThresholds()

    public init(
        cpu: MetricThresholdRule = MetricKind.cpu.defaultRule,
        ram: MetricThresholdRule = MetricKind.ram.defaultRule,
        disk: MetricThresholdRule = MetricKind.disk.defaultRule,
        temperature: MetricThresholdRule = MetricKind.temperature.defaultRule
    ) {
        self.cpu = cpu.clamped(to: MetricKind.cpu.allowedRange)
        self.ram = ram.clamped(to: MetricKind.ram.allowedRange)
        self.disk = disk.clamped(to: MetricKind.disk.allowedRange)
        self.temperature = temperature.clamped(to: MetricKind.temperature.allowedRange)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let cpu = try container.decodeIfPresent(MetricThresholdRule.self, forKey: .cpu) ?? MetricKind.cpu.defaultRule
        let ram = try container.decodeIfPresent(MetricThresholdRule.self, forKey: .ram) ?? MetricKind.ram.defaultRule
        let disk = try container.decodeIfPresent(MetricThresholdRule.self, forKey: .disk) ?? MetricKind.disk.defaultRule
        let temperature = try container.decodeIfPresent(MetricThresholdRule.self, forKey: .temperature)
            ?? MetricKind.temperature.defaultRule
        self.init(cpu: cpu, ram: ram, disk: disk, temperature: temperature)
    }

    public subscript(kind: MetricKind) -> MetricThresholdRule {
        get { rule(for: kind) }
        set { setRule(newValue, for: kind) }
    }

    public func rule(for kind: MetricKind) -> MetricThresholdRule {
        switch kind {
        case .cpu: cpu.clamped(to: kind.allowedRange)
        case .ram: ram.clamped(to: kind.allowedRange)
        case .disk: disk.clamped(to: kind.allowedRange)
        case .temperature: temperature.clamped(to: kind.allowedRange)
        }
    }

    public mutating func setRule(_ rule: MetricThresholdRule, for kind: MetricKind) {
        let clamped = rule.clamped(to: kind.allowedRange)
        switch kind {
        case .cpu: cpu = clamped
        case .ram: ram = clamped
        case .disk: disk = clamped
        case .temperature: temperature = clamped
        }
    }

    public func validated() -> MetricThresholds {
        MetricThresholds(cpu: cpu, ram: ram, disk: disk, temperature: temperature)
    }

    public func evaluate(_ value: Double?, for kind: MetricKind) -> HealthState {
        rule(for: kind).evaluate(Self.sanitizedValue(value, for: kind))
    }

    public func evaluate(
        cpuPercent: Double? = nil,
        ramPercent: Double? = nil,
        diskPercent: Double? = nil,
        temperatureCelsius: Double? = nil
    ) -> MetricThresholdEvaluation {
        let cpuRule = rule(for: .cpu)
        let cpuValue = Self.sanitizedMetricValue(cpuPercent)
        let cpuState = cpuRule.evaluate(cpuValue)

        let ramRule = rule(for: .ram)
        let ramValue = Self.sanitizedMetricValue(ramPercent)
        let ramState = ramRule.evaluate(ramValue)

        let diskRule = rule(for: .disk)
        let diskValue = Self.sanitizedMetricValue(diskPercent)
        let diskState = diskRule.evaluate(diskValue)

        let tempRule = rule(for: .temperature)
        let tempValue = Self.sanitizedTemperature(temperatureCelsius)
        let tempState = tempRule.evaluate(tempValue)

        let readings = [
            MetricReadingEvaluation(kind: .cpu, value: cpuValue, state: cpuState, rule: cpuRule),
            MetricReadingEvaluation(kind: .ram, value: ramValue, state: ramState, rule: ramRule),
            MetricReadingEvaluation(kind: .disk, value: diskValue, state: diskState, rule: diskRule),
            MetricReadingEvaluation(kind: .temperature, value: tempValue, state: tempState, rule: tempRule),
        ]

        let overall: HealthState
        if cpuState == .critical || ramState == .critical || diskState == .critical || tempState == .critical {
            overall = .critical
        } else if cpuState == .warning || ramState == .warning || diskState == .warning || tempState == .warning {
            overall = .warning
        } else if cpuState == .healthy || ramState == .healthy || diskState == .healthy || tempState == .healthy {
            overall = .healthy
        } else {
            overall = .unknown
        }

        let summary = Self.makeSummary(overall: overall, readings: readings)
        return MetricThresholdEvaluation(overallState: overall, readings: readings, summary: summary)
    }

    public func evaluate(_ metrics: HostMetrics?, cpuPercent: Double? = nil) -> MetricThresholdEvaluation {
        guard let metrics else {
            return evaluate(cpuPercent: cpuPercent)
        }

        let resolvedCPU = Self.resolveCPUPercent(metrics, explicitCPU: cpuPercent)
        let resolvedRAM = Self.resolveRAMPercent(metrics)
        let resolvedDisk = Self.resolveDiskPercent(metrics)
        let resolvedTemp = Self.resolvePeakTemperature(metrics)

        return evaluate(
            cpuPercent: resolvedCPU,
            ramPercent: resolvedRAM,
            diskPercent: resolvedDisk,
            temperatureCelsius: resolvedTemp
        )
    }

    public func evaluate(_ snapshot: HostSnapshot) -> MetricThresholdEvaluation {
        let metrics = snapshot.metrics
        let resolvedCPU = Self.sanitizedMetricValue(snapshot.cpu) ?? metrics.flatMap { Self.resolveCPUPercent($0, explicitCPU: nil) }
        let resolvedRAM = Self.sanitizedMetricValue(snapshot.memory) ?? metrics.flatMap { Self.resolveRAMPercent($0) }
        let resolvedDisk = Self.sanitizedMetricValue(snapshot.disk) ?? metrics.flatMap { Self.resolveDiskPercent($0) }
        let resolvedTemp = metrics.flatMap { Self.resolvePeakTemperature($0) }

        return evaluate(
            cpuPercent: resolvedCPU,
            ramPercent: resolvedRAM,
            diskPercent: resolvedDisk,
            temperatureCelsius: resolvedTemp
        )
    }

    private static func sanitizedValue(_ value: Double?, for kind: MetricKind) -> Double? {
        switch kind {
        case .cpu, .ram, .disk:
            return sanitizedMetricValue(value)
        case .temperature:
            return sanitizedTemperature(value)
        }
    }

    private static func sanitizedMetricValue(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func sanitizedTemperature(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return value
    }

    private static func resolveCPUPercent(_ metrics: HostMetrics, explicitCPU: Double?) -> Double? {
        if let explicit = sanitizedMetricValue(explicitCPU) {
            return explicit
        }
        if let breakdown = metrics.cpuBreakdown, let idle = sanitizedMetricValue(breakdown.idlePercent) {
            return max(0, min(100, 100 - idle))
        }
        if let cores = metrics.cpuCoreUsagePercent {
            var sum = 0.0
            var count = 0
            for core in cores {
                if let valid = sanitizedMetricValue(core) {
                    sum += valid
                    count += 1
                }
            }
            if count > 0 {
                return sum / Double(count)
            }
        }
        return sanitizedMetricValue(metrics.maxCPUPercent)
    }

    private static func resolveRAMPercent(_ metrics: HostMetrics) -> Double? {
        guard let total = sanitizedMetricValue(metrics.memoryTotalBytes),
              total > 0,
              let used = sanitizedMetricValue(metrics.memoryUsedBytes) else {
            return nil
        }
        return (used / total) * 100
    }

    private static func resolveDiskPercent(_ metrics: HostMetrics) -> Double? {
        if let percent = sanitizedMetricValue(metrics.diskPercent) {
            return percent
        }
        guard let total = sanitizedMetricValue(metrics.diskTotalBytes),
              total > 0,
              let used = sanitizedMetricValue(metrics.diskUsedBytes) else {
            return nil
        }
        return (used / total) * 100
    }

    private static func resolvePeakTemperature(_ metrics: HostMetrics) -> Double? {
        var peak: Double?
        for value in metrics.temperaturesCelsius.values where value.isFinite {
            if let existing = peak {
                if value > existing { peak = value }
            } else {
                peak = value
            }
        }
        return peak
    }

    private static func makeSummary(overall: HealthState, readings: [MetricReadingEvaluation]) -> String {
        switch overall {
        case .healthy:
            return "All available metrics healthy"
        case .unknown:
            return "All metrics unavailable"
        case .warning, .critical:
            var result = ""
            for reading in readings where reading.state == .critical {
                if !result.isEmpty { result.append(" · ") }
                result.append(reading.summary)
            }
            for reading in readings where reading.state == .warning {
                if !result.isEmpty { result.append(" · ") }
                result.append(reading.summary)
            }
            if !result.isEmpty {
                return result
            }
            return readings.map(\.summary).joined(separator: " · ")
        }
    }
}
