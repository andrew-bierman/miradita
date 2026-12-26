import Foundation

public struct HostSnapshot: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let status: String
    public let sampledAt: Date?
    public let cpu: Double?
    public let memory: Double?
    public let disk: Double?
    public let bytesPerSecond: Double?
    public let history: [MetricPoint]
    public var metrics: HostMetrics? = nil
    public var uptimeSeconds: Double? = nil
    public var agentVersion: String? = nil
    public var loadAverage: [Double]? = nil
    /// True when this refresh could not load history, so `history` holds the last loaded samples, if any.
    public var historyUnavailable = false
    public func isStale(at now: Date) -> Bool {
        guard let sampledAt else { return true }
        return now.timeIntervalSince(sampledAt) > 180
    }
}
public struct MetricPoint: Identifiable, Sendable {
    public var id: Date { date }
    public let date: Date
    public let cpu: Double?
    public let memory: Double?
    public var metrics: HostMetrics? = nil
}
public protocol DashboardProvider: Sendable {
    func fetch() async throws -> [HostSnapshot]
}
public enum DashboardError: Error, LocalizedError, Equatable {
    case authentication, unavailable, invalidResponse, unsafeURL, http(Int), transport(Int)
    public var errorDescription: String? {
        switch self {
        case .authentication: String(localized: "Sign-in required or expired. Connect again with your existing Beszel account.")
        case .unavailable: String(localized: "Server unreachable. Check your connection; retrying automatically.")
        case .invalidResponse: String(localized: "The hub returned an unsupported response.")
        case .unsafeURL: String(localized: "Use an HTTP or HTTPS server root without credentials, paths, queries or fragments.")
        case .transport(let code):
            if code == URLError.appTransportSecurityRequiresSecureConnection.rawValue {
                "Connection blocked by this build's transport security policy (Network -1022). Use HTTPS or contact the developer."
            } else {
                "Could not reach the server (Network \(code)). Check this device's network access and retry."
            }
        case .http(let code): String(localized: "Hub request failed (HTTP \(code)).")
        }
    }
}
struct RecordPage<T: Decodable>: Decodable {
    let items: [T]
    let totalPages: Int
}
struct SystemRecord: Decodable {
    let id: String
    let name: String
    let status: String?
    let updated: String?
    let info: SystemInfo?
}
struct SystemInfo: Decodable {
    let cpu: Double?
    let mp: Double?
    let dp: Double?
    let bb: Double?
    let b: Double?
    let u: Double?
    let v: String?
    let la: [Double]?
}
struct StatsRecord: Decodable {
    let created: String
    let stats: BeszelStats
}
public enum PBDate {
    public static func parse(_ string: String) -> Date? {
        let normalized = string.replacingOccurrences(of: " ", with: "T")
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: normalized) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: normalized)
    }
}
