import Foundation

/// One entry from Beszel's alert history. Thresholds and limits are set in Beszel, not here.
public struct HubAlert: Identifiable, Equatable, Sendable {
    public let id: String
    public let hostID: String
    /// Beszel's own name for what it watched, such as "CPU" or "Status".
    public let name: String
    public let value: Double?
    public let startedAt: Date?
    public let endedAt: Date?
    public let isActive: Bool
    public init(id: String, hostID: String, name: String, value: Double?, startedAt: Date?, endedAt: Date? = nil, isActive: Bool) {
        self.id = id; self.hostID = hostID; self.name = name; self.value = value
        self.startedAt = startedAt; self.endedAt = endedAt; self.isActive = isActive
    }
    /// Beszel's alert for a computer that stopped reporting.
    var isStatus: Bool { name == "Status" }
}

public struct AttentionItem: Identifiable, Equatable, Sendable {
    public enum Severity: Int, Comparable, Sendable {
        case critical, warning
        public static func < (left: Self, right: Self) -> Bool { left.rawValue < right.rawValue }
        public func title(locale: Locale = .current) -> String {
            switch self {
            case .critical: String(localized: "Critical", locale: locale)
            case .warning: String(localized: "Warning", locale: locale)
            }
        }
        public var systemImage: String {
            switch self {
            case .critical: "xmark.octagon.fill"
            case .warning: "exclamationmark.triangle.fill"
            }
        }
    }
    public enum Reason: Equatable, Sendable {
        case down, notReporting
        case alert(name: String, value: Double?)
        case sourceSignIn, sourceUnavailable
        case health(title: String, detail: String)
    }
    public let id: String
    public let severity: Severity
    /// The computer or source.
    public let title: String
    public let reason: Reason
    public var startedAt: Date?
    public var endedAt: Date?
    /// Set when there is a computer to open.
    public var hostID: String?
    /// True when the latest check failed, so this is what the app knew before.
    public var isLastKnown = false

    public func reasonText(locale: Locale = .current) -> String {
        switch reason {
        case .down: return String(localized: "Down", locale: locale)
        case .notReporting: return String(localized: "Not reporting", locale: locale)
        case .sourceSignIn: return String(localized: "Source needs sign-in", locale: locale)
        case .sourceUnavailable: return String(localized: "Source could not be read", locale: locale)
        case .health(let title, let detail): return detail.isEmpty ? title : "\(title): \(detail)"
        case .alert(let name, let value):
            guard let value, value.isFinite else { return name }
            let number = value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
            // An unknown name keeps the number as sent. Guessing a unit could be wrong.
            switch name {
            case "CPU", "Memory", "Disk", "GPU", "Battery": return "\(name) \(number)%"
            case "Temperature": return "\(name) \(number)°C"
            case "Bandwidth": return "\(name) \(number) MB/s"
            default: return "\(name) \(number)"
            }
        }
    }
}

/// Something the app could not judge, and why.
public struct AttentionGap: Identifiable, Equatable, Sendable {
    public enum Cause: Equatable, Sendable { case unreachable, notLoaded, old, noReport, unknownState, unsupported }
    public enum Subject: Equatable, Sendable { case computers, alerts, named(String) }
    public let id: String
    public let subject: Subject
    public let cause: Cause
    public func title(locale: Locale = .current) -> String {
        switch subject {
        case .computers: String(localized: "Computers", locale: locale)
        case .alerts: String(localized: "Beszel alerts", locale: locale)
        case .named(let name): name
        }
    }
    public func causeText(locale: Locale = .current) -> String {
        switch cause {
        case .unreachable: String(localized: "The latest check failed", locale: locale)
        case .notLoaded: String(localized: "Not loaded yet", locale: locale)
        case .old: String(localized: "Its data is old", locale: locale)
        case .noReport: String(localized: "No report yet", locale: locale)
        case .unknownState: String(localized: "Its state is unknown", locale: locale)
        case .unsupported: String(localized: "Its data is not supported", locale: locale)
        }
    }
}

/// A Homepage source and the last thing it said, if anything.
public struct AttentionSource: Sendable {
    public let id: String
    public let title: String
    public let snapshot: WidgetSnapshot?
    public init(id: String, title: String, snapshot: WidgetSnapshot?) { self.id = id; self.title = title; self.snapshot = snapshot }
}

/// What the app knows when it asks what is wrong.
public struct AttentionInput: Sendable {
    public var hosts: [HostSnapshot]
    public var hostsLoaded: Bool
    /// True while the hub cannot be read, so every computer is last known.
    public var hostsInterrupted: Bool
    public var alerts: [HubAlert]
    public var alertsLoaded: Bool
    public var alertsUnavailable: Bool
    public var sources: [AttentionSource]
    /// Set for sample computers, which are judged at this time so that they never grow old.
    public var hostsAsOf: Date?
    public init(hosts: [HostSnapshot], hostsLoaded: Bool = true, hostsInterrupted: Bool = false,
                alerts: [HubAlert] = [], alertsLoaded: Bool = true, alertsUnavailable: Bool = false,
                sources: [AttentionSource] = [], hostsAsOf: Date? = nil) {
        self.hosts = hosts; self.hostsLoaded = hostsLoaded; self.hostsInterrupted = hostsInterrupted
        self.alerts = alerts; self.alertsLoaded = alertsLoaded; self.alertsUnavailable = alertsUnavailable; self.sources = sources; self.hostsAsOf = hostsAsOf
    }
}

public struct AttentionReport: Equatable, Sendable {
    /// Most severe first, then newest first.
    public let active: [AttentionItem]
    /// Beszel alerts that ended in the last seven days, latest first.
    public let recent: [AttentionItem]
    public let gaps: [AttentionGap]
    /// False when the hub has never recorded an alert, which usually means that none are set up.
    public let hasAlertHistory: Bool
    /// Only complete and current data may say this.
    public var isAllClear: Bool { active.isEmpty && gaps.isEmpty }
}

public enum Attention {
    static let recentPeriod: TimeInterval = 7 * 24 * 60 * 60

    public static func evaluate(_ input: AttentionInput, now: Date) -> AttentionReport {
        var hosts: [String: HostSnapshot] = [:]
        hosts.reserveCapacity(input.hosts.count)
        for host in input.hosts where hosts[host.id] == nil {
            hosts[host.id] = host
        }
        var active: [AttentionItem] = [], gaps: [AttentionGap] = []
        if input.hostsInterrupted { gaps.append(.init(id: "computers", subject: .computers, cause: .unreachable)) }
        else if !input.hostsLoaded { gaps.append(.init(id: "computers", subject: .computers, cause: .notLoaded)) }
        if input.alertsUnavailable { gaps.append(.init(id: "alerts", subject: .alerts, cause: .unreachable)) }
        else if !input.alertsLoaded { gaps.append(.init(id: "alerts", subject: .alerts, cause: .notLoaded)) }

        // Beszel's Status alert and a computer that is down are the same problem.
        var statusAlerts: [String: HubAlert] = [:]
        for alert in input.alerts where alert.isActive && alert.isStatus {
            if statusAlerts[alert.hostID] == nil { statusAlerts[alert.hostID] = alert }
        }
        let hostsAsOf = input.hostsAsOf ?? now
        for host in input.hosts {
            let alert = statusAlerts.isEmpty ? nil : statusAlerts.removeValue(forKey: host.id)
            func item(_ severity: AttentionItem.Severity, _ reason: AttentionItem.Reason) -> AttentionItem {
                AttentionItem(id: "host-\(host.id)", severity: severity, title: host.name, reason: reason,
                              startedAt: alert?.startedAt ?? host.sampledAt, hostID: host.id, isLastKnown: input.hostsInterrupted)
            }
            switch host.state {
            case .paused: continue
            case .down: active.append(item(.critical, .down))
            case _ where alert != nil:
                var found = item(.critical, .down)
                found.isLastKnown = input.hostsInterrupted || input.alertsUnavailable
                active.append(found)
            // While the hub cannot be read, every computer's sample grows old. That is one gap, not many problems.
            case .up: if !input.hostsInterrupted && host.isStale(at: hostsAsOf) { active.append(item(.warning, .notReporting)) }
            case .pending: gaps.append(.init(id: "host-\(host.id)", subject: .named(host.name), cause: .noReport))
            case .unknown: gaps.append(.init(id: "host-\(host.id)", subject: .named(host.name), cause: .unknownState))
            }
        }

        var recent: [AttentionItem] = []
        var unknownComputerTitle: String?
        func resolveTitle(for host: HostSnapshot?) -> String {
            if let name = host?.name { return name }
            if let cached = unknownComputerTitle { return cached }
            let localized = String(localized: "Unknown computer")
            unknownComputerTitle = localized
            return localized
        }
        for alert in input.alerts {
            if alert.isActive {
                let host = hosts[alert.hostID]
                // A Status alert left over here belongs to a computer the hub no longer lists.
                if alert.isStatus && host != nil || host?.state == .paused { continue }
                active.append(AttentionItem(
                    id: "alert-\(alert.id)",
                    severity: alert.isStatus ? .critical : .warning,
                    title: resolveTitle(for: host),
                    reason: alert.isStatus ? .down : .alert(name: alert.name, value: alert.value),
                    startedAt: alert.startedAt,
                    endedAt: alert.endedAt,
                    hostID: host?.id,
                    isLastKnown: input.alertsUnavailable || input.hostsInterrupted
                ))
            } else if let ended = alert.endedAt, now.timeIntervalSince(ended) < recentPeriod {
                let host = hosts[alert.hostID]
                recent.append(AttentionItem(
                    id: "alert-\(alert.id)",
                    severity: alert.isStatus ? .critical : .warning,
                    title: resolveTitle(for: host),
                    reason: alert.isStatus ? .down : .alert(name: alert.name, value: alert.value),
                    startedAt: alert.startedAt,
                    endedAt: alert.endedAt,
                    hostID: host?.id
                ))
            }
        }

        for source in input.sources { check(source, now: now, active: &active, gaps: &gaps) }

        if active.count > 1 {
            active.sort { left, right in
                if left.severity != right.severity { return left.severity < right.severity }
                let leftStart = left.startedAt ?? .distantPast
                let rightStart = right.startedAt ?? .distantPast
                return leftStart != rightStart ? leftStart > rightStart : left.id < right.id
            }
        }
        if recent.count > 1 {
            recent.sort { left, right in
                let leftEnd = left.endedAt ?? .distantPast
                let rightEnd = right.endedAt ?? .distantPast
                return leftEnd != rightEnd ? leftEnd > rightEnd : left.id < right.id
            }
        }
        return AttentionReport(active: active, recent: recent, gaps: gaps, hasAlertHistory: !input.alerts.isEmpty)
    }

    private static func check(_ source: AttentionSource, now: Date, active: inout [AttentionItem], gaps: inout [AttentionGap]) {
        let id = "source-\(source.id)"
        func gap(_ cause: AttentionGap.Cause) { gaps.append(.init(id: id, subject: .named(source.title), cause: cause)) }
        guard let snapshot = source.snapshot else { gap(.notLoaded); return }
        let isStale = snapshot.isStale(at: now)
        switch snapshot.issue {
        case .authentication?:
            active.append(.init(id: id, severity: .warning, title: source.title, reason: .sourceSignIn))
            gap(.unreachable)
        case .unavailable?:
            active.append(.init(id: id, severity: .warning, title: source.title, reason: .sourceUnavailable))
            gap(.unreachable)
        case .unsupported?: gap(.unsupported)
        case nil: if isStale { gap(.old) }
        }
        guard case .health(let checks) = snapshot.value else { return }
        let isLastKnown = snapshot.issue != nil || isStale
        for check in checks {
            switch check.state {
            case .healthy: continue
            case .unknown: gaps.append(.init(id: "\(id)-\(check.id)", subject: .named("\(source.title): \(check.title)"), cause: .unknownState))
            case .warning, .critical:
                active.append(.init(id: "\(id)-\(check.id)", severity: check.state == .critical ? .critical : .warning, title: source.title,
                                    reason: .health(title: check.title, detail: check.detail), isLastKnown: isLastKnown))
            }
        }
    }
}
