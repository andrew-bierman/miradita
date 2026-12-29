import Foundation

/// Metric types defined by Prometheus text exposition v0.0.4 and OpenMetrics 1.0.
public enum PrometheusMetricType: String, Codable, Equatable, Hashable, Sendable {
    case counter
    case gauge
    case histogram
    case summary
    case info
    case stateset
    case gaugehistogram
    case unknown

    public init(rawExpositionType: String) {
        switch rawExpositionType.lowercased() {
        case "counter": self = .counter
        case "gauge": self = .gauge
        case "histogram": self = .histogram
        case "summary": self = .summary
        case "info": self = .info
        case "stateset": self = .stateset
        case "gaugehistogram": self = .gaugehistogram
        case "untyped", "unknown": self = .unknown
        default: self = .unknown
        }
    }
}

/// Optional OpenMetrics exemplar attached to a sample (`# {trace_id="..."} <value> [timestamp]`).
public struct PrometheusExemplar: Equatable, Hashable, Sendable {
    public let labels: [String: String]
    public let value: Double
    public let timestamp: Date?

    public init(labels: [String: String], value: Double, timestamp: Date? = nil) {
        self.labels = labels
        self.value = value
        self.timestamp = timestamp
    }
}

/// A single metric sample parsed from a Prometheus/OpenMetrics scrape payload.
public struct PrometheusSample: Equatable, Hashable, Sendable {
    public let name: String
    public let labels: [String: String]
    public let value: Double
    public let timestamp: Date?
    public let exemplar: PrometheusExemplar?

    public var isFiniteValue: Bool { value.isFinite }

    public init(
        name: String,
        labels: [String: String] = [:],
        value: Double,
        timestamp: Date? = nil,
        exemplar: PrometheusExemplar? = nil
    ) {
        self.name = name
        self.labels = labels
        self.value = value
        self.timestamp = timestamp
        self.exemplar = exemplar
    }

    /// Returns true if this sample contains every key/value pair in `filter`.
    public func matches(labels filter: [String: String]) -> Bool {
        for (key, expected) in filter where labels[key] != expected {
            return false
        }
        return true
    }
}

/// Grouped metric family with optional `# TYPE`, `# HELP`, and `# UNIT` metadata.
public struct PrometheusMetricFamily: Equatable, Sendable {
    public let name: String
    public let type: PrometheusMetricType
    public let help: String?
    public let unit: String?
    public let samples: [PrometheusSample]

    public init(
        name: String,
        type: PrometheusMetricType = .unknown,
        help: String? = nil,
        unit: String? = nil,
        samples: [PrometheusSample] = []
    ) {
        self.name = name
        self.type = type
        self.help = help
        self.unit = unit
        self.samples = samples
    }
}

/// Non-fatal parse warning captured in lenient mode.
public struct PrometheusParseWarning: Equatable, Hashable, Sendable {
    public let lineNumber: Int
    public let reason: String

    public init(lineNumber: Int, reason: String) {
        self.lineNumber = lineNumber
        self.reason = reason
    }
}

/// Controls how `PrometheusTextParser` handles malformed exposition lines.
public enum PrometheusParseMode: Sendable {
    /// Skips malformed lines and records `PrometheusParseWarning` entries.
    case lenient
    /// Throws `PrometheusParseError.malformedLine` on the first invalid line.
    case strict
}

/// Errors thrown by `PrometheusTextParser`.
public enum PrometheusParseError: Error, Equatable, Sendable {
    case payloadTooLarge(bytes: Int, limit: Int)
    case sampleLimitExceeded(limit: Int)
    case malformedLine(lineNumber: Int, reason: String)
}

/// Parsed Prometheus/OpenMetrics exposition document with O(1) family lookup and Miradita projections.
public struct PrometheusScrapeDocument: Equatable, Sendable {
    public let families: [PrometheusMetricFamily]
    public let samples: [PrometheusSample]
    public let warnings: [PrometheusParseWarning]
    public let hasEOFMarker: Bool

    private let familyIndexByName: [String: Int]

    public init(
        families: [PrometheusMetricFamily],
        samples: [PrometheusSample],
        warnings: [PrometheusParseWarning] = [],
        hasEOFMarker: Bool = false
    ) {
        self.families = families
        self.samples = samples
        self.warnings = warnings
        self.hasEOFMarker = hasEOFMarker
        var index: [String: Int] = Dictionary(minimumCapacity: families.count)
        for (offset, family) in families.enumerated() where index[family.name] == nil {
            index[family.name] = offset
        }
        self.familyIndexByName = index
    }

    public static func == (lhs: PrometheusScrapeDocument, rhs: PrometheusScrapeDocument) -> Bool {
        lhs.families == rhs.families &&
        lhs.samples == rhs.samples &&
        lhs.warnings == rhs.warnings &&
        lhs.hasEOFMarker == rhs.hasEOFMarker
    }

    /// Looks up a metric family by exact name in O(1) time.
    public func family(named name: String) -> PrometheusMetricFamily? {
        guard let offset = familyIndexByName[name] else { return nil }
        return families[offset]
    }

    /// Returns all samples matching `name` and optional label filter, in scrape order.
    public func samples(named name: String, matching labels: [String: String] = [:]) -> [PrometheusSample] {
        samples.filter { $0.name == name && $0.matches(labels: labels) }
    }

    /// Returns the latest sample value for `name` matching `labels`.
    /// When timestamps are present, selects the sample with the greatest timestamp; otherwise selects the last sample.
    public func latestValue(named name: String, matching labels: [String: String] = [:]) -> Double? {
        let matched = samples(named: name, matching: labels)
        guard !matched.isEmpty else { return nil }
        var best = matched[0]
        for candidate in matched.dropFirst() {
            switch (best.timestamp, candidate.timestamp) {
            case let (lhs?, rhs?):
                if rhs >= lhs { best = candidate }
            case (nil, .some):
                best = candidate
            case (.some, nil):
                continue
            case (nil, nil):
                best = candidate
            }
        }
        return best.value
    }

    /// Sums all finite sample values matching `name` and `labels`.
    /// Returns `nil` when no finite matching samples exist.
    public func sum(named name: String, matching labels: [String: String] = [:]) -> Double? {
        var total = 0.0
        var count = 0
        for sample in samples where sample.name == name && sample.matches(labels: labels) && sample.value.isFinite {
            total += sample.value
            count += 1
        }
        return count > 0 ? total : nil
    }

    /// Projects parsed samples into Miradita provider-neutral `Statistic` items.
    /// Non-finite values (`NaN`, `±Inf`) become `.missing` rather than misleading numeric readings.
    public func toStatistics(metricNames: [String]? = nil, limit: Int = 32) -> [Statistic] {
        let cappedLimit = max(0, limit)
        guard cappedLimit > 0 else { return [] }

        let targetNames = metricNames.map(Set.init)
        var result: [Statistic] = []
        result.reserveCapacity(min(cappedLimit, samples.count))

        for (index, sample) in samples.enumerated() {
            if result.count >= cappedLimit { break }
            if let targetNames, !targetNames.contains(sample.name) { continue }

            let unit = family(named: sample.name)?.unit ?? ""
            let labelSuffix = Self.formatLabels(sample.labels)
            let displayLabel = labelSuffix.isEmpty ? sample.name : "\(sample.name) \(labelSuffix)"
            let statValue: StatisticValue = sample.value.isFinite ? .number(sample.value) : .missing
            result.append(Statistic(
                id: "\(sample.name)#\(index)",
                label: displayLabel,
                value: statValue,
                unit: unit
            ))
        }
        return result
    }

    /// Projects common `node_exporter` / host Prometheus metrics into a `HostSnapshot`.
    public func toHostSnapshot(
        id: String,
        name: String,
        sampledAt: Date? = nil
    ) -> HostSnapshot {
        let resolvedTimestamp = sampledAt ?? samples.compactMap(\.timestamp).max()

        let memTotal = finitePositive(latestValue(named: "node_memory_MemTotal_bytes"))
        let memAvail = finiteNonNegative(latestValue(named: "node_memory_MemAvailable_bytes"))
            ?? finiteNonNegative(latestValue(named: "node_memory_MemFree_bytes"))
        let memUsed: Double? = {
            guard let memTotal, let memAvail else { return nil }
            return max(0, memTotal - memAvail)
        }()
        let memPercent: Double? = {
            guard let memTotal, let memUsed, memTotal > 0 else { return nil }
            return min(100, max(0, (memUsed / memTotal) * 100))
        }()

        let (diskTotal, diskUsed, diskPercent) = resolveRootDiskMetrics()

        let cpuPercent: Double? = finiteNonNegative(
            latestValue(named: "node_cpu_utilization_percent")
                ?? latestValue(named: "miradita_host_cpu_percent")
        ).map { min(100, $0) }

        let load1 = finiteNonNegative(latestValue(named: "node_load1"))
        let load5 = finiteNonNegative(latestValue(named: "node_load5"))
        let load15 = finiteNonNegative(latestValue(named: "node_load15"))
        let loadAverage: [Double]? = {
            guard let load1, let load5, let load15 else { return nil }
            return [load1, load5, load15]
        }()

        var temperatures: [String: Double] = [:]
        for sample in samples where (sample.name == "node_hwmon_temp_celsius" || sample.name == "node_thermal_zone_temp") && sample.value.isFinite {
            let sensor = sample.labels["chip"] ?? sample.labels["sensor"] ?? sample.labels["zone"] ?? sample.labels["type"] ?? "sensor"
            if let existing = temperatures[sensor] {
                temperatures[sensor] = max(existing, sample.value)
            } else {
                temperatures[sensor] = sample.value
            }
        }

        let uptimeSeconds: Double? = {
            if let explicit = finiteNonNegative(latestValue(named: "node_uptime_seconds")) {
                return explicit
            }
            guard let nowSec = finitePositive(latestValue(named: "node_time_seconds")),
                  let bootSec = finitePositive(latestValue(named: "node_boot_time_seconds")),
                  nowSec >= bootSec else {
                return nil
            }
            return nowSec - bootSec
        }()

        let status: String = {
            if let upValue = latestValue(named: "up"), upValue.isFinite {
                return upValue >= 1 ? "up" : "down"
            }
            return samples.isEmpty ? "unknown" : "up"
        }()

        var metrics = HostMetrics()
        metrics.memoryTotalBytes = memTotal
        metrics.memoryUsedBytes = memUsed
        metrics.diskTotalBytes = diskTotal
        metrics.diskUsedBytes = diskUsed
        metrics.diskPercent = diskPercent
        metrics.loadAverage = loadAverage
        metrics.temperaturesCelsius = temperatures

        return HostSnapshot(
            id: id,
            name: name,
            status: status,
            sampledAt: resolvedTimestamp,
            cpu: cpuPercent,
            memory: memPercent,
            disk: diskPercent,
            bytesPerSecond: nil,
            history: [],
            metrics: metrics,
            uptimeSeconds: uptimeSeconds,
            loadAverage: loadAverage
        )
    }

    private func resolveRootDiskMetrics() -> (total: Double?, used: Double?, percent: Double?) {
        let sizeSamples = samples(named: "node_filesystem_size_bytes")
            .filter { $0.value.isFinite && $0.value > 0 }
        let rootSize = sizeSamples.first(where: { $0.labels["mountpoint"] == "/" }) ?? sizeSamples.first
        guard let rootSize else { return (nil, nil, nil) }

        let mount = rootSize.labels["mountpoint"]
        let device = rootSize.labels["device"]
        let availCandidates = samples(named: "node_filesystem_avail_bytes")
            .filter { $0.value.isFinite && $0.value >= 0 }
        let freeCandidates = samples(named: "node_filesystem_free_bytes")
            .filter { $0.value.isFinite && $0.value >= 0 }

        func matchMountAndDevice(_ candidates: [PrometheusSample]) -> PrometheusSample? {
            if let mount, let device,
               let exact = candidates.first(where: { $0.labels["mountpoint"] == mount && $0.labels["device"] == device }) {
                return exact
            }
            if let mount,
               let byMount = candidates.first(where: { $0.labels["mountpoint"] == mount }) {
                return byMount
            }
            return candidates.first
        }

        let availSample = matchMountAndDevice(availCandidates) ?? matchMountAndDevice(freeCandidates)

        guard let avail = availSample?.value else {
            return (rootSize.value, nil, nil)
        }
        let used = max(0, rootSize.value - avail)
        let percent = min(100, max(0, (used / rootSize.value) * 100))
        return (rootSize.value, used, percent)
    }

    private func finitePositive(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }

    private func finiteNonNegative(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func formatLabels(_ labels: [String: String]) -> String {
        guard !labels.isEmpty else { return "" }
        return labels.keys.sorted().map { "\($0)=\(labels[$0] ?? "")" }.joined(separator: ",")
    }
}

/// Zero-dependency, bounded, single-pass Swift 6 parser for Prometheus text exposition v0.0.4 and OpenMetrics 1.0.
public enum PrometheusTextParser {
    public static let defaultMaximumBytes = 1_048_576
    public static let defaultMaximumSamples = 50_000
    public static let defaultMaximumLabelsPerSample = 64

    private static let familySuffixes = ["_bucket", "_sum", "_count", "_created", "_total", "_info"]

    public static func parse(
        data: Data,
        mode: PrometheusParseMode = .lenient,
        maximumBytes: Int = defaultMaximumBytes,
        maximumSamples: Int = defaultMaximumSamples,
        maximumLabelsPerSample: Int = defaultMaximumLabelsPerSample
    ) throws -> PrometheusScrapeDocument {
        guard data.count <= maximumBytes else {
            throw PrometheusParseError.payloadTooLarge(bytes: data.count, limit: maximumBytes)
        }
        let text = String(decoding: data, as: UTF8.self)
        return try parse(
            text,
            mode: mode,
            maximumBytes: maximumBytes,
            maximumSamples: maximumSamples,
            maximumLabelsPerSample: maximumLabelsPerSample
        )
    }

    public static func parse(
        _ text: String,
        mode: PrometheusParseMode = .lenient,
        maximumBytes: Int = defaultMaximumBytes,
        maximumSamples: Int = defaultMaximumSamples,
        maximumLabelsPerSample: Int = defaultMaximumLabelsPerSample
    ) throws -> PrometheusScrapeDocument {
        let byteCount = text.utf8.count
        guard byteCount <= maximumBytes else {
            throw PrometheusParseError.payloadTooLarge(bytes: byteCount, limit: maximumBytes)
        }

        struct MutableFamily {
            let name: String
            var type: PrometheusMetricType = .unknown
            var help: String?
            var unit: String?
            var hasExplicitMetadata = false
            var samples: [PrometheusSample] = []
        }

        var familyOrder: [String] = []
        var familiesByName: [String: MutableFamily] = [:]
        var allSamples: [PrometheusSample] = []
        var warnings: [PrometheusParseWarning] = []
        var hasEOFMarker = false

        func ensureFamily(_ name: String, explicitMetadata: Bool = false) {
            if var existing = familiesByName[name] {
                if explicitMetadata {
                    existing.hasExplicitMetadata = true
                    familiesByName[name] = existing
                }
            } else {
                familyOrder.append(name)
                var created = MutableFamily(name: name)
                created.hasExplicitMetadata = explicitMetadata
                familiesByName[name] = created
            }
        }

        func recordMalformed(lineNumber: Int, reason: String) throws {
            switch mode {
            case .strict:
                throw PrometheusParseError.malformedLine(lineNumber: lineNumber, reason: reason)
            case .lenient:
                warnings.append(PrometheusParseWarning(lineNumber: lineNumber, reason: reason))
            }
        }

        let lines = splitLines(text)
        for (offset, rawLine) in lines.enumerated() {
            let lineNumber = offset + 1
            let trimmed = trimASCIIWhitespace(rawLine)
            if trimmed.isEmpty { continue }

            if trimmed.first == "#" {
                if trimmed == "# EOF" {
                    hasEOFMarker = true
                    break
                }
                if let metadata = parseMetadataComment(trimmed) {
                    switch metadata {
                    case let .help(name, docstring):
                        guard isValidMetricName(name) else {
                            try recordMalformed(lineNumber: lineNumber, reason: "Invalid HELP metric name '\(name)'")
                            continue
                        }
                        ensureFamily(name, explicitMetadata: true)
                        familiesByName[name]?.help = unescapeHelp(docstring)
                    case let .type(name, rawType):
                        guard isValidMetricName(name) else {
                            try recordMalformed(lineNumber: lineNumber, reason: "Invalid TYPE metric name '\(name)'")
                            continue
                        }
                        ensureFamily(name, explicitMetadata: true)
                        familiesByName[name]?.type = PrometheusMetricType(rawExpositionType: rawType)
                    case let .unit(name, unit):
                        guard isValidMetricName(name) else {
                            try recordMalformed(lineNumber: lineNumber, reason: "Invalid UNIT metric name '\(name)'")
                            continue
                        }
                        ensureFamily(name, explicitMetadata: true)
                        familiesByName[name]?.unit = unit
                    case .malformed(let reason):
                        try recordMalformed(lineNumber: lineNumber, reason: reason)
                    case .comment:
                        continue
                    }
                }
                continue
            }

            switch parseSampleLine(trimmed, maximumLabels: maximumLabelsPerSample) {
            case .success(let sample):
                guard allSamples.count < maximumSamples else {
                    throw PrometheusParseError.sampleLimitExceeded(limit: maximumSamples)
                }
                allSamples.append(sample)
                let familyName = resolveFamilyName(for: sample.name) { candidate in
                    familiesByName[candidate]?.hasExplicitMetadata == true
                }
                ensureFamily(familyName)
                familiesByName[familyName]?.samples.append(sample)
            case .failure(let reason):
                try recordMalformed(lineNumber: lineNumber, reason: reason.message)
            }
        }

        let builtFamilies: [PrometheusMetricFamily] = familyOrder.compactMap { name in
            guard let entry = familiesByName[name] else { return nil }
            return PrometheusMetricFamily(
                name: entry.name,
                type: entry.type,
                help: entry.help,
                unit: entry.unit,
                samples: entry.samples
            )
        }

        return PrometheusScrapeDocument(
            families: builtFamilies,
            samples: allSamples,
            warnings: warnings,
            hasEOFMarker: hasEOFMarker
        )
    }

    // MARK: - Line and Metadata Parsing

    private enum MetadataLine {
        case help(name: String, docstring: Substring)
        case type(name: String, rawType: String)
        case unit(name: String, unit: String)
        case malformed(String)
        case comment
    }

    private struct LineFailure: Error {
        let message: String
    }

    private static func splitLines(_ text: String) -> [Substring] {
        var result: [Substring] = []
        var lineStart = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            if char == "\n" || char == "\r\n" || char == "\r" {
                result.append(text[lineStart..<index])
                index = text.index(after: index)
                lineStart = index
            } else {
                index = text.index(after: index)
            }
        }
        if lineStart < text.endIndex {
            result.append(text[lineStart..<text.endIndex])
        }
        return result
    }

    private static func parseMetadataComment(_ line: Substring) -> MetadataLine? {
        var cursor = line.index(after: line.startIndex)
        skipHorizontalWhitespace(in: line, cursor: &cursor)
        guard cursor < line.endIndex else { return .comment }

        let keywordStart = cursor
        while cursor < line.endIndex && !isHorizontalWhitespace(line[cursor]) {
            cursor = line.index(after: cursor)
        }
        let keyword = line[keywordStart..<cursor]
        guard keyword == "HELP" || keyword == "TYPE" || keyword == "UNIT" else {
            return .comment
        }

        skipHorizontalWhitespace(in: line, cursor: &cursor)
        guard cursor < line.endIndex else {
            return .malformed("Missing metric name in # \(keyword) directive")
        }

        let nameStart = cursor
        while cursor < line.endIndex && !isHorizontalWhitespace(line[cursor]) {
            cursor = line.index(after: cursor)
        }
        let metricName = String(line[nameStart..<cursor])

        if keyword == "HELP" {
            if cursor < line.endIndex {
                cursor = line.index(after: cursor)
            }
            return .help(name: metricName, docstring: line[cursor..<line.endIndex])
        }

        skipHorizontalWhitespace(in: line, cursor: &cursor)
        guard cursor < line.endIndex else {
            if keyword == "UNIT" {
                return .unit(name: metricName, unit: "")
            }
            return .malformed("Missing value in # \(keyword) directive for '\(metricName)'")
        }

        let valueStart = cursor
        while cursor < line.endIndex && !isHorizontalWhitespace(line[cursor]) {
            cursor = line.index(after: cursor)
        }
        let value = String(line[valueStart..<cursor])

        if keyword == "TYPE" {
            return .type(name: metricName, rawType: value)
        }
        return .unit(name: metricName, unit: value)
    }

    // MARK: - Sample Line Parsing

    private static func parseSampleLine(
        _ line: Substring,
        maximumLabels: Int
    ) -> Result<PrometheusSample, LineFailure> {
        var cursor = line.startIndex

        let nameStart = cursor
        while cursor < line.endIndex && !isHorizontalWhitespace(line[cursor]) && line[cursor] != "{" {
            cursor = line.index(after: cursor)
        }
        let metricName = String(line[nameStart..<cursor])
        guard isValidMetricName(metricName) else {
            return .failure(LineFailure(message: "Invalid metric name '\(metricName)'"))
        }

        var labels: [String: String] = [:]
        skipHorizontalWhitespace(in: line, cursor: &cursor)
        if cursor < line.endIndex && line[cursor] == "{" {
            switch parseLabels(in: line, cursor: &cursor, maximumLabels: maximumLabels) {
            case .success(let parsedLabels):
                labels = parsedLabels
            case .failure(let error):
                return .failure(error)
            }
            guard cursor < line.endIndex && isHorizontalWhitespace(line[cursor]) else {
                return .failure(LineFailure(message: "Expected whitespace before sample value for '\(metricName)'"))
            }
        }

        skipHorizontalWhitespace(in: line, cursor: &cursor)
        guard cursor < line.endIndex else {
            return .failure(LineFailure(message: "Missing sample value for '\(metricName)'"))
        }
        let valueToken = readToken(in: line, cursor: &cursor)
        guard let value = parsePrometheusDouble(valueToken) else {
            return .failure(LineFailure(message: "Invalid numeric value '\(valueToken)' for '\(metricName)'"))
        }

        var timestamp: Date?
        var exemplar: PrometheusExemplar?

        skipHorizontalWhitespace(in: line, cursor: &cursor)
        if cursor < line.endIndex {
            if line[cursor] == "#" {
                switch parseExemplar(in: line, cursor: &cursor, maximumLabels: maximumLabels) {
                case .success(let parsedExemplar):
                    exemplar = parsedExemplar
                case .failure(let error):
                    return .failure(error)
                }
            } else {
                let tsToken = readToken(in: line, cursor: &cursor)
                guard let parsedTimestamp = parseTimestamp(tsToken) else {
                    return .failure(LineFailure(message: "Invalid timestamp '\(tsToken)' for '\(metricName)'"))
                }
                timestamp = parsedTimestamp

                skipHorizontalWhitespace(in: line, cursor: &cursor)
                if cursor < line.endIndex {
                    if line[cursor] == "#" {
                        switch parseExemplar(in: line, cursor: &cursor, maximumLabels: maximumLabels) {
                        case .success(let parsedExemplar):
                            exemplar = parsedExemplar
                        case .failure(let error):
                            return .failure(error)
                        }
                    } else {
                        return .failure(LineFailure(message: "Unexpected trailing tokens for '\(metricName)'"))
                    }
                }
            }
        }

        return .success(PrometheusSample(
            name: metricName,
            labels: labels,
            value: value,
            timestamp: timestamp,
            exemplar: exemplar
        ))
    }

    private static func parseLabels(
        in line: Substring,
        cursor: inout Substring.Index,
        maximumLabels: Int
    ) -> Result<[String: String], LineFailure> {
        guard cursor < line.endIndex && line[cursor] == "{" else {
            return .failure(LineFailure(message: "Expected '{' to start label set"))
        }
        cursor = line.index(after: cursor)

        var labels: [String: String] = [:]
        while cursor < line.endIndex {
            skipHorizontalWhitespace(in: line, cursor: &cursor)
            guard cursor < line.endIndex else {
                return .failure(LineFailure(message: "Unterminated label block"))
            }
            if line[cursor] == "}" {
                cursor = line.index(after: cursor)
                return .success(labels)
            }

            let keyStart = cursor
            while cursor < line.endIndex && line[cursor] != "=" && !isHorizontalWhitespace(line[cursor]) && line[cursor] != "}" {
                cursor = line.index(after: cursor)
            }
            let key = String(line[keyStart..<cursor])
            guard isValidLabelName(key) else {
                return .failure(LineFailure(message: "Invalid label name '\(key)'"))
            }

            skipHorizontalWhitespace(in: line, cursor: &cursor)
            guard cursor < line.endIndex && line[cursor] == "=" else {
                return .failure(LineFailure(message: "Expected '=' after label '\(key)'"))
            }
            cursor = line.index(after: cursor)

            skipHorizontalWhitespace(in: line, cursor: &cursor)
            guard cursor < line.endIndex && line[cursor] == "\"" else {
                return .failure(LineFailure(message: "Expected quoted value for label '\(key)'"))
            }
            cursor = line.index(after: cursor)

            var valueBuffer = ""
            var closed = false
            while cursor < line.endIndex {
                let char = line[cursor]
                if char == "\\" {
                    let next = line.index(after: cursor)
                    guard next < line.endIndex else {
                        return .failure(LineFailure(message: "Trailing escape in label '\(key)'"))
                    }
                    switch line[next] {
                    case "\\": valueBuffer.append("\\")
                    case "\"": valueBuffer.append("\"")
                    case "n": valueBuffer.append("\n")
                    default:
                        return .failure(LineFailure(message: "Unsupported escape '\\\(line[next])' in label '\(key)'"))
                    }
                    cursor = line.index(after: next)
                } else if char == "\"" {
                    cursor = line.index(after: cursor)
                    closed = true
                    break
                } else {
                    valueBuffer.append(char)
                    cursor = line.index(after: cursor)
                }
            }
            guard closed else {
                return .failure(LineFailure(message: "Unterminated quoted value for label '\(key)'"))
            }

            if labels[key] != nil {
                return .failure(LineFailure(message: "Duplicate label '\(key)'"))
            }
            guard labels.count < maximumLabels else {
                return .failure(LineFailure(message: "Label count exceeds limit of \(maximumLabels)"))
            }
            labels[key] = valueBuffer

            skipHorizontalWhitespace(in: line, cursor: &cursor)
            guard cursor < line.endIndex else {
                return .failure(LineFailure(message: "Unterminated label block"))
            }
            if line[cursor] == "," {
                cursor = line.index(after: cursor)
                continue
            }
            if line[cursor] == "}" {
                cursor = line.index(after: cursor)
                return .success(labels)
            }
            return .failure(LineFailure(message: "Expected ',' or '}' after label '\(key)'"))
        }

        return .failure(LineFailure(message: "Unterminated label block"))
    }

    private static func parseExemplar(
        in line: Substring,
        cursor: inout Substring.Index,
        maximumLabels: Int
    ) -> Result<PrometheusExemplar, LineFailure> {
        cursor = line.index(after: cursor)
        skipHorizontalWhitespace(in: line, cursor: &cursor)
        guard cursor < line.endIndex && line[cursor] == "{" else {
            return .failure(LineFailure(message: "Expected '{' after exemplar '#'"))
        }
        let labels: [String: String]
        switch parseLabels(in: line, cursor: &cursor, maximumLabels: maximumLabels) {
        case .success(let parsed): labels = parsed
        case .failure(let error): return .failure(error)
        }

        skipHorizontalWhitespace(in: line, cursor: &cursor)
        guard cursor < line.endIndex else {
            return .failure(LineFailure(message: "Missing exemplar value"))
        }
        let valueToken = readToken(in: line, cursor: &cursor)
        guard let value = parsePrometheusDouble(valueToken) else {
            return .failure(LineFailure(message: "Invalid exemplar value '\(valueToken)'"))
        }

        var timestamp: Date?
        skipHorizontalWhitespace(in: line, cursor: &cursor)
        if cursor < line.endIndex {
            let tsToken = readToken(in: line, cursor: &cursor)
            guard let parsed = parseTimestamp(tsToken) else {
                return .failure(LineFailure(message: "Invalid exemplar timestamp '\(tsToken)'"))
            }
            timestamp = parsed
        }
        return .success(PrometheusExemplar(labels: labels, value: value, timestamp: timestamp))
    }

    // MARK: - Helpers

    private static func resolveFamilyName(
        for sampleName: String,
        hasExplicitMetadata: (String) -> Bool
    ) -> String {
        if hasExplicitMetadata(sampleName) {
            return sampleName
        }
        for suffix in familySuffixes where sampleName.hasSuffix(suffix) {
            let base = String(sampleName.dropLast(suffix.count))
            if !base.isEmpty && hasExplicitMetadata(base) {
                return base
            }
        }
        return sampleName
    }

    private static func parsePrometheusDouble(_ token: Substring) -> Double? {
        switch token.lowercased() {
        case "+inf", "inf": return .infinity
        case "-inf": return -.infinity
        case "nan", "+nan", "-nan": return .nan
        default:
            return Double(token)
        }
    }

    private static func parseTimestamp(_ token: Substring) -> Date? {
        guard let raw = Double(token), raw.isFinite else { return nil }
        let seconds: Double
        if token.contains(".") {
            seconds = raw
        } else if abs(raw) >= 100_000_000_000 {
            seconds = raw / 1_000.0
        } else {
            seconds = raw
        }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func unescapeHelp(_ raw: Substring) -> String {
        var output = ""
        output.reserveCapacity(raw.count)
        var cursor = raw.startIndex
        while cursor < raw.endIndex {
            let char = raw[cursor]
            if char == "\\" {
                let next = raw.index(after: cursor)
                if next < raw.endIndex {
                    switch raw[next] {
                    case "\\":
                        output.append("\\")
                        cursor = raw.index(after: next)
                        continue
                    case "n":
                        output.append("\n")
                        cursor = raw.index(after: next)
                        continue
                    default:
                        break
                    }
                }
            }
            output.append(char)
            cursor = raw.index(after: cursor)
        }
        return output
    }

    private static func isValidMetricName(_ name: String) -> Bool {
        guard let first = name.utf8.first else { return false }
        guard isASCIIAlpha(first) || first == UInt8(ascii: "_") || first == UInt8(ascii: ":") else {
            return false
        }
        return name.utf8.dropFirst().allSatisfy { byte in
            isASCIIAlpha(byte) || isASCIIDigit(byte) || byte == UInt8(ascii: "_") || byte == UInt8(ascii: ":")
        }
    }

    private static func isValidLabelName(_ name: String) -> Bool {
        guard let first = name.utf8.first else { return false }
        guard isASCIIAlpha(first) || first == UInt8(ascii: "_") else {
            return false
        }
        return name.utf8.dropFirst().allSatisfy { byte in
            isASCIIAlpha(byte) || isASCIIDigit(byte) || byte == UInt8(ascii: "_")
        }
    }

    private static func isASCIIAlpha(_ byte: UInt8) -> Bool {
        (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
    }

    private static func isASCIIDigit(_ byte: UInt8) -> Bool {
        byte >= 48 && byte <= 57
    }

    private static func isHorizontalWhitespace(_ char: Character) -> Bool {
        char == " " || char == "\t"
    }

    private static func skipHorizontalWhitespace(in text: Substring, cursor: inout Substring.Index) {
        while cursor < text.endIndex && isHorizontalWhitespace(text[cursor]) {
            cursor = text.index(after: cursor)
        }
    }

    private static func trimASCIIWhitespace(_ text: Substring) -> Substring {
        var start = text.startIndex
        var end = text.endIndex
        while start < end && isHorizontalWhitespace(text[start]) {
            start = text.index(after: start)
        }
        while end > start {
            let prev = text.index(before: end)
            if isHorizontalWhitespace(text[prev]) {
                end = prev
            } else {
                break
            }
        }
        return text[start..<end]
    }

    private static func readToken(in text: Substring, cursor: inout Substring.Index) -> Substring {
        let start = cursor
        while cursor < text.endIndex && !isHorizontalWhitespace(text[cursor]) {
            cursor = text.index(after: cursor)
        }
        return text[start..<cursor]
    }
}
