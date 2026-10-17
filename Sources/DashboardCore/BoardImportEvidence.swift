import Foundation

/// Original import evidence, not a claim that subsequently edited cards match the remote board.
public struct BoardImportEvidence: Codable, Equatable, Sendable {
    public static let maximumBytes = 262_144
    public struct Entry: Codable, Equatable, Sendable {
        public let path: SourceFieldPath
        public let outcome: String
        public let reason: String
    }
    public struct Field: Codable, Equatable, Sendable {
        public let name: String
        public let value: Node
    }
    public indirect enum Node: Codable, Equatable, Sendable {
        case object([Field]), array([Node]), string(String), number(String), boolean(Bool), null, redacted
        init(_ source: SourceValue) {
            switch source {
            case .object(let fields): self = .object(fields.map { .init(name: $0.name, value: Node($0.value)) })
            case .array(let values): self = .array(values.map(Node.init))
            case .string(let value): self = .string(value)
            case .number(let value): self = .number(value)
            case .boolean(let value): self = .boolean(value)
            case .null: self = .null
            case .redacted: self = .redacted
            }
        }
        var sourceValue: SourceValue {
            switch self {
            case .object(let fields): .object(fields.map { .init(name: $0.name, value: $0.value.sourceValue) })
            case .array(let values): .array(values.map(\.sourceValue))
            case .string(let value): .string(value)
            case .number(let value): .number(value)
            case .boolean(let value): .boolean(value)
            case .null: .null
            case .redacted: .redacted
            }
        }
    }
    public let version: Int
    public let root: Node?
    public let entries: [Entry]
    public let normalization: String
    public let unavailableReason: String?
    public let originalCardIDs: [String]
    public let originalReportEntryCount: Int
    /// A historical import selection, separate from projection outcomes and later native edits.
    public private(set) var selectedSourceCardIDs: [String]?
    public private(set) var selectedNativeCardIDs: [String]?

    public var report: BoardImportReport {
        BoardImportReport(entries: entries.compactMap { entry in
            guard let outcome = BoardImportReport.Outcome(rawValue: entry.outcome) else { return nil }
            return .init(path: entry.path, outcome: outcome, reason: entry.reason)
        }, normalization: selectionSummary.map { $0 + " " + normalization } ?? normalization, unavailableReason: unavailableReason)
    }

    public var selectionSummary: String? {
        selectedSourceCardIDs.map { "Selected \($0.count) of \(originalCardIDs.count) source cards. The following projection outcomes describe the source translation, not which items were saved; native card IDs and later edits are independent." }
    }
    public func selecting(sourceCardIDs: [String], nativeCardIDs: [String]) throws -> Self {
        var result = self
        result.selectedSourceCardIDs = sourceCardIDs; result.selectedNativeCardIDs = nativeCardIDs
        try result.validated()
        return result
    }

    public var sourceDocument: SourceDocument {
        SourceDocument(root: root?.sourceValue, unavailableReason: unavailableReason)
    }

    init(document: SourceDocument, report: BoardImportReport, cardIDs: [String]) {
        let document = document.redactedForBoardInspection()
        let candidate = Self(version: 1, root: document.root.map(Node.init),
            entries: report.entries.map { .init(path: $0.path, outcome: $0.outcome.rawValue, reason: $0.reason) },
            normalization: report.normalization,
            unavailableReason: document.unavailableReason ?? report.unavailableReason,
            originalCardIDs: cardIDs, originalReportEntryCount: report.entries.count)
        if let encoded = try? JSONEncoder().encode(candidate), encoded.count <= Self.maximumBytes {
            self = candidate
        } else {
            self = candidate.unavailable("Original import evidence exceeds its 256 KiB storage budget after typed encoding. No partial board or report was saved. Re-preview the source to inspect it.")
        }
    }
    private init(version: Int, root: Node?, entries: [Entry], normalization: String,
                 unavailableReason: String?, originalCardIDs: [String], originalReportEntryCount: Int) {
        self.version = version; self.root = root; self.entries = entries
        self.normalization = normalization; self.unavailableReason = unavailableReason
        self.originalCardIDs = originalCardIDs; self.originalReportEntryCount = originalReportEntryCount
    }
    func unavailable(_ reason: String) -> Self {
        .init(version: version, root: nil, entries: [], normalization: normalization,
              unavailableReason: reason, originalCardIDs: originalCardIDs,
              originalReportEntryCount: originalReportEntryCount)
    }
    func validated() throws {
        if let source = selectedSourceCardIDs, let native = selectedNativeCardIDs {
            guard source.count <= 32, source.count == native.count,
                  Set(source).count == source.count, Set(source).isSubset(of: Set(originalCardIDs)),
                  Set(native).count == native.count, native.allSatisfy({ !$0.isEmpty && $0.count <= 80 }) else { throw ConfigurationError.invalid }
        } else if selectedSourceCardIDs != nil || selectedNativeCardIDs != nil { throw ConfigurationError.invalid }
        guard version == 1, Set(originalCardIDs).count == originalCardIDs.count,
              originalCardIDs.allSatisfy({ !$0.isEmpty && $0.count <= 80 }),
              normalization.count <= 1_000, (unavailableReason?.count ?? 0) <= 1_000,
              (0...20_000).contains(originalReportEntryCount), entries.count <= originalReportEntryCount,
              entries.count <= 20_000, root != nil || unavailableReason != nil,
              try JSONEncoder().encode(self).count <= Self.maximumBytes else { throw ConfigurationError.invalid }
        let outcomes = Set(["retainedForInspection", "applied", "translated", "unsupported", "normalized"])
        guard entries.allSatisfy({ outcomes.contains($0.outcome) && $0.reason.count <= 1_000 }) else { throw ConfigurationError.invalid }
        var count = 0
        func inspect(_ node: Node, depth: Int) throws {
            count += 1
            guard count <= 10_000, depth <= 32 else { throw ConfigurationError.invalid }
            switch node {
            case .object(let fields):
                guard Set(fields.map(\.name)).count == fields.count else { throw ConfigurationError.invalid }
                for field in fields { try inspect(field.value, depth: depth + 1) }
            case .array(let values): for value in values { try inspect(value, depth: depth + 1) }
            case .number(let token):
                guard SourceDocument(data: Data(token.utf8)).root == .number(token) else { throw ConfigurationError.invalid }
            default: break
            }
        }
        if let root { try inspect(root, depth: 0) }
        // Imported/restored envelopes must satisfy the same known-key/value redaction policy.
        let document = sourceDocument
        guard document.root == document.redactedForBoardInspection().root else { throw ConfigurationError.invalid }
    }
}
