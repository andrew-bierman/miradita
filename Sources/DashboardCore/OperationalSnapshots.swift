import Foundation

/// Projects configured scalar fields, using explicit typed paths when selected. Domain semantics stay in the server adapter.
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
        let document = SourceDocument(data: data)
        let values = data.count <= 262_144 ? ((try? JSONDecoder().decode(Scalars.self, from: data).values) ?? [:]) : [:]
        let hasPaths = source.fields.contains { $0.path != nil }
        var issue: WidgetIssue? = values.isEmpty && !(hasPaths && document.root != nil) ? .unavailable : nil
        var fieldNotices: [String: String] = [:]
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
            func missing(_ reason: String) -> StatisticValue {
                if field.path != nil { fieldNotices[field.key] = reason }
                return .missing
            }
            guard !SourceDocument.isCredentialKey(field.key) else { return missing("Credential-named fields cannot be displayed.") }
            guard issue == nil else { return missing("The source has not supplied an authorized, usable response.") }
            let value: StatisticValue
            if let path = field.path {
                switch path.resolve(in: document) {
                case .unavailable(let reason):
                    switch reason {
                    case .documentUnavailable: return missing("The source document is unavailable for field selection.")
                    case .missing: return missing("The selected path is absent from this response.")
                    case .typeMismatch: return missing("A container on the selected path changed type.")
                    case .ambiguous: return missing("Duplicate object keys make the selected path ambiguous.")
                    case .redacted: return missing("Credential-named fields cannot be displayed.")
                    }
                case .value(let raw):
                    switch raw {
                    case .string(let text): value = .text(text)
                    case .boolean(let flag): value = .boolean(flag)
                    case .number(let token):
                        guard let number = Double(token), number.isFinite else {
                            return missing("The source number is outside the native numeric range; inspect source data for its exact value.")
                        }
                        guard let original = canonicalNumber(token),
                              let rendered = canonicalNumber(String(number)), original == rendered else {
                            return missing("The source number cannot be represented without precision loss; inspect source data for its exact value.")
                        }
                        value = .number(number)
                    case .null: return missing("The source explicitly reported null for this field.")
                    case .redacted: return missing("Credential-named fields cannot be displayed.")
                    case .object, .array: return missing("The selected value is a container; choose a scalar field inside it.")
                    }
                }
            } else {
                guard let flat = values[field.key] else { return .missing }
                value = flat
            }
            switch (field.kind, value) {
            case (.count, .number(let number)) where number.isFinite && number >= 0 && number.rounded(.down) == number: return value
            case (.number, .number(let number)) where number.isFinite: return value
            case (.text, .text(let text)) where text.count <= 512: return value
            case (.boolean, .boolean): return value
            default: return missing("The value does not match the configured scalar type or display limits; inspect source data for the original value.")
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
        return WidgetSnapshot(config: .init(id: source.id, title: source.title, family: source.family, source: "Configured source", staleAfter: source.staleAfter, provenance: source.provenance ?? .live), value: payload, sampledAt: sampledAt, issue: issue, sourceIsStale: stale, sourceDocument: document, failureValuePolicy: .retainLastSuccessful, fieldNotices: fieldNotices)
    }
    /// Compare decimal spellings exactly without Decimal's exponent/precision bounds.
    /// The source document still retains the original token when projection is unsafe.
    private static func canonicalNumber(_ token: String) -> String? {
        let parts = token.lowercased().split(separator: "e", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count) else { return nil }
        let exponent: Int
        if parts.count == 2 {
            guard let parsed = Int(parts[1]) else { return nil }
            exponent = parsed
        } else { exponent = 0 }
        var mantissa = String(parts[0])
        let negative = mantissa.hasPrefix("-")
        if negative { mantissa.removeFirst() }
        let decimal = mantissa.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(decimal.count) else { return nil }
        let fractionCount = decimal.count == 2 ? decimal[1].count : 0
        var digits = decimal.joined()
        guard !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        digits = String(digits.drop(while: { $0 == "0" }))
        if digits.isEmpty { return "0" }
        let beforeTrimming = digits.count
        while digits.last == "0" { digits.removeLast() }
        let (scale, overflow) = exponent.subtractingReportingOverflow(fractionCount)
        let (normalizedScale, trimOverflow) = scale.addingReportingOverflow(beforeTrimming - digits.count)
        guard !overflow, !trimOverflow else { return nil }
        return (negative ? "-" : "") + digits + "e" + String(normalizedScale)
    }

}
