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
    /// Loads samples older than `history`. Nil when the source keeps none.
    public var archive: (any HostHistoryArchive)? = nil
    public var state: HostState { HostState(status) }
    public func isStale(at now: Date) -> Bool {
        guard let sampledAt else { return true }
        return now.timeIntervalSince(sampledAt) > 180
    }
}
/// What the hub says about a computer. Each state has its own word and symbol, so color is never the only sign.
public enum HostState: String, CaseIterable, Sendable {
    case up, down, paused, pending, unknown
    public init(_ status: String) { self = HostState(rawValue: status) ?? .unknown }
    public func title(locale: Locale = .current) -> String {
        switch self {
        case .up: String(localized: "Up", locale: locale)
        case .down: String(localized: "Down", locale: locale)
        case .paused: String(localized: "Paused", locale: locale)
        case .pending: String(localized: "Pending", locale: locale)
        case .unknown: String(localized: "Unknown", locale: locale)
        }
    }
    public var systemImage: String {
        switch self {
        case .up: "checkmark.circle.fill"
        case .down: "xmark.octagon.fill"
        case .paused: "pause.circle.fill"
        case .pending: "clock.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }
}
/// How far back a chart looks. Beszel averages older samples into longer records, one type for each range.
public enum HostHistoryRange: String, CaseIterable, Identifiable, Sendable {
    case hour, halfDay, day, week, month
    public var id: String { rawValue }
    public var recordType: String {
        switch self {
        case .hour: "1m"
        case .halfDay: "10m"
        case .day: "20m"
        case .week: "120m"
        case .month: "480m"
        }
    }
    public var sampleInterval: TimeInterval {
        switch self {
        case .hour: 60
        case .halfDay: 600
        case .day: 1_200
        case .week: 7_200
        case .month: 28_800
        }
    }
    public var span: TimeInterval {
        switch self {
        case .hour: 3_600
        case .halfDay: 43_200
        case .day: 86_400
        case .week: 604_800
        case .month: 2_592_000
        }
    }
}
public protocol HostHistoryArchive: Sendable {
    /// Samples in the range, oldest first.
    func history(of hostID: String, range: HostHistoryRange) async throws -> [MetricPoint]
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
    /// Active and recently ended alerts. Asked for after the computers load.
    func alerts() async throws -> [HubAlert]
}
public extension DashboardProvider {
    func alerts() async throws -> [HubAlert] { [] }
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
                String(localized: "This device's transport security blocks plain HTTP to that address (Network -1022). Use HTTPS, a .local name or an IP address.")
            } else if code == URLError.cannotFindHost.rawValue || code == URLError.dnsLookupFailed.rawValue {
                String(localized: "Could not find that server (Network \(code)). Check the hostname and this device's DNS or Wi-Fi, then retry.")
            } else if code == URLError.cannotConnectToHost.rawValue {
                String(localized: "Could not connect to that server (Network \(code)). Check the server address, its port and that this device is on the same network.")
            } else if code == URLError.timedOut.rawValue {
                String(localized: "The server did not respond in time (Network \(code)). Check this device's network access and retry.")
            } else if code == URLError.secureConnectionFailed.rawValue
                        || code == URLError.serverCertificateHasBadDate.rawValue
                        || code == URLError.serverCertificateUntrusted.rawValue
                        || code == URLError.serverCertificateHasUnknownRoot.rawValue
                        || code == URLError.serverCertificateNotYetValid.rawValue
                        || code == URLError.clientCertificateRejected.rawValue
                        || code == URLError.clientCertificateRequired.rawValue {
                String(localized: "Could not establish a secure connection (Network \(code)). Check the server's HTTPS certificate and this device's date and time.")
            } else {
                String(localized: "Could not reach the server (Network \(code)). Check this device's network access and retry.")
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
struct AlertRecord: Decodable {
    let id: String
    let system: String?
    let name: String?
    let value: Double?
    let created: String?
    let resolved: String?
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
    /// The format PocketBase stores, so dates in a filter compare as text.
    static func string(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date).replacingOccurrences(of: "T", with: " ")
    }
}
