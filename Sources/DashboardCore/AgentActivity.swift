import Foundation

public enum ActivityProvider: String, Codable, Sendable { case codex, claudeCode = "claude-code" }
public enum ActivityCoverage: String, Codable, Sendable { case observedSessions = "connected-observed-sessions", complete }
public enum ActivityState: String, Codable, Sendable { case running, idle, waiting, ended, error, unknown }
public enum ActivityEvidence: String, Codable, Sendable {
    case runtimeStatus = "runtime-status", validatedIdle = "validated-idle", sessionEnd = "session-end", unverified
}
public enum ActivityError: Error, Equatable { case invalidSummary, wrongSource, unavailable, authentication }
public struct ActivitySession: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let state: ActivityState
    public let observedAt: Date
    public let evidence: ActivityEvidence
    public let sequence: UInt64
    public func isStale(at now: Date, collectorAvailable: Bool = true) -> Bool {
        let age = now.timeIntervalSince(observedAt)
        return !collectorAvailable || age >= 90 || age < -60
    }
}
/// Only sanitized status metadata belongs here. Never pass raw agent hook or protocol payloads.
public struct AgentActivitySummary: Decodable, Sendable {
    public let version: Int
    public let host: String
    public let provider: ActivityProvider
    public let coverage: ActivityCoverage
    public let collectorGeneration: String
    public let collectorCheckedAt: Date
    public let sessions: [ActivitySession]
    public static let maximumBytes = 262_144

    public static func decode(_ data: Data, host: String, provider: ActivityProvider) throws -> Self {
        guard data.count <= maximumBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              !SourceDocument(data: data).hasDuplicateObjectKeys,
              Set(object.keys) == Set(["version", "host", "provider", "coverage", "collectorGeneration", "collectorCheckedAt", "sessions"]),
              let sessions = object["sessions"] as? [[String: Any]], sessions.count <= 100,
              sessions.allSatisfy({ Set($0.keys) == Set(["id", "state", "observedAt", "evidence", "sequence"]) }) else { throw ActivityError.invalidSummary }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = PBDate.parse(text) else { throw ActivityError.invalidSummary }
            return date
        }
        guard let summary = try? decoder.decode(Self.self, from: data), summary.version == 1,
              validAlias(summary.host), validAlias(summary.collectorGeneration),
              Set(summary.sessions.map(\.id)).count == summary.sessions.count,
              summary.sessions.allSatisfy({ validAlias($0.id) && validEvidence($0) }) else { throw ActivityError.invalidSummary }
        guard summary.host == host, summary.provider == provider else { throw ActivityError.wrongSource }
        return summary
    }
    static func validAlias(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 80 && text.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }
    }
    private static func validEvidence(_ session: ActivitySession) -> Bool {
        switch session.evidence {
        case .runtimeStatus: session.state != .ended
        case .validatedIdle: session.state == .idle
        case .sessionEnd: session.state == .ended
        case .unverified: session.state == .unknown
        }
    }
    public func collectorIsFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(collectorCheckedAt)
        return age >= -60 && age < 90
    }
}

/// Applies ordered observations from one explicitly configured host/provider.
/// Heartbeats never advance per-session observation timestamps.
public struct AgentActivityFeed: Sendable {
    public let host: String
    public let provider: ActivityProvider
    public private(set) var summary: AgentActivitySummary?
    public private(set) var sessions: [ActivitySession] = []
    public private(set) var unavailable = true
    public private(set) var awaitingReconfirmation = Set<String>()
    public init(host: String, provider: ActivityProvider) { self.host = host; self.provider = provider }
    @discardableResult public mutating func ingest(_ data: Data, now: Date = Date()) throws -> Bool {
        let incoming = try AgentActivitySummary.decode(data, host: host, provider: provider)
        // Validate before updating either collector or session ordering watermarks.
        guard incoming.collectorCheckedAt.timeIntervalSince(now) <= 60,
              incoming.sessions.allSatisfy({ $0.observedAt.timeIntervalSince(now) <= 60 }) else { throw ActivityError.invalidSummary }
        return try ingest(incoming)
    }
    @discardableResult private mutating func ingest(_ incoming: AgentActivitySummary) throws -> Bool {
        guard incoming.host == host, incoming.provider == provider else { throw ActivityError.wrongSource }
        // Strictly increasing heartbeat timestamps prevent replay of older snapshots.
        if let summary, incoming.collectorCheckedAt <= summary.collectorCheckedAt { return false }
        let restarted = summary.map { $0.collectorGeneration != incoming.collectorGeneration } ?? false
        var previous = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        if restarted {
            previous = [:]
            awaitingReconfirmation = Set(incoming.sessions.map(\.id))
        }
        var merged: [ActivitySession] = []
        for session in incoming.sessions {
            if let old = previous.removeValue(forKey: session.id) {
                if session.sequence <= old.sequence || session.observedAt < old.observedAt { merged.append(old); continue }
                awaitingReconfirmation.remove(session.id)
            }
            merged.append(session)
        }
        // Partial coverage cannot conclude that omitted sessions ended.
        if incoming.coverage == .observedSessions { merged.append(contentsOf: previous.values) }
        // Keep a bounded last-known window; omission still never becomes an ended event.
        sessions = Array(merged.filter { incoming.coverage == .complete || incoming.collectorCheckedAt.timeIntervalSince($0.observedAt) < 86_400 }.sorted {
            $0.observedAt == $1.observedAt ? $0.id < $1.id : $0.observedAt > $1.observedAt
        }.prefix(100)).sorted { $0.id < $1.id }
        awaitingReconfirmation.formIntersection(Set(sessions.map(\.id)))
        summary = incoming
        unavailable = false
        return true
    }
    public mutating func markUnavailable() { unavailable = true }
    public func isStale(_ session: ActivitySession, at now: Date) -> Bool {
        session.isStale(at: now, collectorAvailable: !unavailable && (summary?.collectorIsFresh(at: now) ?? false)) || awaitingReconfirmation.contains(session.id)
    }
    /// An overall count requires complete, current evidence for every included session.
    public func runningCount(at now: Date) -> Int? { count(.running, at: now) }
    public func idleCount(at now: Date) -> Int? { count(.idle, at: now) }
    private func count(_ state: ActivityState, at now: Date) -> Int? {
        guard let summary, summary.coverage == .complete, !unavailable, summary.collectorIsFresh(at: now),
              sessions.allSatisfy({ $0.state == .ended || (!isStale($0, at: now) && $0.state != .unknown) }) else { return nil }
        return sessions.filter { $0.state == state }.count
    }
}
