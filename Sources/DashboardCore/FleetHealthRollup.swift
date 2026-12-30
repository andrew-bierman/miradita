import Foundation

/// Utilization dimension tracked in cross-host fleet rollups and anomaly checks.
public enum FleetUtilizationMetric: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case cpu
    case memory
    case disk
}

/// Summary statistics for a single utilization dimension across reporting hosts.
public struct FleetMetricAggregate: Equatable, Sendable {
    public let average: Double
    public let minimum: Double
    public let maximum: Double
    public let sampleCount: Int

    public init(average: Double, minimum: Double, maximum: Double, sampleCount: Int) {
        self.average = average
        self.minimum = minimum
        self.maximum = maximum
        self.sampleCount = sampleCount
    }
}

/// A host ranked by composite utilization heat across CPU, memory, and disk.
public struct FleetHostRanking: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let state: HostState
    public let isStale: Bool
    public let score: Double
    public let peakMetric: FleetUtilizationMetric
    public let peakPercent: Double
    public let cpu: Double?
    public let memory: Double?
    public let disk: Double?

    public init(
        id: String,
        name: String,
        state: HostState,
        isStale: Bool,
        score: Double,
        peakMetric: FleetUtilizationMetric,
        peakPercent: Double,
        cpu: Double?,
        memory: Double?,
        disk: Double?
    ) {
        self.id = id
        self.name = name
        self.state = state
        self.isStale = isStale
        self.score = score
        self.peakMetric = peakMetric
        self.peakPercent = peakPercent
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
    }
}

/// A host utilization reading that diverges from the fleet mean beyond the configured z-score threshold.
public struct FleetUtilizationAnomaly: Identifiable, Equatable, Sendable {
    public var id: String { "\(hostID):\(metric.rawValue)" }
    public let hostID: String
    public let hostName: String
    public let metric: FleetUtilizationMetric
    public let value: Double
    public let fleetMean: Double
    public let fleetStandardDeviation: Double
    public let zScore: Double

    public init(
        hostID: String,
        hostName: String,
        metric: FleetUtilizationMetric,
        value: Double,
        fleetMean: Double,
        fleetStandardDeviation: Double,
        zScore: Double
    ) {
        self.hostID = hostID
        self.hostName = hostName
        self.metric = metric
        self.value = value
        self.fleetMean = fleetMean
        self.fleetStandardDeviation = fleetStandardDeviation
        self.zScore = zScore
    }
}

/// Cross-host fleet analytics: aggregate utilization, hottest-host ranking, availability SLA, and z-score anomaly detection.
public struct FleetHealthRollup: Equatable, Sendable {
    public let totalHosts: Int
    public let upHosts: Int
    public let downHosts: Int
    public let pausedHosts: Int
    public let pendingHosts: Int
    public let unknownHosts: Int
    public let staleHosts: Int
    public let healthyHosts: Int
    /// Percentage of total hosts currently reporting `.up` (`0...100`), or `nil` when the fleet is empty.
    public let availabilityPercent: Double?
    /// Percentage of total hosts currently `.up` and non-stale at `now` (`0...100`), or `nil` when empty.
    public let healthyAvailabilityPercent: Double?
    public let cpu: FleetMetricAggregate?
    public let memory: FleetMetricAggregate?
    public let disk: FleetMetricAggregate?
    public let totalNetworkBytesPerSecond: Double?
    public let hottestHosts: [FleetHostRanking]
    public let anomalies: [FleetUtilizationAnomaly]

    public init(
        totalHosts: Int,
        upHosts: Int,
        downHosts: Int,
        pausedHosts: Int,
        pendingHosts: Int,
        unknownHosts: Int,
        staleHosts: Int,
        healthyHosts: Int,
        availabilityPercent: Double?,
        healthyAvailabilityPercent: Double?,
        cpu: FleetMetricAggregate?,
        memory: FleetMetricAggregate?,
        disk: FleetMetricAggregate?,
        totalNetworkBytesPerSecond: Double?,
        hottestHosts: [FleetHostRanking],
        anomalies: [FleetUtilizationAnomaly]
    ) {
        self.totalHosts = totalHosts
        self.upHosts = upHosts
        self.downHosts = downHosts
        self.pausedHosts = pausedHosts
        self.pendingHosts = pendingHosts
        self.unknownHosts = unknownHosts
        self.staleHosts = staleHosts
        self.healthyHosts = healthyHosts
        self.availabilityPercent = availabilityPercent
        self.healthyAvailabilityPercent = healthyAvailabilityPercent
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.totalNetworkBytesPerSecond = totalNetworkBytesPerSecond
        self.hottestHosts = hottestHosts
        self.anomalies = anomalies
    }

    public func topHottestHosts(limit: Int) -> [FleetHostRanking] {
        Array(hottestHosts.prefix(max(0, limit)))
    }

    public static func compute(
        hosts: [HostSnapshot],
        now: Date,
        zScoreThreshold: Double = 2.0,
        minimumPopulationForAnomalies: Int = 3
    ) -> FleetHealthRollup {
        var upHosts = 0
        var downHosts = 0
        var pausedHosts = 0
        var pendingHosts = 0
        var unknownHosts = 0
        var staleHosts = 0
        var healthyHosts = 0

        var cpuStats = MetricAccumulator()
        var memoryStats = MetricAccumulator()
        var diskStats = MetricAccumulator()

        var networkSum = 0.0
        var hasNetworkSample = false

        var rankings: [FleetHostRanking] = []
        rankings.reserveCapacity(hosts.count)

        for host in hosts {
            let state = host.state
            let isStale = host.isStale(at: now)
            switch state {
            case .up: upHosts += 1
            case .down: downHosts += 1
            case .paused: pausedHosts += 1
            case .pending: pendingHosts += 1
            case .unknown: unknownHosts += 1
            }
            if isStale { staleHosts += 1 }
            if state == .up && !isStale { healthyHosts += 1 }

            let finiteCPU = host.cpu.flatMap { $0.isFinite ? $0 : nil }
            let finiteMemory = host.memory.flatMap { $0.isFinite ? $0 : nil }
            let finiteDisk = host.disk.flatMap { $0.isFinite ? $0 : nil }

            if let finiteCPU {
                cpuStats.record(hostID: host.id, hostName: host.name, value: finiteCPU)
            }
            if let finiteMemory {
                memoryStats.record(hostID: host.id, hostName: host.name, value: finiteMemory)
            }
            if let finiteDisk {
                diskStats.record(hostID: host.id, hostName: host.name, value: finiteDisk)
            }
            if let rate = host.bytesPerSecond, rate.isFinite, rate >= 0 {
                networkSum += rate
                hasNetworkSample = true
            }

            if let ranking = makeRanking(
                host: host,
                state: state,
                isStale: isStale,
                cpu: finiteCPU,
                memory: finiteMemory,
                disk: finiteDisk
            ) {
                rankings.append(ranking)
            }
        }

        rankings.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.peakPercent != rhs.peakPercent { return lhs.peakPercent > rhs.peakPercent }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.id < rhs.id
        }

        let effectiveMinimumPopulation = max(2, minimumPopulationForAnomalies)
        var anomalies: [FleetUtilizationAnomaly] = []
        if zScoreThreshold.isFinite && zScoreThreshold > 0 {
            anomalies.append(contentsOf: cpuStats.anomalies(
                for: .cpu,
                threshold: zScoreThreshold,
                minimumPopulation: effectiveMinimumPopulation
            ))
            anomalies.append(contentsOf: memoryStats.anomalies(
                for: .memory,
                threshold: zScoreThreshold,
                minimumPopulation: effectiveMinimumPopulation
            ))
            anomalies.append(contentsOf: diskStats.anomalies(
                for: .disk,
                threshold: zScoreThreshold,
                minimumPopulation: effectiveMinimumPopulation
            ))
            anomalies.sort { lhs, rhs in
                let lhsMag = abs(lhs.zScore)
                let rhsMag = abs(rhs.zScore)
                if lhsMag != rhsMag { return lhsMag > rhsMag }
                if lhs.hostID != rhs.hostID { return lhs.hostID < rhs.hostID }
                return lhs.metric.rawValue < rhs.metric.rawValue
            }
        }

        let total = hosts.count
        let availabilityPercent: Double? = total == 0 ? nil : (Double(upHosts) / Double(total)) * 100.0
        let healthyAvailabilityPercent: Double? = total == 0 ? nil : (Double(healthyHosts) / Double(total)) * 100.0

        return FleetHealthRollup(
            totalHosts: total,
            upHosts: upHosts,
            downHosts: downHosts,
            pausedHosts: pausedHosts,
            pendingHosts: pendingHosts,
            unknownHosts: unknownHosts,
            staleHosts: staleHosts,
            healthyHosts: healthyHosts,
            availabilityPercent: availabilityPercent,
            healthyAvailabilityPercent: healthyAvailabilityPercent,
            cpu: cpuStats.aggregate,
            memory: memoryStats.aggregate,
            disk: diskStats.aggregate,
            totalNetworkBytesPerSecond: hasNetworkSample ? networkSum : nil,
            hottestHosts: rankings,
            anomalies: anomalies
        )
    }

    private static func makeRanking(
        host: HostSnapshot,
        state: HostState,
        isStale: Bool,
        cpu: Double?,
        memory: Double?,
        disk: Double?
    ) -> FleetHostRanking? {
        var sum = 0.0
        var count = 0
        var peakMetric: FleetUtilizationMetric?
        var peakPercent = -Double.infinity

        if let cpu {
            sum += cpu
            count += 1
            peakMetric = .cpu
            peakPercent = cpu
        }
        if let memory {
            sum += memory
            count += 1
            if peakMetric == nil || memory > peakPercent {
                peakMetric = .memory
                peakPercent = memory
            }
        }
        if let disk {
            sum += disk
            count += 1
            if peakMetric == nil || disk > peakPercent {
                peakMetric = .disk
                peakPercent = disk
            }
        }

        guard let resolvedPeakMetric = peakMetric, count > 0 else { return nil }
        let mean = sum / Double(count)
        let score = peakPercent * 0.6 + mean * 0.4

        return FleetHostRanking(
            id: host.id,
            name: host.name,
            state: state,
            isStale: isStale,
            score: score,
            peakMetric: resolvedPeakMetric,
            peakPercent: peakPercent,
            cpu: cpu,
            memory: memory,
            disk: disk
        )
    }

    private struct MetricObservation {
        let hostID: String
        let hostName: String
        let value: Double
    }

    private struct MetricAccumulator {
        var sum = 0.0
        var minimum = Double.infinity
        var maximum = -Double.infinity
        var observations: [MetricObservation] = []

        mutating func record(hostID: String, hostName: String, value: Double) {
            sum += value
            if value < minimum { minimum = value }
            if value > maximum { maximum = value }
            observations.append(MetricObservation(hostID: hostID, hostName: hostName, value: value))
        }

        var aggregate: FleetMetricAggregate? {
            guard !observations.isEmpty else { return nil }
            return FleetMetricAggregate(
                average: sum / Double(observations.count),
                minimum: minimum,
                maximum: maximum,
                sampleCount: observations.count
            )
        }

        func anomalies(
            for metric: FleetUtilizationMetric,
            threshold: Double,
            minimumPopulation: Int
        ) -> [FleetUtilizationAnomaly] {
            let count = observations.count
            guard count >= minimumPopulation else { return [] }
            let mean = sum / Double(count)
            var squaredDiffSum = 0.0
            for item in observations {
                let delta = item.value - mean
                squaredDiffSum += delta * delta
            }
            let stdDev = (squaredDiffSum / Double(count)).squareRoot()
            guard stdDev.isFinite && stdDev > 1e-9 else { return [] }

            var detected: [FleetUtilizationAnomaly] = []
            for item in observations {
                let zScore = (item.value - mean) / stdDev
                if abs(zScore) >= threshold {
                    detected.append(FleetUtilizationAnomaly(
                        hostID: item.hostID,
                        hostName: item.hostName,
                        metric: metric,
                        value: item.value,
                        fleetMean: mean,
                        fleetStandardDeviation: stdDev,
                        zScore: zScore
                    ))
                }
            }
            return detected
        }
    }
}
