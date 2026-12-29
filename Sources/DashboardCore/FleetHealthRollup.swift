import Foundation

/// Host resource dimensions aggregated across a fleet.
public enum FleetMetric: String, CaseIterable, Codable, Equatable, Hashable, Identifiable, Sendable {
    case cpu
    case memory
    case disk
    case temperature

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .disk: "Disk"
        case .temperature: "Temperature"
        }
    }

    public var unit: String {
        switch self {
        case .cpu, .memory, .disk: "%"
        case .temperature: "°C"
        }
    }
}

/// Tuning parameters for cross-host fleet rollups and z-score anomaly detection.
public struct FleetRollupConfiguration: Codable, Equatable, Sendable {
    public var staleAfter: TimeInterval
    public var warningZScore: Double
    public var criticalZScore: Double
    public var minimumAnomalySampleCount: Int
    public var targetAvailabilityPercent: Double
    public var warningUtilizationPercent: Double
    public var criticalUtilizationPercent: Double
    public var temperatureScaleMaximumCelsius: Double
    public var topHottestLimit: Int

    public static let `default` = FleetRollupConfiguration()

    public init(
        staleAfter: TimeInterval = 180,
        warningZScore: Double = 2.0,
        criticalZScore: Double = 3.0,
        minimumAnomalySampleCount: Int = 3,
        targetAvailabilityPercent: Double = 99.0,
        warningUtilizationPercent: Double = 80.0,
        criticalUtilizationPercent: Double = 95.0,
        temperatureScaleMaximumCelsius: Double = 100.0,
        topHottestLimit: Int = 5
    ) {
        self.staleAfter = staleAfter.isFinite ? max(0, staleAfter) : 180
        let safeWarnZ = warningZScore.isFinite ? max(0.5, warningZScore) : 2.0
        let safeCritZ = criticalZScore.isFinite ? max(safeWarnZ, criticalZScore) : max(safeWarnZ, 3.0)
        self.warningZScore = safeWarnZ
        self.criticalZScore = safeCritZ
        self.minimumAnomalySampleCount = max(3, minimumAnomalySampleCount)
        self.targetAvailabilityPercent = targetAvailabilityPercent.isFinite
            ? min(100, max(0, targetAvailabilityPercent))
            : 99.0
        let safeWarnUtil = warningUtilizationPercent.isFinite ? min(100, max(0, warningUtilizationPercent)) : 80.0
        let safeCritUtil = criticalUtilizationPercent.isFinite ? min(100, max(safeWarnUtil, criticalUtilizationPercent)) : max(safeWarnUtil, 95.0)
        self.warningUtilizationPercent = safeWarnUtil
        self.criticalUtilizationPercent = safeCritUtil
        self.temperatureScaleMaximumCelsius = temperatureScaleMaximumCelsius.isFinite && temperatureScaleMaximumCelsius > 0
            ? temperatureScaleMaximumCelsius
            : 100.0
        self.topHottestLimit = max(1, topHottestLimit)
    }
}

/// Descriptive utilization distribution for a metric across hosts.
public struct FleetUtilizationStats: Codable, Equatable, Sendable {
    public let sampleCount: Int
    public let average: Double
    public let minimum: Double
    public let maximum: Double
    public let median: Double
    public let p95: Double
    public let standardDeviation: Double

    public init(
        sampleCount: Int,
        average: Double,
        minimum: Double,
        maximum: Double,
        median: Double,
        p95: Double,
        standardDeviation: Double
    ) {
        self.sampleCount = sampleCount
        self.average = average
        self.minimum = minimum
        self.maximum = maximum
        self.median = median
        self.p95 = p95
        self.standardDeviation = standardDeviation
    }

    /// Computes distribution summary from finite input values; returns `nil` when no finite values exist.
    public static func compute(from values: [Double]) -> FleetUtilizationStats? {
        let finite = values.filter(\.isFinite)
        guard !finite.isEmpty else { return nil }

        var minimum = finite[0]
        var maximum = finite[0]
        var sum = 0.0
        for value in finite {
            if value < minimum { minimum = value }
            if value > maximum { maximum = value }
            sum += value
        }
        let count = finite.count
        let mean = sum / Double(count)

        var varianceSum = 0.0
        for value in finite {
            let delta = value - mean
            varianceSum += delta * delta
        }
        let stdDev = sqrt(max(0, varianceSum / Double(count)))

        let sorted = finite.sorted()
        return FleetUtilizationStats(
            sampleCount: count,
            average: mean,
            minimum: minimum,
            maximum: maximum,
            median: percentile(0.50, inSorted: sorted),
            p95: percentile(0.95, inSorted: sorted),
            standardDeviation: stdDev
        )
    }

    private static func percentile(_ quantile: Double, inSorted sorted: [Double]) -> Double {
        guard sorted.count > 1 else { return sorted[0] }
        let position = quantile * Double(sorted.count - 1)
        let lowerIndex = Int(floor(position))
        let upperIndex = Int(ceil(position))
        if lowerIndex == upperIndex { return sorted[lowerIndex] }
        let weight = position - Double(lowerIndex)
        return sorted[lowerIndex] * (1 - weight) + sorted[upperIndex] * weight
    }
}

/// Host entry ranked by composite thermal and resource pressure.
public struct RankedHost: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let state: HostState
    public let cpu: Double?
    public let memory: Double?
    public let disk: Double?
    public let peakTemperatureCelsius: Double?
    public let heatScore: Double
    public let dominantMetric: FleetMetric?

    public init(
        id: String,
        name: String,
        state: HostState,
        cpu: Double?,
        memory: Double?,
        disk: Double?,
        peakTemperatureCelsius: Double?,
        heatScore: Double,
        dominantMetric: FleetMetric?
    ) {
        self.id = id
        self.name = name
        self.state = state
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.peakTemperatureCelsius = peakTemperatureCelsius
        self.heatScore = heatScore
        self.dominantMetric = dominantMetric
    }
}

/// Availability and freshness breakdown across the fleet.
public struct FleetSLASummary: Codable, Equatable, Sendable {
    public let totalHosts: Int
    public let upHosts: Int
    public let downHosts: Int
    public let pausedHosts: Int
    public let pendingHosts: Int
    public let unknownHosts: Int
    public let staleHosts: Int
    public let freshUpHosts: Int

    /// Percentage of total hosts currently reporting `up`, or `nil` when `totalHosts == 0`.
    public var availabilityPercent: Double? {
        guard totalHosts > 0 else { return nil }
        return (Double(upHosts) / Double(totalHosts)) * 100.0
    }

    /// Percentage of total hosts that are both `up` and not stale, or `nil` when `totalHosts == 0`.
    public var freshAvailabilityPercent: Double? {
        guard totalHosts > 0 else { return nil }
        return (Double(freshUpHosts) / Double(totalHosts)) * 100.0
    }

    public init(
        totalHosts: Int,
        upHosts: Int,
        downHosts: Int,
        pausedHosts: Int,
        pendingHosts: Int,
        unknownHosts: Int,
        staleHosts: Int,
        freshUpHosts: Int
    ) {
        self.totalHosts = totalHosts
        self.upHosts = upHosts
        self.downHosts = downHosts
        self.pausedHosts = pausedHosts
        self.pendingHosts = pendingHosts
        self.unknownHosts = unknownHosts
        self.staleHosts = staleHosts
        self.freshUpHosts = freshUpHosts
    }

    /// Returns true if fleet availability meets or exceeds `targetPercent`.
    /// Empty fleets return `false` rather than claiming SLA compliance with zero evidence.
    public func meetsTarget(_ targetPercent: Double) -> Bool {
        guard let availabilityPercent, targetPercent.isFinite else { return false }
        return availabilityPercent >= targetPercent
    }
}

/// Z-score statistical anomaly detected either against peer hosts or a host's own history.
public struct MetricAnomaly: Identifiable, Equatable, Sendable {
    public enum Scope: String, Codable, Equatable, Hashable, Sendable {
        case fleetPeer
        case hostHistory
    }

    public enum Direction: String, Codable, Equatable, Hashable, Sendable {
        case spike
        case drop
    }

    public var id: String { "\(scope.rawValue):\(hostID):\(metric.rawValue)" }
    public let hostID: String
    public let hostName: String
    public let metric: FleetMetric
    public let scope: Scope
    public let direction: Direction
    public let observedValue: Double
    public let baselineMean: Double
    public let baselineStdDev: Double
    public let zScore: Double
    public let severity: HealthState

    public init(
        hostID: String,
        hostName: String,
        metric: FleetMetric,
        scope: Scope,
        direction: Direction,
        observedValue: Double,
        baselineMean: Double,
        baselineStdDev: Double,
        zScore: Double,
        severity: HealthState
    ) {
        self.hostID = hostID
        self.hostName = hostName
        self.metric = metric
        self.scope = scope
        self.direction = direction
        self.observedValue = observedValue
        self.baselineMean = baselineMean
        self.baselineStdDev = baselineStdDev
        self.zScore = zScore
        self.severity = severity
    }
}

/// Cross-host fleet rollup combining aggregate utilization, hottest-host ranking, SLA uptime, and z-score anomalies.
public struct FleetHealthRollup: Equatable, Sendable {
    public let evaluatedAt: Date
    public let sla: FleetSLASummary
    public let cpu: FleetUtilizationStats?
    public let memory: FleetUtilizationStats?
    public let disk: FleetUtilizationStats?
    public let temperature: FleetUtilizationStats?
    public let hottestHosts: [RankedHost]
    public let anomalies: [MetricAnomaly]
    public let overallState: HealthState
    public let summary: String

    private static let stdDevEpsilon = 1e-6

    public init(
        evaluatedAt: Date,
        sla: FleetSLASummary,
        cpu: FleetUtilizationStats?,
        memory: FleetUtilizationStats?,
        disk: FleetUtilizationStats?,
        temperature: FleetUtilizationStats?,
        hottestHosts: [RankedHost],
        anomalies: [MetricAnomaly],
        overallState: HealthState,
        summary: String
    ) {
        self.evaluatedAt = evaluatedAt
        self.sla = sla
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.temperature = temperature
        self.hottestHosts = hottestHosts
        self.anomalies = anomalies
        self.overallState = overallState
        self.summary = summary
    }

    public static func compute(
        hosts: [HostSnapshot],
        at now: Date = Date(),
        configuration: FleetRollupConfiguration = .default
    ) -> FleetHealthRollup {
        var upCount = 0
        var downCount = 0
        var pausedCount = 0
        var pendingCount = 0
        var unknownCount = 0
        var staleCount = 0
        var freshUpCount = 0

        var cpuValues: [Double] = []
        var memoryValues: [Double] = []
        var diskValues: [Double] = []
        var tempValues: [Double] = []
        cpuValues.reserveCapacity(hosts.count)
        memoryValues.reserveCapacity(hosts.count)
        diskValues.reserveCapacity(hosts.count)
        tempValues.reserveCapacity(hosts.count)

        var ranked: [RankedHost] = []
        ranked.reserveCapacity(hosts.count)

        for host in hosts {
            let isStale = isHostStale(host, at: now, staleAfter: configuration.staleAfter)
            if isStale { staleCount += 1 }

            switch host.state {
            case .up:
                upCount += 1
                if !isStale { freshUpCount += 1 }
            case .down:
                downCount += 1
            case .paused:
                pausedCount += 1
            case .pending:
                pendingCount += 1
            case .unknown:
                unknownCount += 1
            }

            let resolvedCPU = resolveCPU(host)
            let resolvedMem = resolveMemory(host)
            let resolvedDisk = resolveDisk(host)
            let resolvedTemp = resolvePeakTemperature(host)

            if let resolvedCPU { cpuValues.append(resolvedCPU) }
            if let resolvedMem { memoryValues.append(resolvedMem) }
            if let resolvedDisk { diskValues.append(resolvedDisk) }
            if let resolvedTemp { tempValues.append(resolvedTemp) }

            let (heatScore, dominantMetric) = computeHeatScore(
                cpu: resolvedCPU,
                memory: resolvedMem,
                disk: resolvedDisk,
                temperatureCelsius: resolvedTemp,
                tempScaleMax: configuration.temperatureScaleMaximumCelsius
            )

            ranked.append(RankedHost(
                id: host.id,
                name: host.name,
                state: host.state,
                cpu: resolvedCPU,
                memory: resolvedMem,
                disk: resolvedDisk,
                peakTemperatureCelsius: resolvedTemp,
                heatScore: heatScore,
                dominantMetric: dominantMetric
            ))
        }

        let sla = FleetSLASummary(
            totalHosts: hosts.count,
            upHosts: upCount,
            downHosts: downCount,
            pausedHosts: pausedCount,
            pendingHosts: pendingCount,
            unknownHosts: unknownCount,
            staleHosts: staleCount,
            freshUpHosts: freshUpCount
        )

        let cpuStats = FleetUtilizationStats.compute(from: cpuValues)
        let memStats = FleetUtilizationStats.compute(from: memoryValues)
        let diskStats = FleetUtilizationStats.compute(from: diskValues)
        let tempStats = FleetUtilizationStats.compute(from: tempValues)

        ranked.sort { lhs, rhs in
            if lhs.heatScore != rhs.heatScore { return lhs.heatScore > rhs.heatScore }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.id < rhs.id
        }
        let hottestHosts = Array(ranked.prefix(configuration.topHottestLimit))

        var anomalies = detectCrossHostAnomalies(hosts: hosts, configuration: configuration)
        for host in hosts {
            anomalies.append(contentsOf: detectHistoricalAnomalies(for: host, configuration: configuration))
        }
        anomalies.sort { lhs, rhs in
            let lhsAbs = abs(lhs.zScore)
            let rhsAbs = abs(rhs.zScore)
            if lhsAbs != rhsAbs { return lhsAbs > rhsAbs }
            if lhs.hostID != rhs.hostID { return lhs.hostID < rhs.hostID }
            if lhs.metric.rawValue != rhs.metric.rawValue { return lhs.metric.rawValue < rhs.metric.rawValue }
            return lhs.scope.rawValue < rhs.scope.rawValue
        }

        let overall = determineOverallState(
            sla: sla,
            cpu: cpuStats,
            memory: memStats,
            disk: diskStats,
            anomalies: anomalies,
            configuration: configuration
        )
        let summary = makeSummary(
            sla: sla,
            hottest: hottestHosts.first,
            anomalies: anomalies,
            overall: overall
        )

        return FleetHealthRollup(
            evaluatedAt: now,
            sla: sla,
            cpu: cpuStats,
            memory: memStats,
            disk: diskStats,
            temperature: tempStats,
            hottestHosts: hottestHosts,
            anomalies: anomalies,
            overallState: overall,
            summary: summary
        )
    }

    /// Detects cross-host peer z-score anomalies across CPU, Memory, Disk, and Temperature.
    public static func detectCrossHostAnomalies(
        hosts: [HostSnapshot],
        configuration: FleetRollupConfiguration = .default
    ) -> [MetricAnomaly] {
        var detected: [MetricAnomaly] = []

        for metric in FleetMetric.allCases {
            var readings: [(host: HostSnapshot, value: Double)] = []
            readings.reserveCapacity(hosts.count)
            for host in hosts {
                if let value = value(of: metric, for: host) {
                    readings.append((host, value))
                }
            }
            guard readings.count >= configuration.minimumAnomalySampleCount else { continue }
            guard let stats = FleetUtilizationStats.compute(from: readings.map(\.value)),
                  stats.standardDeviation > stdDevEpsilon else { continue }

            for (host, observed) in readings {
                let zScore = (observed - stats.average) / stats.standardDeviation
                let absZ = abs(zScore)
                guard absZ >= configuration.warningZScore else { continue }
                let severity: HealthState = absZ >= configuration.criticalZScore ? .critical : .warning
                let direction: MetricAnomaly.Direction = zScore >= 0 ? .spike : .drop
                detected.append(MetricAnomaly(
                    hostID: host.id,
                    hostName: host.name,
                    metric: metric,
                    scope: .fleetPeer,
                    direction: direction,
                    observedValue: observed,
                    baselineMean: stats.average,
                    baselineStdDev: stats.standardDeviation,
                    zScore: zScore,
                    severity: severity
                ))
            }
        }
        return detected
    }

    /// Detects z-score anomalies on a single host by comparing its latest reading against its own `history`.
    public static func detectHistoricalAnomalies(
        for host: HostSnapshot,
        configuration: FleetRollupConfiguration = .default
    ) -> [MetricAnomaly] {
        guard host.history.count >= configuration.minimumAnomalySampleCount else { return [] }
        var detected: [MetricAnomaly] = []

        let seriesByMetric: [(FleetMetric, Double?, [Double])] = [
            (.cpu, resolveCPU(host), host.history.compactMap { nonNegativeFinite($0.cpu) }),
            (.memory, resolveMemory(host), host.history.compactMap { nonNegativeFinite($0.memory) }),
            (.temperature, resolvePeakTemperature(host), host.history.compactMap { point in
                point.metrics?.temperaturesCelsius.values.filter(\.isFinite).max()
            }),
        ]

        for (metric, current, baseline) in seriesByMetric {
            guard let current, baseline.count >= configuration.minimumAnomalySampleCount else { continue }
            guard let stats = FleetUtilizationStats.compute(from: baseline),
                  stats.standardDeviation > stdDevEpsilon else { continue }

            let zScore = (current - stats.average) / stats.standardDeviation
            let absZ = abs(zScore)
            guard absZ >= configuration.warningZScore else { continue }
            let severity: HealthState = absZ >= configuration.criticalZScore ? .critical : .warning
            let direction: MetricAnomaly.Direction = zScore >= 0 ? .spike : .drop

            detected.append(MetricAnomaly(
                hostID: host.id,
                hostName: host.name,
                metric: metric,
                scope: .hostHistory,
                direction: direction,
                observedValue: current,
                baselineMean: stats.average,
                baselineStdDev: stats.standardDeviation,
                zScore: zScore,
                severity: severity
            ))
        }
        return detected
    }

    /// Projects this rollup into Miradita provider-neutral `Statistic` items.
    public func toStatistics() -> [Statistic] {
        var items: [Statistic] = [
            Statistic(
                id: "fleet-availability",
                label: "Fleet SLA",
                value: sla.availabilityPercent.map { .number($0) } ?? .missing,
                unit: "%"
            ),
            Statistic(
                id: "fleet-hosts-up",
                label: "Hosts Up",
                value: .number(Double(sla.upHosts)),
                unit: "/ \(sla.totalHosts)"
            ),
            Statistic(
                id: "fleet-cpu-avg",
                label: "Fleet CPU Avg",
                value: cpu.map { .number($0.average) } ?? .missing,
                unit: "%"
            ),
            Statistic(
                id: "fleet-memory-avg",
                label: "Fleet Memory Avg",
                value: memory.map { .number($0.average) } ?? .missing,
                unit: "%"
            ),
            Statistic(
                id: "fleet-anomalies",
                label: "Anomalies",
                value: .number(Double(anomalies.count)),
                unit: ""
            ),
        ]
        if let disk {
            items.append(Statistic(
                id: "fleet-disk-avg",
                label: "Fleet Disk Avg",
                value: .number(disk.average),
                unit: "%"
            ))
        }
        return items
    }

    /// Projects fleet status and active anomalies into Miradita `HealthItem` entries.
    public func toHealthItems() -> [HealthItem] {
        var items: [HealthItem] = [
            HealthItem(
                id: "fleet-overall",
                title: "Fleet Health",
                detail: summary,
                state: overallState
            )
        ]
        let posix = Locale(identifier: "en_US_POSIX")
        for anomaly in anomalies {
            let zFormatted = String(format: "%.1f", locale: posix, abs(anomaly.zScore))
            let verb = anomaly.direction == .spike ? "spike" : "drop"
            items.append(HealthItem(
                id: anomaly.id,
                title: "\(anomaly.hostName) \(anomaly.metric.title)",
                detail: "\(verb) (z=\(zFormatted))",
                state: anomaly.severity
            ))
        }
        return items
    }

    // MARK: - Helpers

    private static func isHostStale(_ host: HostSnapshot, at now: Date, staleAfter: TimeInterval) -> Bool {
        guard let sampledAt = host.sampledAt else { return true }
        return now.timeIntervalSince(sampledAt) > staleAfter
    }

    private static func nonNegativeFinite(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func resolveCPU(_ host: HostSnapshot) -> Double? {
        if let cpu = nonNegativeFinite(host.cpu) { return cpu }
        if let breakdown = host.metrics?.cpuBreakdown, let idle = nonNegativeFinite(breakdown.idlePercent) {
            return min(100, max(0, 100 - idle))
        }
        if let cores = host.metrics?.cpuCoreUsagePercent {
            let valid = cores.compactMap { nonNegativeFinite($0) }
            if !valid.isEmpty {
                return valid.reduce(0, +) / Double(valid.count)
            }
        }
        return nonNegativeFinite(host.metrics?.maxCPUPercent)
    }

    private static func resolveMemory(_ host: HostSnapshot) -> Double? {
        if let memory = nonNegativeFinite(host.memory) { return memory }
        guard let total = nonNegativeFinite(host.metrics?.memoryTotalBytes),
              total > 0,
              let used = nonNegativeFinite(host.metrics?.memoryUsedBytes) else {
            return nil
        }
        return (used / total) * 100.0
    }

    private static func resolveDisk(_ host: HostSnapshot) -> Double? {
        if let disk = nonNegativeFinite(host.disk) { return disk }
        if let percent = nonNegativeFinite(host.metrics?.diskPercent) { return percent }
        guard let total = nonNegativeFinite(host.metrics?.diskTotalBytes),
              total > 0,
              let used = nonNegativeFinite(host.metrics?.diskUsedBytes) else {
            return nil
        }
        return (used / total) * 100.0
    }

    private static func resolvePeakTemperature(_ host: HostSnapshot) -> Double? {
        host.metrics?.temperaturesCelsius.values.filter(\.isFinite).max()
    }

    private static func value(of metric: FleetMetric, for host: HostSnapshot) -> Double? {
        switch metric {
        case .cpu: resolveCPU(host)
        case .memory: resolveMemory(host)
        case .disk: resolveDisk(host)
        case .temperature: resolvePeakTemperature(host)
        }
    }

    private static func computeHeatScore(
        cpu: Double?,
        memory: Double?,
        disk: Double?,
        temperatureCelsius: Double?,
        tempScaleMax: Double
    ) -> (score: Double, dominant: FleetMetric?) {
        let weightedComponents: [(FleetMetric, Double?, Double)] = [
            (.cpu, cpu, 0.40),
            (.memory, memory, 0.30),
            (.disk, disk, 0.15),
            (.temperature, temperatureCelsius.map { max(0, ($0 / tempScaleMax) * 100.0) }, 0.15),
        ]

        var weightedSum = 0.0
        var totalWeight = 0.0
        var dominantMetric: FleetMetric?
        var dominantValue = -Double.infinity

        for (metric, normalized, weight) in weightedComponents {
            guard let normalized, normalized.isFinite else { continue }
            weightedSum += normalized * weight
            totalWeight += weight
            if normalized > dominantValue {
                dominantValue = normalized
                dominantMetric = metric
            }
        }

        guard totalWeight > 0 else { return (0, nil) }
        return (weightedSum / totalWeight, dominantMetric)
    }

    private static func determineOverallState(
        sla: FleetSLASummary,
        cpu: FleetUtilizationStats?,
        memory: FleetUtilizationStats?,
        disk: FleetUtilizationStats?,
        anomalies: [MetricAnomaly],
        configuration: FleetRollupConfiguration
    ) -> HealthState {
        guard sla.totalHosts > 0 else { return .unknown }

        if sla.downHosts > 0 || anomalies.contains(where: { $0.severity == .critical }) {
            return .critical
        }
        if let maxUtil = [cpu?.maximum, memory?.maximum, disk?.maximum].compactMap({ $0 }).max(),
           maxUtil >= configuration.criticalUtilizationPercent {
            return .critical
        }

        if sla.staleHosts > 0 || sla.pausedHosts > 0 || sla.pendingHosts > 0 || sla.unknownHosts > 0 {
            return .warning
        }
        if let avail = sla.availabilityPercent, avail < configuration.targetAvailabilityPercent {
            return .warning
        }
        if anomalies.contains(where: { $0.severity == .warning }) {
            return .warning
        }
        if let maxUtil = [cpu?.maximum, memory?.maximum, disk?.maximum].compactMap({ $0 }).max(),
           maxUtil >= configuration.warningUtilizationPercent {
            return .warning
        }
        return .healthy
    }

    private static func makeSummary(
        sla: FleetSLASummary,
        hottest: RankedHost?,
        anomalies: [MetricAnomaly],
        overall: HealthState
    ) -> String {
        guard sla.totalHosts > 0 else { return "No hosts in fleet" }

        let posix = Locale(identifier: "en_US_POSIX")
        var parts: [String] = ["\(sla.upHosts)/\(sla.totalHosts) up"]
        if sla.downHosts > 0 {
            parts.append("\(sla.downHosts) down")
        }
        if sla.staleHosts > 0 {
            parts.append("\(sla.staleHosts) stale")
        }
        if !anomalies.isEmpty {
            parts.append("\(anomalies.count) \(anomalies.count == 1 ? "anomaly" : "anomalies")")
        }
        if let hottest, hottest.heatScore > 0 {
            let formattedScore = String(format: "%.0f", locale: posix, hottest.heatScore)
            parts.append("hottest \(hottest.name) (\(formattedScore))")
        }
        if overall == .healthy && parts.count == 1 {
            parts.append("all healthy")
        }
        return parts.joined(separator: " · ")
    }
}
