import Foundation

/// Glanceable severity tone for Apple Watch health badges, Smart Stack cards, and gauges.
public enum WatchHealthTone: String, Codable, Equatable, Hashable, Sendable {
    case healthy
    case warning
    case critical
    case unknown

    public var severityRank: Int {
        switch self {
        case .critical: 3
        case .warning: 2
        case .unknown: 1
        case .healthy: 0
        }
    }

    public var systemImage: String {
        switch self {
        case .healthy: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "xmark.octagon.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }
}

/// Compact 0...100 gauge payload suitable for watchOS complications and Smart Stack widgets.
public struct WatchComplicationGauge: Equatable, Sendable {
    public let label: String
    /// Normalized percentage in `0...100`.
    public let value: Double
    public let formattedValue: String
    public let tone: WatchHealthTone

    public init(label: String, value: Double, formattedValue: String, tone: WatchHealthTone) {
        self.label = label
        self.value = value
        self.formattedValue = formattedValue
        self.tone = tone
    }

    public static func percentage(label: String, percent: Double?, toneOverride: WatchHealthTone? = nil) -> WatchComplicationGauge {
        guard let percent, percent.isFinite else {
            return WatchComplicationGauge(
                label: label,
                value: 0,
                formattedValue: "--",
                tone: toneOverride ?? .unknown
            )
        }
        let clamped = min(max(percent, 0.0), 100.0)
        let rounded = Int(clamped.rounded())
        let inferredTone: WatchHealthTone
        if clamped >= 88.0 {
            inferredTone = .critical
        } else if clamped >= 70.0 {
            inferredTone = .warning
        } else {
            inferredTone = .healthy
        }
        return WatchComplicationGauge(
            label: label,
            value: clamped,
            formattedValue: "\(rounded)%",
            tone: toneOverride ?? inferredTone
        )
    }
}

/// One prioritized card for the watchOS Smart Stack or glance header.
public struct WatchSmartStackCard: Identifiable, Equatable, Sendable {
    public let id: String
    public let hostID: String?
    public let title: String
    public let subtitle: String
    public let tone: WatchHealthTone
    /// Relevance score in `0.0...1.0` where higher values surface first in the Smart Stack.
    public let relevanceScore: Double
    public let systemImage: String
    public let gauge: WatchComplicationGauge?

    public init(
        id: String,
        hostID: String?,
        title: String,
        subtitle: String,
        tone: WatchHealthTone,
        relevanceScore: Double,
        systemImage: String,
        gauge: WatchComplicationGauge?
    ) {
        self.id = id
        self.hostID = hostID
        self.title = title
        self.subtitle = subtitle
        self.tone = tone
        self.relevanceScore = relevanceScore
        self.systemImage = systemImage
        self.gauge = gauge
    }
}

/// Compact per-host health projection tailored for narrow watchOS layouts.
public struct WatchHostSummary: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let state: HostState
    public let isStale: Bool
    public let tone: WatchHealthTone
    public let activeAlertCount: Int
    public let peakUtilizationPercent: Double?
    public let cpu: Double?
    public let memory: Double?
    public let disk: Double?
    public let bytesPerSecond: Double?
    public let complicationGauge: WatchComplicationGauge

    public init(
        id: String,
        name: String,
        state: HostState,
        isStale: Bool,
        tone: WatchHealthTone,
        activeAlertCount: Int,
        peakUtilizationPercent: Double?,
        cpu: Double?,
        memory: Double?,
        disk: Double?,
        bytesPerSecond: Double?,
        complicationGauge: WatchComplicationGauge
    ) {
        self.id = id
        self.name = name
        self.state = state
        self.isStale = isStale
        self.tone = tone
        self.activeAlertCount = activeAlertCount
        self.peakUtilizationPercent = peakUtilizationPercent
        self.cpu = cpu
        self.memory = memory
        self.disk = disk
        self.bytesPerSecond = bytesPerSecond
        self.complicationGauge = complicationGauge
    }
}

/// Fleet-wide Apple Watch health summary, attention-first host ordering, and Smart Stack cards.
public struct WatchSnapshotSummary: Equatable, Sendable {
    public let totalHosts: Int
    public let healthyHosts: Int
    public let attentionHosts: Int
    public let downHosts: Int
    public let staleHosts: Int
    public let activeAlertCount: Int
    public let overallTone: WatchHealthTone
    public let headline: String
    public let availabilityGauge: WatchComplicationGauge
    public let prioritizedHosts: [WatchHostSummary]
    public let smartStackCards: [WatchSmartStackCard]

    public init(
        totalHosts: Int,
        healthyHosts: Int,
        attentionHosts: Int,
        downHosts: Int,
        staleHosts: Int,
        activeAlertCount: Int,
        overallTone: WatchHealthTone,
        headline: String,
        availabilityGauge: WatchComplicationGauge,
        prioritizedHosts: [WatchHostSummary],
        smartStackCards: [WatchSmartStackCard]
    ) {
        self.totalHosts = totalHosts
        self.healthyHosts = healthyHosts
        self.attentionHosts = attentionHosts
        self.downHosts = downHosts
        self.staleHosts = staleHosts
        self.activeAlertCount = activeAlertCount
        self.overallTone = overallTone
        self.headline = headline
        self.availabilityGauge = availabilityGauge
        self.prioritizedHosts = prioritizedHosts
        self.smartStackCards = smartStackCards
    }

    public func hostSummary(for id: String) -> WatchHostSummary? {
        prioritizedHosts.first { $0.id == id }
    }

    public static func project(
        hosts: [HostSnapshot],
        alerts: [HubAlert] = [],
        now: Date,
        maxSmartStackCards: Int = 4
    ) -> WatchSnapshotSummary {
        var activeAlertsByHost: [String: Int] = [:]
        var totalActiveAlerts = 0
        for alert in alerts where alert.isActive {
            activeAlertsByHost[alert.hostID, default: 0] += 1
            totalActiveAlerts += 1
        }

        var healthyHosts = 0
        var attentionHosts = 0
        var downHosts = 0
        var staleHosts = 0
        var summaries: [WatchHostSummary] = []
        summaries.reserveCapacity(hosts.count)

        for host in hosts {
            let state = host.state
            let isStale = host.isStale(at: now)
            let hostAlerts = activeAlertsByHost[host.id] ?? 0
            let cpu = host.cpu.flatMap { $0.isFinite ? $0 : nil }
            let memory = host.memory.flatMap { $0.isFinite ? $0 : nil }
            let disk = host.disk.flatMap { $0.isFinite ? $0 : nil }
            let network = host.bytesPerSecond.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }

            let peak = [cpu, memory, disk].compactMap { $0 }.max()
            let tone = classifyTone(state: state, isStale: isStale, activeAlertCount: hostAlerts, peakPercent: peak)

            if state == .down { downHosts += 1 }
            if isStale { staleHosts += 1 }
            if tone == .healthy {
                healthyHosts += 1
            } else {
                attentionHosts += 1
            }

            let gauge: WatchComplicationGauge
            if cpu != nil {
                gauge = .percentage(label: "CPU", percent: cpu, toneOverride: tone == .healthy ? nil : tone)
            } else if memory != nil {
                gauge = .percentage(label: "MEM", percent: memory, toneOverride: tone == .healthy ? nil : tone)
            } else {
                gauge = .percentage(label: "DSK", percent: disk, toneOverride: tone == .healthy ? nil : tone)
            }

            summaries.append(WatchHostSummary(
                id: host.id,
                name: host.name,
                state: state,
                isStale: isStale,
                tone: tone,
                activeAlertCount: hostAlerts,
                peakUtilizationPercent: peak,
                cpu: cpu,
                memory: memory,
                disk: disk,
                bytesPerSecond: network,
                complicationGauge: gauge
            ))
        }

        summaries.sort { lhs, rhs in
            if lhs.tone.severityRank != rhs.tone.severityRank {
                return lhs.tone.severityRank > rhs.tone.severityRank
            }
            if lhs.activeAlertCount != rhs.activeAlertCount {
                return lhs.activeAlertCount > rhs.activeAlertCount
            }
            let lhsPeak = lhs.peakUtilizationPercent ?? -1.0
            let rhsPeak = rhs.peakUtilizationPercent ?? -1.0
            if lhsPeak != rhsPeak {
                return lhsPeak > rhsPeak
            }
            if lhs.name != rhs.name {
                return lhs.name < rhs.name
            }
            return lhs.id < rhs.id
        }

        let total = hosts.count
        let overallTone: WatchHealthTone
        if total == 0 {
            overallTone = .unknown
        } else if downHosts > 0 || summaries.contains(where: { $0.tone == .critical }) {
            overallTone = .critical
        } else if attentionHosts > 0 || totalActiveAlerts > 0 {
            overallTone = .warning
        } else {
            overallTone = .healthy
        }

        let headline: String
        if total == 0 {
            headline = "No hosts"
        } else if downHosts > 0 {
            headline = "\(downHosts) down · \(healthyHosts)/\(total) healthy"
        } else if attentionHosts > 0 {
            headline = "\(attentionHosts) need attention"
        } else {
            headline = "All \(total) healthy"
        }

        let availabilityPercent: Double? = total == 0 ? nil : (Double(healthyHosts) / Double(total)) * 100.0
        let availabilityGauge = WatchComplicationGauge(
            label: "UP",
            value: availabilityPercent ?? 0,
            formattedValue: availabilityPercent.map { "\(Int($0.rounded()))%" } ?? "--",
            tone: overallTone
        )

        let cardLimit = max(0, maxSmartStackCards)
        var cards: [WatchSmartStackCard] = []
        if cardLimit > 0 {
            cards.reserveCapacity(min(cardLimit, summaries.count + 1))
            let fleetRelevance: Double = switch overallTone {
            case .critical: 1.0
            case .warning: 0.85
            case .healthy: 0.50
            case .unknown: 0.30
            }
            cards.append(WatchSmartStackCard(
                id: "fleet-overview",
                hostID: nil,
                title: headline,
                subtitle: totalActiveAlerts > 0
                    ? "\(totalActiveAlerts) active alert\(totalActiveAlerts == 1 ? "" : "s")"
                    : "\(healthyHosts) of \(total) reporting normally",
                tone: overallTone,
                relevanceScore: fleetRelevance,
                systemImage: overallTone.systemImage,
                gauge: availabilityGauge
            ))

            for summary in summaries where cards.count < cardLimit {
                let relevance = smartStackRelevance(for: summary)
                cards.append(WatchSmartStackCard(
                    id: "host-\(summary.id)",
                    hostID: summary.id,
                    title: summary.name,
                    subtitle: hostSubtitle(for: summary),
                    tone: summary.tone,
                    relevanceScore: relevance,
                    systemImage: summary.state == .up ? summary.tone.systemImage : summary.state.systemImage,
                    gauge: summary.complicationGauge
                ))
            }

            cards.sort { lhs, rhs in
                if lhs.relevanceScore != rhs.relevanceScore {
                    return lhs.relevanceScore > rhs.relevanceScore
                }
                return lhs.id < rhs.id
            }
        }

        return WatchSnapshotSummary(
            totalHosts: total,
            healthyHosts: healthyHosts,
            attentionHosts: attentionHosts,
            downHosts: downHosts,
            staleHosts: staleHosts,
            activeAlertCount: totalActiveAlerts,
            overallTone: overallTone,
            headline: headline,
            availabilityGauge: availabilityGauge,
            prioritizedHosts: summaries,
            smartStackCards: cards
        )
    }

    private static func classifyTone(
        state: HostState,
        isStale: Bool,
        activeAlertCount: Int,
        peakPercent: Double?
    ) -> WatchHealthTone {
        if state == .down { return .critical }
        if activeAlertCount > 0 { return .critical }
        if let peakPercent, peakPercent >= 88.0 { return .critical }
        if state != .up || isStale { return .warning }
        if let peakPercent, peakPercent >= 70.0 { return .warning }
        return .healthy
    }

    private static func smartStackRelevance(for summary: WatchHostSummary) -> Double {
        let base: Double = switch summary.tone {
        case .critical: 0.90
        case .warning: 0.72
        case .unknown: 0.40
        case .healthy: 0.35
        }
        let alertBoost = min(0.08, Double(summary.activeAlertCount) * 0.03)
        let peakBoost = min(0.09, max(0.0, (summary.peakUtilizationPercent ?? 0.0) / 1000.0))
        return min(0.99, base + alertBoost + peakBoost)
    }

    private static func hostSubtitle(for summary: WatchHostSummary) -> String {
        if summary.state == .down {
            return "Host down"
        }
        if summary.activeAlertCount > 0 {
            return "\(summary.activeAlertCount) active alert\(summary.activeAlertCount == 1 ? "" : "s")"
        }
        if summary.isStale {
            return "Stale sample"
        }
        if let peak = summary.peakUtilizationPercent {
            return "Peak \(Int(peak.rounded()))%"
        }
        return summary.state.rawValue.capitalized
    }
}
