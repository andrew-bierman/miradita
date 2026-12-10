import Foundation

/// Provider and host identity remain in the enclosing card binding. Unknown IDs are retained.
public struct HostChartSelection: Codable, Equatable, Sendable {
    public enum Style: String, Codable, CaseIterable, Sendable {
        case line, area, bar
    }
    public var seriesID: String
    public var style: Style
    public init(seriesID: String, style: Style = .line) { self.seriesID = seriesID; self.style = style }
    private enum CodingKeys: String, CodingKey { case seriesID, style }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        seriesID = try values.decode(String.self, forKey: .seriesID)
        style = try values.decodeIfPresent(Style.self, forKey: .style) ?? .line
    }
}

public struct HostHistoryChart: Sendable {
    public let seriesID: String
    public let title: String
    public let unit: String
    public let boundedPercentage: Bool
    public let points: [MetricSeriesPoint]
    public let loadedSampleCount: Int
    /// Latest *reported value*, not the server refresh time.
    public var sampledAt: Date? { points.last?.date }
}

public enum HostHistoryChartResolution: Sendable {
    case available(HostHistoryChart)
    case unavailable(String)
}

/// The caller resolves source capability and host identity before supplying history.
/// This projection never fetches another provider or substitutes a different metric.
public enum HostHistoryChartProjection {
    public static func resolve(selection: HostChartSelection, history: [MetricPoint], locale: Locale = .current) -> HostHistoryChartResolution {
        guard !history.isEmpty else {
            return .unavailable(String(localized: "No loaded host history. Refresh the source to retry.", locale: locale))
        }
        guard let metric = HostHistoryChartCatalog.series(history: history, locale: locale).first(where: { $0.id == selection.seriesID }) else {
            return .unavailable(String(localized: "The selected metric is unsupported or its device is absent from the loaded history. The saved selection is unchanged.", locale: locale))
        }
        let points = MetricSeries.oneMinutePoints(from: history, value: metric.read)
        guard !points.isEmpty else {
            return .unavailable(String(localized: "The selected metric has no reported values in the loaded history. The saved selection is unchanged.", locale: locale))
        }
        return .available(HostHistoryChart(seriesID: metric.id, title: metric.title, unit: metric.unit,
            boundedPercentage: metric.boundedPercentage, points: points, loadedSampleCount: history.count))
    }
}
