import Foundation

/// Projects only user-configured flat scalar fields. Domain semantics stay in the server adapter.
public enum OperationalSnapshots {
    /// Decode each top-level value independently: an unrelated nested value must not
    /// discard valid scalars. Requested objects/arrays retain the existing missing value.
    private struct Scalars: Decodable {
        struct Key: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
        }
        let values: [String: StatisticValue]
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            values = Dictionary(uniqueKeysWithValues: container.allKeys.compactMap { key in
                (try? container.decode(StatisticValue.self, forKey: key)).map { (key.stringValue, $0) }
            })
        }
    }

    public static func decode(_ data: Data, source: OperationalSource, now: Date) -> WidgetSnapshot {
        if source.homepageBeszel != nil { return HomepageBeszelAdapter.decode(data, source: source, now: now) }
        let values = data.count <= 262_144 ? ((try? JSONDecoder().decode(Scalars.self, from: data).values) ?? [:]) : [:]
        var issue: WidgetIssue? = values.isEmpty ? .unavailable : nil
        var sampledAt: Date?
        var stale = false
        if let freshness = source.freshness {
            let state = values[freshness.stateKey]
            let usable = state == .text(freshness.freshValue) || state == .text(freshness.staleValue)
            issue = usable ? nil : state == .text(freshness.authenticationValue) ? .authentication : .unavailable
            stale = state == .text(freshness.staleValue)
            if usable, let timestampKey = freshness.timestampKey {
                if case .text(let timestamp) = values[timestampKey] { sampledAt = PBDate.parse(timestamp) }
            } else if usable, case .text(let age) = values[freshness.ageKey], age.last == "s" {
                let digits = age.dropLast()
                if !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }), let seconds = UInt64(digits) {
                    sampledAt = now.addingTimeInterval(-Double(seconds))
                }
            }
        }
        func projected(_ field: OperationalField) -> StatisticValue {
            guard !SourceDocument.isCredentialKey(field.key), issue == nil, let value = values[field.key] else { return .missing }
            switch (field.kind, value) {
            case (.count, .number(let number)) where number.isFinite && number >= 0 && number.rounded(.down) == number: return value
            case (.number, .number(let number)) where number.isFinite: return value
            case (.text, .text(let text)) where text.count <= 512: return value
            case (.boolean, .boolean): return value
            default: return .missing
            }
        }
        let payload: WidgetValue
        switch source.presentation {
        case .statistics:
            payload = .statistics(source.fields.map { .init(id: $0.key, label: $0.label, value: projected($0), unit: $0.unit) })
        case .list:
            payload = .list(source.fields.map { .init(id: $0.key, title: $0.label, detail: $0.detail, state: projected($0).displayText) })
        case .health:
            payload = .health(source.fields.map { field in
                let value = projected(field)
                let key: String?
                switch value {
                case .text(let text): key = text
                case .boolean(let boolean): key = boolean ? "true" : "false"
                case .number(let number): key = String(number)
                case .missing: key = nil
                }
                return HealthItem(id: field.key, title: field.label, detail: field.detail,
                                  state: key.flatMap { field.healthStates?[$0] } ?? .unknown)
            })
        case .timeSeries:
            payload = .timeSeries(source.fields.map { field in
                let points: [TimeSeriesPoint]
                if let sampledAt, case .number(let value) = projected(field) {
                    points = [TimeSeriesPoint(date: sampledAt, value: value, segment: 0)]
                } else { points = [] }
                return TimeSeriesItem(id: field.key, title: field.label, unit: field.unit, points: points)
            })
        case .gauges:
            payload = .gauges(source.fields.map { field in
                let value: Double?
                if case .number(let number) = projected(field) { value = number } else { value = nil }
                let range = field.range ?? GaugeRange(minimum: 0, maximum: 1)
                return GaugeItem(id: field.key, title: field.label, value: value, unit: field.unit,
                                 minimum: range.minimum, maximum: range.maximum)
            })
        }
        return WidgetSnapshot(config: .init(id: source.id, title: source.title, family: source.family, source: "Configured source", staleAfter: source.staleAfter, provenance: source.provenance ?? .live), value: payload, sampledAt: sampledAt, issue: issue, sourceIsStale: stale, sourceDocument: SourceDocument(data: data), failureValuePolicy: .retainLastSuccessful)
    }
}
