import Foundation

public enum HomarrStatisticsError: Error, Equatable, Sendable {
    case authentication, unavailable, unsupportedPayload
}

/// Read-only mapping for unbatched Homarr v2.6.0 tRPC + SuperJSON responses.
/// This decodes supplied bytes; it neither connects nor creates credentials.
public enum HomarrStatistics {
    public static func decode(catalog: Data, snapshot: Data, integrationID: String, provenance: SourceProvenance = .live) throws -> WidgetSnapshot {
        do {
            let catalog: Catalog = try unwrap(catalog)
            let snapshot: Snapshot = try unwrap(snapshot)
            let rows = catalog.metrics.map {
                Statistic(id: $0.key, label: $0.label, value: snapshot.values[$0.key] ?? .missing, unit: $0.unit)
            }
            guard Set(rows.map(\.id)).count == rows.count else { throw HomarrStatisticsError.unsupportedPayload }
            return WidgetSnapshot(
                config: .init(id: "homarr:\(integrationID)", title: catalog.name, family: .statistics,
                              source: "Homarr statistics • cached fetch", staleAfter: 3600, provenance: provenance),
                value: .statistics(rows),
                sampledAt: snapshot.updatedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
                issue: snapshot.error ? .unavailable : nil,
                sourceIsStale: snapshot.stale
            )
        } catch let error as HomarrStatisticsError { throw error }
        catch { throw HomarrStatisticsError.unsupportedPayload }
    }
    private static func unwrap<T: Decodable>(_ data: Data) throws -> T {
        let envelope = try JSONDecoder().decode(Envelope<T>.self, from: data)
        if let error = envelope.error {
            switch error.json.data.code {
            case "UNAUTHORIZED", "FORBIDDEN": throw HomarrStatisticsError.authentication
            default: throw HomarrStatisticsError.unavailable
            }
        }
        guard let result = envelope.result else { throw HomarrStatisticsError.unsupportedPayload }
        return result.data.json
    }
    private struct Envelope<T: Decodable>: Decodable {
        let result: Result<T>?
        let error: Wrapped<Failure>?
    }
    private struct Result<T: Decodable>: Decodable { let data: Wrapped<T> }
    private struct Wrapped<T: Decodable>: Decodable {
        let json: T
        private enum CodingKeys: String, CodingKey { case json, meta }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            guard !container.contains(.meta) else { throw HomarrStatisticsError.unsupportedPayload }
            json = try container.decode(T.self, forKey: .json)
        }
    }
    private struct Failure: Decodable {
        struct Details: Decodable { let code: String }
        let data: Details
    }
    private struct Catalog: Decodable {
        struct Metric: Decodable { let key: String; let label: String; let unit: String }
        let name: String
        let metrics: [Metric]
    }
    private struct Snapshot: Decodable {
        let values: [String: StatisticValue]
        let updatedAt: Double?
        let retryAt: Double
        let error: Bool
        let stale: Bool
    }
}

/// Constructed examples matching upstream fields, never captured live responses.
public enum HomarrStatisticsExamples {
    public static func samples(now: Date) -> [WidgetSnapshot] {
        let examples: [(String, String, String)] = [
            ("books", #"{"name":"Audiobookshelf fixture","metrics":[{"key":"libraryCount","label":"Libraries","unit":"count"},{"key":"totalAudiobooks","label":"Audiobooks","unit":"count"},{"key":"totalPodcasts","label":"Podcasts","unit":"count"},{"key":"totalListeningTimeSeconds","label":"Listening time","unit":"seconds"},{"key":"activeSessions","label":"Active sessions","unit":"count"}]}"#, #"{"libraryCount":2,"totalAudiobooks":128,"totalPodcasts":4,"totalListeningTimeSeconds":3600,"activeSessions":0}"#),
            ("media", #"{"name":"Jellyfin fixture","metrics":[{"key":"sessions","label":"Playback sessions","unit":"count"}]}"#, #"{"sessions":3}"#)
        ]
        return examples.map { id, catalog, values in
            let snapshot = "{\"values\":\(values),\"updatedAt\":\(now.timeIntervalSince1970 * 1000),\"retryAt\":0,\"error\":false,\"stale\":false}"
            func envelope(_ json: String) -> Data { Data("{\"result\":{\"data\":{\"json\":\(json)}}}".utf8) }
            do { return try HomarrStatistics.decode(catalog: envelope(catalog), snapshot: envelope(snapshot), integrationID: id, provenance: .fixture) }
            catch { return WidgetSnapshot(config: .init(id: "homarr:\(id)", title: id, family: .unsupported, source: "Invalid fixture", provenance: .fixture), value: .unsupported("Fixture mapping failed"), sampledAt: nil, issue: .unsupported) }
        }
    }
}
