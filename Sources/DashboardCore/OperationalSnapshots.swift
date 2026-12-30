import Foundation

/// Projects configured scalar fields, using explicit typed paths when selected. Domain semantics stay in the server adapter.
public enum OperationalSnapshots {
    public static func decode(_ data: Data, source: OperationalSource, now: Date) -> WidgetSnapshot {
        if source.homepageBeszel != nil { return HomepageBeszelAdapter.decode(data, source: source, now: now) }
        let document = SourceDocument(data: data)
        enum RootFieldEntry {
            case single(SourceValue)
            case ambiguous
        }
        var rootFieldsIndex: [String: RootFieldEntry]?
        var hasFlatScalar = false
        if case .object(let fields) = document.root {
            var index: [String: RootFieldEntry] = [:]
            index.reserveCapacity(fields.count)
            for field in fields {
                if index[field.name] != nil {
                    index[field.name] = .ambiguous
                } else {
                    index[field.name] = .single(field.value)
                }
                if !hasFlatScalar {
                    switch field.value {
                    case .string, .boolean, .null: hasFlatScalar = true
                    case .number(let token): if Double(token)?.isFinite == true { hasFlatScalar = true }
                    case .object, .array, .redacted: break
                    }
                }
            }
            rootFieldsIndex = index
        }
        func resolveRootKey(_ key: String) -> SourceFieldResolution {
            guard document.root != nil else { return .unavailable(.documentUnavailable) }
            guard key.utf8.count <= 262_144 else { return .unavailable(.missing) }
            guard let rootFieldsIndex else { return .unavailable(.typeMismatch) }
            guard !SourceDocument.isCredentialKey(key) else { return .unavailable(.redacted) }
            guard let entry = rootFieldsIndex[key] else { return .unavailable(.missing) }
            switch entry {
            case .ambiguous: return .unavailable(.ambiguous)
            case .single(let value):
                if case .redacted = value { return .unavailable(.redacted) }
                return .value(value)
            }
        }
        func metadata(_ key: String) -> String? {
            guard case .value(.string(let text)) = resolveRootKey(key) else { return nil }
            return text
        }
        let hasPaths = source.fields.contains { $0.path != nil }
        var issue: WidgetIssue? = document.root != nil && (hasFlatScalar || hasPaths) ? nil : .unavailable
        var fieldNotices: [String: String] = [:]
        var sampledAt: Date?
        var stale = false
        if let freshness = source.freshness {
            let state = metadata(freshness.stateKey)
            let usable = state == freshness.freshValue || state == freshness.staleValue
            issue = usable ? nil : state == freshness.authenticationValue ? .authentication : .unavailable
            stale = state == freshness.staleValue
            if usable, let timestampKey = freshness.timestampKey {
                if let timestamp = metadata(timestampKey) { sampledAt = PBDate.parse(timestamp) }
            } else if usable, let age = metadata(freshness.ageKey), age.last == "s" {
                let digits = age.dropLast()
                if !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }), let seconds = UInt64(digits) {
                    sampledAt = now.addingTimeInterval(-Double(seconds))
                }
            }
        }
        func projected(_ field: OperationalField) -> StatisticValue {
            func missing(_ reason: String) -> StatisticValue {
                fieldNotices[field.key] = reason
                return .missing
            }
            guard !SourceDocument.isCredentialKey(field.key) else { return missing("Credential-named fields cannot be displayed.") }
            guard issue == nil else { return missing("The source has not supplied an authorized, usable response.") }
            let value: StatisticValue
            let resolution: SourceFieldResolution
            if let path = field.path {
                resolution = path.resolve(in: document)
            } else {
                guard field.key.utf8.count <= 262_144 else {
                    return missing("The configured field key is outside source path limits.")
                }
                resolution = resolveRootKey(field.key)
            }
            switch resolution {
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
                    guard isLosslessDecimalToken(token, doubleValue: number) else {
                        return missing("The source number cannot be represented without precision loss; inspect source data for its exact value.")
                    }
                    value = .number(number)
                case .null: return missing("The source explicitly reported null for this field.")
                case .redacted: return missing("Credential-named fields cannot be displayed.")
                case .object, .array: return missing("The selected value is a container; choose a scalar field inside it.")
                }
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
                let state: HealthState
                switch value {
                case .text(let text):
                    state = field.healthStates?[text] ?? .unknown
                case .boolean(let boolean):
                    state = field.healthStates?[boolean ? "true" : "false"] ?? .unknown
                case .number(let number):
                    let integerMatch = number.isFinite && number.rounded(.towardZero) == number
                        ? Int64(exactly: number).flatMap { field.healthStates?[String($0)] }
                        : nil
                    state = integerMatch ?? field.healthStates?[String(number)] ?? .unknown
                case .missing:
                    state = .unknown
                }
                return HealthItem(id: field.key, title: field.label, detail: field.detail, state: state)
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
    private struct CanonicalDecimal: Equatable {
        let isZero: Bool
        let isNegative: Bool
        let digits: [UInt8]
        let scale: Int
    }

    private static func isLosslessDecimalToken(_ token: String, doubleValue: Double) -> Bool {
        if isPlainExactIntegerToken(token) {
            return true
        }
        guard let original = canonicalDecimal(token),
              let rendered = canonicalDecimal(String(doubleValue)) else {
            return false
        }
        return original == rendered
    }

    /// Plain integers with at most 15 significant digits (`|n| < 10^15 < 2^53`) are always
    /// represented exactly in IEEE 754 binary64 without allocating canonical strings.
    private static func isPlainExactIntegerToken(_ token: String) -> Bool {
        let utf8 = token.utf8
        guard !utf8.isEmpty else { return false }
        var index = utf8.startIndex
        if utf8[index] == UInt8(ascii: "-") {
            utf8.formIndex(after: &index)
            guard index < utf8.endIndex else { return false }
        }
        var sawDigit = false
        var significantDigits = 0
        while index < utf8.endIndex {
            let byte = utf8[index]
            guard byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") else { return false }
            sawDigit = true
            if significantDigits > 0 || byte != UInt8(ascii: "0") {
                significantDigits += 1
                if significantDigits > 15 { return false }
            }
            utf8.formIndex(after: &index)
        }
        return sawDigit
    }

    /// Compare decimal spellings exactly without Decimal's exponent/precision bounds.
    /// The source document still retains the original token when projection is unsafe.
    private static func canonicalDecimal(_ token: String) -> CanonicalDecimal? {
        let utf8 = token.utf8
        guard !utf8.isEmpty else { return nil }
        var index = utf8.startIndex
        let negative: Bool
        if utf8[index] == UInt8(ascii: "-") {
            negative = true
            utf8.formIndex(after: &index)
        } else {
            negative = false
        }

        var digits: [UInt8] = []
        var sawAnyDigit = false
        var sawDot = false
        var fractionCount = 0
        var exponentIndex: String.UTF8View.Index?

        while index < utf8.endIndex {
            let byte = utf8[index]
            if byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") {
                sawAnyDigit = true
                if sawDot { fractionCount += 1 }
                if !digits.isEmpty || byte != UInt8(ascii: "0") {
                    digits.append(byte)
                }
            } else if byte == UInt8(ascii: ".") {
                if sawDot { return nil }
                sawDot = true
            } else if byte == UInt8(ascii: "e") || byte == UInt8(ascii: "E") {
                exponentIndex = utf8.index(after: index)
                break
            } else {
                return nil
            }
            utf8.formIndex(after: &index)
        }
        guard sawAnyDigit else { return nil }

        let exponent: Int
        if let expStart = exponentIndex {
            guard expStart < utf8.endIndex,
                  let parsed = Int(String(decoding: utf8[expStart...], as: UTF8.self)) else {
                return nil
            }
            exponent = parsed
        } else {
            exponent = 0
        }

        if digits.isEmpty {
            return CanonicalDecimal(isZero: true, isNegative: false, digits: [], scale: 0)
        }
        let beforeTrimming = digits.count
        while digits.last == UInt8(ascii: "0") {
            digits.removeLast()
        }
        let (scale, overflow) = exponent.subtractingReportingOverflow(fractionCount)
        let (normalizedScale, trimOverflow) = scale.addingReportingOverflow(beforeTrimming - digits.count)
        guard !overflow, !trimOverflow else { return nil }
        return CanonicalDecimal(isZero: false, isNegative: negative, digits: digits, scale: normalizedScale)
    }

}
