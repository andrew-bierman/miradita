import Foundation

/// Presentation of sanitized observations, never inferred agent execution.
public enum AgentActivitySnapshots {
    private static let isoFormatterKey = "DashboardCore.AgentActivitySnapshots.isoFormatter"

    private static func threadFormatter() -> ISO8601DateFormatter {
        if let existing = Thread.current.threadDictionary[isoFormatterKey] as? ISO8601DateFormatter {
            return existing
        }
        let formatter = ISO8601DateFormatter()
        Thread.current.threadDictionary[isoFormatterKey] = formatter
        return formatter
    }

    public static func project(_ feed: AgentActivityFeed, source: OperationalSource, now: Date) -> WidgetSnapshot {
        let coverage = feed.summary?.coverage == .complete ? "Complete coverage" : "Partial coverage"
        let identity = "\(feed.host) · \(feed.provider.rawValue)"
        let formatter = threadFormatter()
        var items = feed.sessions.map { session in
            StatusItem(id: session.id, title: session.id,
                detail: "\(identity) · Last observed \(formatter.string(from: session.observedAt))",
                state: "Last observed \(session.state.rawValue)" + (session.state != .ended && feed.isStale(session, at: now) ? " · Stale" : ""))
        }
        let counts: String
        if let running = feed.runningCount(at: now), let idle = feed.idleCount(at: now) {
            counts = "Running: \(running) · Idle: \(idle)"
        } else {
            counts = "Running: Unknown · Idle: Unknown"
        }
        // ':' cannot occur in a validated opaque session alias.
        items.append(.init(id: "activity:counts", title: "Last observed counts", detail: "\(identity) · \(coverage)", state: counts))
        let checkedAt = feed.summary?.collectorCheckedAt
        // The card expires with its earliest active session lease, even between successful polls.
        let sessionLease = feed.sessions.filter { $0.state != .ended }.map { $0.observedAt.addingTimeInterval(90).timeIntervalSince(checkedAt ?? now) }.min() ?? 90
        return WidgetSnapshot(config: .init(id: source.id, title: source.title, family: .list,
            source: "\(identity) · \(coverage) · Collector check", staleAfter: min(90, max(0, sessionLease)), provenance: source.provenance ?? .live),
            value: .list(items), sampledAt: checkedAt,
            issue: feed.unavailable ? .unavailable : nil,
            sourceIsStale: feed.unavailable || !(feed.summary?.collectorIsFresh(at: now) ?? false) || feed.sessions.contains { $0.state != .ended && feed.isStale($0, at: now) })
    }
}
