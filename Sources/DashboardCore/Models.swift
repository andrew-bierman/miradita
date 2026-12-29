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
    /// Summary fields from the computer's `info` record. Available even when no detailed sample loaded.
    public var infoSummary: HostInfoSummary? = nil
    public var state: HostState { HostState(status) }
    public func isStale(at now: Date) -> Bool {
        guard let sampledAt else { return true }
        return now.timeIntervalSince(sampledAt) > 180
    }
}
public extension HostSnapshot {
    /// True when every word of the query is found in the computer's name or starts its state, such as "paused".
    /// Ignores case, accents and extra spaces. An empty query matches every computer.
    func matches(searchQuery: String, locale: Locale = .current) -> Bool {
        let words = Self.searchText(searchQuery).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let name = Self.searchText(self.name)
        // Only the start of the state counts, so "p" does not find every computer that is Up.
        let state = Self.searchText(self.state.title(locale: locale))
        return words.allSatisfy { name.contains($0) || state.hasPrefix($0) }
    }
    /// Folds without a locale: Turkish casing rules would otherwise stop "mini" from finding "MINI".
    private static func searchText(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
public extension Sequence where Element == HostSnapshot {
    /// The computers to list, still in hub order. `needsAttentionOnly` keeps those the hub does not report as up.
    func filtered(searchQuery: String, needsAttentionOnly: Bool = false, locale: Locale = .current) -> [HostSnapshot] {
        filter { (!needsAttentionOnly || $0.state != .up) && $0.matches(searchQuery: searchQuery, locale: locale) }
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
    case minute, hour, halfDay, day, week, month
    public var id: String { rawValue }
    public var recordType: String {
        switch self {
        case .minute, .hour: "1m"
        case .halfDay: "10m"
        case .day: "20m"
        case .week: "120m"
        case .month: "480m"
        }
    }
    public var sampleInterval: TimeInterval {
        switch self {
        case .minute, .hour: 60
        case .halfDay: 600
        case .day: 1_200
        case .week: 7_200
        case .month: 28_800
        }
    }
    public var span: TimeInterval {
        switch self {
        case .minute: 60
        case .hour: 3_600
        case .halfDay: 43_200
        case .day: 86_400
        case .week: 604_800
        case .month: 2_592_000
        }
    }
    /// False when the range comes from one-minute records instead of Beszel's averaged archives.
    public var isAveraged: Bool { recordType != "1m" }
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
                String(localized: "Could not find that server (Network \(String(code))). Check the hostname and this device's DNS or Wi-Fi, then retry.")
            } else if code == URLError.cannotConnectToHost.rawValue {
                String(localized: "Could not connect to that server (Network \(String(code))). Check the server address, its port and that this device is on the same network.")
            } else if code == URLError.timedOut.rawValue {
                String(localized: "The server did not respond in time (Network \(String(code))). Check this device's network access and retry.")
            } else if code == URLError.secureConnectionFailed.rawValue
                        || code == URLError.serverCertificateHasBadDate.rawValue
                        || code == URLError.serverCertificateUntrusted.rawValue
                        || code == URLError.serverCertificateHasUnknownRoot.rawValue
                        || code == URLError.serverCertificateNotYetValid.rawValue
                        || code == URLError.clientCertificateRejected.rawValue
                        || code == URLError.clientCertificateRequired.rawValue {
                String(localized: "Could not establish a secure connection (Network \(String(code))). Check the server's HTTPS certificate and this device's date and time.")
            } else {
                String(localized: "Could not reach the server (Network \(String(code))). Check this device's network access and retry.")
            }
        case .http(let code): String(localized: "Hub request failed (HTTP \(String(code))).")
        }
    }
}
struct RecordPage<T: Decodable>: Decodable {
    let items: [T]
    let totalPages: Int
}
extension RecordPage: Sendable where T: Sendable {}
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
    let g: Double?
    let dt: Double?
    let rdn: String?
    let efs: [String: Double]?
    let sv: [Int]?
    let pu: [Int]?
    let bat: [Double]?
    let wf: [String: WiFi]?
    struct WiFi: Decodable { let s: String?, r: Double? }
    var summary: HostInfoSummary {
        var result = HostInfoSummary()
        result.gpuPercent = nonnegative(g)
        result.dashboardTemperatureCelsius = dt.flatMap { $0.isFinite ? $0 : nil }
        let name = rdn?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        result.rootDiskName = name.isEmpty ? nil : name
        result.extraFilesystemPercent = (efs ?? [:]).filter { $0.value.isFinite && $0.value >= 0 }
        if let sv, let total = sv.first, total >= 0 {
            result.serviceTotal = total
            if sv.count > 1, sv[1] >= 0 { result.serviceFailed = sv[1] }
        }
        if let pu, let total = pu.first, total >= 0 {
            result.packageUpdatesTotal = total
            if pu.count > 1, pu[1] >= 0 { result.packageUpdatesSecurity = pu[1] }
        }
        if let bat, bat.count == 2 {
            if let percent = nonnegative(bat[0]), percent <= 100 { result.batteryPercent = percent }
            if bat[1].isFinite, (0...5).contains(bat[1]), bat[1].rounded() == bat[1] {
                result.batteryState = BatteryChargeState(rawValue: Int(bat[1]))
            }
        }
        for (id, wifi) in (wf ?? [:]).sorted(by: { $0.key < $1.key }) {
            let ssid = wifi.s?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let signal = wifi.r.flatMap { $0.isFinite ? $0 : nil }
            if !ssid.isEmpty || signal != nil {
                result.wifi[id] = HostWiFiSummary(ssid: ssid.isEmpty ? nil : ssid, signalDBm: signal)
            }
        }
        return result
    }
}
/// Fields from the hub's `systems.info` summary. Nil/empty values are omitted, never zero-filled.
public struct HostInfoSummary: Sendable, Equatable {
    public var gpuPercent: Double? = nil
    public var dashboardTemperatureCelsius: Double? = nil
    public var rootDiskName: String? = nil
    public var extraFilesystemPercent: [String: Double] = [:]
    public var serviceTotal: Int? = nil
    public var serviceFailed: Int? = nil
    public var packageUpdatesTotal: Int? = nil
    public var packageUpdatesSecurity: Int? = nil
    public var batteryPercent: Double? = nil
    public var batteryState: BatteryChargeState? = nil
    public var wifi: [String: HostWiFiSummary] = [:]
    public var isEmpty: Bool {
        gpuPercent == nil && dashboardTemperatureCelsius == nil && rootDiskName == nil
            && extraFilesystemPercent.isEmpty && serviceTotal == nil && serviceFailed == nil
            && packageUpdatesTotal == nil && packageUpdatesSecurity == nil
            && batteryPercent == nil && batteryState == nil && wifi.isEmpty
    }
}
public struct HostWiFiSummary: Sendable, Equatable {
    public var ssid: String?
    public var signalDBm: Double?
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
    private static let fractionalFormatterKey = "DashboardCore.PBDate.fractional"
    private static let wholeSecondFormatterKey = "DashboardCore.PBDate.wholeSecond"

    private static func threadFormatter(key: String, options: ISO8601DateFormatter.Options) -> ISO8601DateFormatter {
        if let existing = Thread.current.threadDictionary[key] as? ISO8601DateFormatter {
            return existing
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = options
        Thread.current.threadDictionary[key] = formatter
        return formatter
    }

    public static func parse(_ string: String) -> Date? {
        let normalized = string.replacingOccurrences(of: " ", with: "T")
        if let date = threadFormatter(
            key: fractionalFormatterKey,
            options: [.withInternetDateTime, .withFractionalSeconds]
        ).date(from: normalized) {
            return date
        }
        return threadFormatter(
            key: wholeSecondFormatterKey,
            options: [.withInternetDateTime]
        ).date(from: normalized)
    }

    /// The format PocketBase stores, so dates in a filter compare as text.
    static func string(_ date: Date) -> String {
        threadFormatter(
            key: fractionalFormatterKey,
            options: [.withInternetDateTime, .withFractionalSeconds]
        ).string(from: date).replacingOccurrences(of: "T", with: " ")
    }
}
