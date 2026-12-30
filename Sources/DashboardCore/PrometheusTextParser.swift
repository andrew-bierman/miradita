import Foundation

/// Metric type declared by Prometheus `# TYPE` or OpenMetrics exposition metadata.
public enum PrometheusMetricType: String, Codable, Equatable, Hashable, Sendable {
    case counter
    case gauge
    case histogram
    case summary
    case info
    case stateset
    case gaugeHistogram = "gaugehistogram"
    case unknown

    public init(parsing rawValue: String) {
        switch rawValue.lowercased() {
        case "counter": self = .counter
        case "gauge": self = .gauge
        case "histogram": self = .histogram
        case "summary": self = .summary
        case "info": self = .info
        case "stateset": self = .stateset
        case "gaugehistogram": self = .gaugeHistogram
        default: self = .unknown
        }
    }
}

/// One parsed metric sample from a Prometheus or OpenMetrics text exposition payload.
public struct PrometheusSample: Equatable, Hashable, Sendable {
    public let metric: String
    public let labels: [String: String]
    public let value: Double
    public let timestampMilliseconds: Int64?

    public init(
        metric: String,
        labels: [String: String] = [:],
        value: Double,
        timestampMilliseconds: Int64? = nil
    ) {
        self.metric = metric
        self.labels = labels
        self.value = value
        self.timestampMilliseconds = timestampMilliseconds
    }

    public var timestamp: Date? {
        timestampMilliseconds.map { Date(timeIntervalSince1970: Double($0) / 1000.0) }
    }

    public func matches(labels required: [String: String]) -> Bool {
        for (key, expected) in required {
            if labels[key] != expected { return false }
        }
        return true
    }
}

/// Samples grouped under one Prometheus/OpenMetrics family with any declared metadata.
public struct PrometheusMetricFamily: Equatable, Sendable {
    public let name: String
    public let help: String?
    public let type: PrometheusMetricType
    public let unit: String?
    public let samples: [PrometheusSample]

    public init(
        name: String,
        help: String? = nil,
        type: PrometheusMetricType = .unknown,
        unit: String? = nil,
        samples: [PrometheusSample] = []
    ) {
        self.name = name
        self.help = help
        self.type = type
        self.unit = unit
        self.samples = samples
    }
}

/// Complete result of parsing a Prometheus or OpenMetrics text exposition document.
public struct PrometheusExposition: Equatable, Sendable {
    public let samples: [PrometheusSample]
    public let helpByMetric: [String: String]
    public let typeByMetric: [String: PrometheusMetricType]
    public let unitByMetric: [String: String]
    public let skippedLines: Int

    public init(
        samples: [PrometheusSample],
        helpByMetric: [String: String] = [:],
        typeByMetric: [String: PrometheusMetricType] = [:],
        unitByMetric: [String: String] = [:],
        skippedLines: Int = 0
    ) {
        self.samples = samples
        self.helpByMetric = helpByMetric
        self.typeByMetric = typeByMetric
        self.unitByMetric = unitByMetric
        self.skippedLines = skippedLines
    }

    public func samples(named name: String, labels: [String: String] = [:]) -> [PrometheusSample] {
        samples.filter { $0.metric == name && $0.matches(labels: labels) }
    }

    public func firstValue(named name: String, labels: [String: String] = [:]) -> Double? {
        samples.first { $0.metric == name && $0.matches(labels: labels) }?.value
    }

    /// Sums finite values across all samples matching `name` and `labels`. Returns `nil` when none match.
    public func sum(named name: String, labels: [String: String] = [:]) -> Double? {
        var total = 0.0
        var matched = false
        for sample in samples where sample.metric == name && sample.matches(labels: labels) && sample.value.isFinite {
            total += sample.value
            matched = true
        }
        return matched ? total : nil
    }

    /// Groups samples into deterministic, name-sorted metric families using declared `# HELP`/`# TYPE`/`# UNIT` metadata.
    public func families() -> [PrometheusMetricFamily] {
        let declared = Set(typeByMetric.keys).union(helpByMetric.keys).union(unitByMetric.keys)
        var grouped: [String: [PrometheusSample]] = [:]
        for name in declared {
            grouped[name] = []
        }
        for sample in samples {
            let familyName = Self.resolveFamilyName(for: sample.metric, declared: declared)
            grouped[familyName, default: []].append(sample)
        }
        return grouped.keys.sorted().map { name in
            PrometheusMetricFamily(
                name: name,
                help: helpByMetric[name],
                type: typeByMetric[name] ?? .unknown,
                unit: unitByMetric[name],
                samples: grouped[name] ?? []
            )
        }
    }

    private static let derivedSuffixes = ["_bucket", "_sum", "_count", "_created", "_total", "_info"]

    private static func resolveFamilyName(for metric: String, declared: Set<String>) -> String {
        if declared.contains(metric) { return metric }
        for suffix in derivedSuffixes where metric.hasSuffix(suffix) {
            let base = String(metric.dropLast(suffix.count))
            if declared.contains(base) { return base }
        }
        return metric
    }
}

/// Zero-dependency Swift 6 parser for Prometheus 0.0.4 and OpenMetrics 1.0 text exposition format.
public enum PrometheusTextParser: Sendable {
    public static func parse(_ text: String) -> PrometheusExposition {
        var samples: [PrometheusSample] = []
        var helpByMetric: [String: String] = [:]
        var typeByMetric: [String: PrometheusMetricType] = [:]
        var unitByMetric: [String: String] = [:]
        var skippedLines = 0

        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = trimASCIIWhitespace(rawLine)
            if line.isEmpty { continue }

            if line.first == "#" {
                if parseCommentOrMetadata(
                    line,
                    helpByMetric: &helpByMetric,
                    typeByMetric: &typeByMetric,
                    unitByMetric: &unitByMetric
                ) {
                    break
                }
                continue
            }

            if let sample = parseSampleLine(line) {
                samples.append(sample)
            } else {
                skippedLines += 1
            }
        }

        return PrometheusExposition(
            samples: samples,
            helpByMetric: helpByMetric,
            typeByMetric: typeByMetric,
            unitByMetric: unitByMetric,
            skippedLines: skippedLines
        )
    }

    /// Returns `true` when `# EOF` terminates an OpenMetrics stream.
    private static func parseCommentOrMetadata(
        _ line: Substring,
        helpByMetric: inout [String: String],
        typeByMetric: inout [String: PrometheusMetricType],
        unitByMetric: inout [String: String]
    ) -> Bool {
        let content = trimASCIIWhitespace(line.dropFirst())
        if content == "EOF" { return true }

        guard let (keyword, afterKeyword) = nextToken(in: content) else { return false }
        let rest = trimLeadingASCIIWhitespace(afterKeyword)
        guard let (metricSub, afterMetric) = nextToken(in: rest), isValidMetricName(metricSub) else {
            return false
        }
        let metricName = String(metricSub)

        switch keyword {
        case "HELP":
            let rawDoc = trimLeadingASCIIWhitespace(afterMetric)
            helpByMetric[metricName] = unescapeHelpText(rawDoc)
        case "TYPE":
            let typeRest = trimLeadingASCIIWhitespace(afterMetric)
            if let (typeToken, _) = nextToken(in: typeRest) {
                typeByMetric[metricName] = PrometheusMetricType(parsing: String(typeToken))
            }
        case "UNIT":
            let unitRest = trimLeadingASCIIWhitespace(afterMetric)
            if let (unitToken, _) = nextToken(in: unitRest) {
                unitByMetric[metricName] = String(unitToken)
            }
        default:
            break
        }
        return false
    }

    private static func parseSampleLine(_ line: Substring) -> PrometheusSample? {
        var index = line.startIndex
        let end = line.endIndex

        let nameStart = index
        while index < end && isMetricNameChar(line[index], isFirst: index == nameStart) {
            index = line.index(after: index)
        }
        let metricSub = line[nameStart..<index]
        guard !metricSub.isEmpty else { return nil }

        var labels: [String: String] = [:]
        if index < end && line[index] == "{" {
            index = line.index(after: index)
            guard let parsedLabels = parseLabels(in: line, index: &index) else { return nil }
            labels = parsedLabels
        }

        // At least one space or tab must separate the metric/labels from the sample value.
        guard index < end && isASCIIWhitespace(line[index]) else { return nil }
        skipASCIIWhitespace(in: line, index: &index)

        // Strip any trailing OpenMetrics exemplar comment (`# {trace_id="..."} ...`).
        let payload: Substring
        if let hashIndex = line[index..<end].firstIndex(of: "#") {
            payload = trimASCIIWhitespace(line[index..<hashIndex])
        } else {
            payload = trimASCIIWhitespace(line[index..<end])
        }

        guard let (valueToken, afterValue) = nextToken(in: payload) else { return nil }
        guard let value = parseFloatValue(valueToken) else { return nil }

        let remainder = trimLeadingASCIIWhitespace(afterValue)
        let timestampMilliseconds: Int64?
        if remainder.isEmpty {
            timestampMilliseconds = nil
        } else {
            guard let (timestampToken, trailing) = nextToken(in: remainder) else { return nil }
            guard trimLeadingASCIIWhitespace(trailing).isEmpty else { return nil }
            guard let parsedTimestamp = parseTimestampMilliseconds(timestampToken) else { return nil }
            timestampMilliseconds = parsedTimestamp
        }

        return PrometheusSample(
            metric: String(metricSub),
            labels: labels,
            value: value,
            timestampMilliseconds: timestampMilliseconds
        )
    }

    private static func parseLabels(in line: Substring, index: inout Substring.Index) -> [String: String]? {
        let end = line.endIndex
        var labels: [String: String] = [:]
        skipASCIIWhitespace(in: line, index: &index)

        if index < end && line[index] == "}" {
            index = line.index(after: index)
            return labels
        }

        while index < end {
            skipASCIIWhitespace(in: line, index: &index)
            if index < end && line[index] == "}" {
                index = line.index(after: index)
                return labels
            }

            let keyStart = index
            while index < end && isLabelNameChar(line[index], isFirst: index == keyStart) {
                index = line.index(after: index)
            }
            let keySub = line[keyStart..<index]
            guard !keySub.isEmpty else { return nil }

            skipASCIIWhitespace(in: line, index: &index)
            guard index < end && line[index] == "=" else { return nil }
            index = line.index(after: index)

            skipASCIIWhitespace(in: line, index: &index)
            guard index < end && line[index] == "\"" else { return nil }
            index = line.index(after: index)

            guard let value = parseQuotedLabelValue(in: line, index: &index) else { return nil }
            labels[String(keySub)] = value

            skipASCIIWhitespace(in: line, index: &index)
            guard index < end else { return nil }
            let delimiter = line[index]
            if delimiter == "," {
                index = line.index(after: index)
                continue
            } else if delimiter == "}" {
                index = line.index(after: index)
                return labels
            } else {
                return nil
            }
        }
        return nil
    }

    private static func parseQuotedLabelValue(in line: Substring, index: inout Substring.Index) -> String? {
        let end = line.endIndex
        var result = ""
        while index < end {
            let char = line[index]
            if char == "\"" {
                index = line.index(after: index)
                return result
            }
            if char == "\\" {
                index = line.index(after: index)
                guard index < end else { return nil }
                switch line[index] {
                case "n": result.append("\n")
                case "\"": result.append("\"")
                case "\\": result.append("\\")
                default: return nil
                }
                index = line.index(after: index)
                continue
            }
            result.append(char)
            index = line.index(after: index)
        }
        return nil
    }

    private static func unescapeHelpText(_ raw: Substring) -> String {
        var result = ""
        result.reserveCapacity(raw.count)
        var index = raw.startIndex
        let end = raw.endIndex
        while index < end {
            let char = raw[index]
            if char == "\\" {
                let next = raw.index(after: index)
                if next < end {
                    switch raw[next] {
                    case "n":
                        result.append("\n")
                        index = raw.index(after: next)
                        continue
                    case "\\":
                        result.append("\\")
                        index = raw.index(after: next)
                        continue
                    default:
                        break
                    }
                }
            }
            result.append(char)
            index = raw.index(after: index)
        }
        return result
    }

    private static func parseFloatValue(_ token: Substring) -> Double? {
        switch token.lowercased() {
        case "+inf", "inf": return .infinity
        case "-inf": return -.infinity
        case "nan", "+nan", "-nan": return .nan
        default: return Double(token)
        }
    }

    private static func parseTimestampMilliseconds(_ token: Substring) -> Int64? {
        if let integer = Int64(token) {
            return integer
        }
        guard let seconds = Double(token), seconds.isFinite else { return nil }
        let scaled = (seconds * 1000.0).rounded()
        guard scaled.isFinite,
              scaled >= Double(Int64.min),
              scaled < Double(Int64.max) else {
            return nil
        }
        return Int64(scaled)
    }

    private static func isASCIIWhitespace(_ char: Character) -> Bool {
        char == " " || char == "\t"
    }

    private static func skipASCIIWhitespace(in text: Substring, index: inout Substring.Index) {
        while index < text.endIndex && isASCIIWhitespace(text[index]) {
            index = text.index(after: index)
        }
    }

    private static func trimLeadingASCIIWhitespace(_ text: Substring) -> Substring {
        var start = text.startIndex
        while start < text.endIndex && isASCIIWhitespace(text[start]) {
            start = text.index(after: start)
        }
        return text[start..<text.endIndex]
    }

    private static func trimASCIIWhitespace(_ text: Substring) -> Substring {
        let trimmedLeading = trimLeadingASCIIWhitespace(text)
        var end = trimmedLeading.endIndex
        while end > trimmedLeading.startIndex {
            let prev = trimmedLeading.index(before: end)
            if isASCIIWhitespace(trimmedLeading[prev]) {
                end = prev
            } else {
                break
            }
        }
        return trimmedLeading[trimmedLeading.startIndex..<end]
    }

    private static func nextToken(in text: Substring) -> (Substring, Substring)? {
        let trimmed = trimLeadingASCIIWhitespace(text)
        guard !trimmed.isEmpty else { return nil }
        var index = trimmed.startIndex
        while index < trimmed.endIndex && !isASCIIWhitespace(trimmed[index]) {
            index = trimmed.index(after: index)
        }
        return (trimmed[trimmed.startIndex..<index], trimmed[index..<trimmed.endIndex])
    }

    private static func isMetricNameChar(_ char: Character, isFirst: Bool) -> Bool {
        guard let ascii = char.asciiValue else { return false }
        let isLetter = (ascii >= 65 && ascii <= 90) || (ascii >= 97 && ascii <= 122)
        let isDigit = ascii >= 48 && ascii <= 57
        if isFirst {
            return isLetter || ascii == 95 || ascii == 58 // '_' or ':'
        }
        return isLetter || isDigit || ascii == 95 || ascii == 58
    }

    private static func isValidMetricName(_ name: Substring) -> Bool {
        guard !name.isEmpty else { return false }
        var index = name.startIndex
        while index < name.endIndex {
            if !isMetricNameChar(name[index], isFirst: index == name.startIndex) {
                return false
            }
            index = name.index(after: index)
        }
        return true
    }

    private static func isLabelNameChar(_ char: Character, isFirst: Bool) -> Bool {
        guard let ascii = char.asciiValue else { return false }
        let isLetter = (ascii >= 65 && ascii <= 90) || (ascii >= 97 && ascii <= 122)
        let isDigit = ascii >= 48 && ascii <= 57
        if isFirst {
            return isLetter || ascii == 95 // '_'
        }
        return isLetter || isDigit || ascii == 95
    }
}
