import Foundation
import CryptoKit

/// Complete services projection before renderer selection. Does not invent a settings endpoint.
public struct HomepageLayoutInventory: Sendable {
    public let cards: [DashboardConfiguration.Card]
    public let sections: [DashboardConfiguration.Section]
    public let report: BoardImportReport
    public let document: SourceDocument
    private static let projectionNormalization = "Source projection only; native presentation is chosen in review. Web styling, links and refresh settings are not imported."
    private static let legacyNormalization = "Native layout: two columns, standard density; web styling, links and refresh settings are not imported."

    public static func decode(_ data: Data, deployment: DeploymentConfiguration) throws -> Self {
        try decodeProjection(data, deployment: deployment, requireInspection: true)
    }

    /// The historic candidate-only decoder predates strict inspection; preview/inventory stay strict.
    static func decodeProjection(_ data: Data, deployment: DeploymentConfiguration, requireInspection: Bool) throws -> Self {
        _ = try deployment.validated()
        guard data.count <= DashboardConfiguration.maximumBytes,
              let groups = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw ConfigurationError.invalid
        }
        let normalization = Self.projectionNormalization
        var cards: [DashboardConfiguration.Card] = []
        var sections: [DashboardConfiguration.Section] = []
        var seen = Set<String>()
        var groupOrdinal = 0
        struct HomepageBindingKey: Hashable {
            let group: String
            let service: String
            let index: String
        }
        var sourcesByBinding: [HomepageBindingKey: OperationalSource] = Dictionary(minimumCapacity: deployment.sources.count)
        for source in deployment.sources {
            guard let binding = source.homepage else { continue }
            let key = HomepageBindingKey(group: binding.group, service: binding.service, index: String(binding.index))
            if sourcesByBinding[key] == nil {
                sourcesByBinding[key] = source
            }
        }
        func appendUnsupported(title: String, reason: String) throws {
            cards.append(.init(id: "homepage-unsupported-\(cards.count + 1)", type: "unsupported", title: title,
                binding: .init(source: "homepage:unsupported"), notice: reason + " " + normalization))
        }
        func visit(_ groups: [[String: Any]], depth: Int, ancestorNames: [String] = [], ancestorIndices: [Int] = []) throws {
            guard depth <= 8 else { throw ConfigurationError.invalid }
            for (groupIndex, group) in groups.enumerated() {
                guard let groupName = group["name"] as? String,
                      let services = group["services"] as? [[String: Any]] else { throw ConfigurationError.invalid }
                let names = ancestorNames + [groupName]
                let indices = ancestorIndices + [groupIndex]
                let sectionID = "homepage-group-\(groupOrdinal)"
                groupOrdinal += 1
                let firstCard = cards.count
                for service in services {
                    guard let name = service["name"] as? String else { throw ConfigurationError.invalid }
                    guard let rawWidgets = service["widgets"] else {
                        try appendUnsupported(title: name, reason: "No widget: this service is link-only; no native data binding was inferred.")
                        continue
                    }
                    guard let widgets = rawWidgets as? [Any] else {
                        try appendUnsupported(title: name, reason: "Malformed widget collection: expected an array.")
                        continue
                    }
                    if widgets.isEmpty {
                        try appendUnsupported(title: name, reason: "No widget: this service is link-only; no native data binding was inferred.")
                    }
                    for rawWidget in widgets {
                        guard let widget = rawWidget as? [String: Any] else {
                            try appendUnsupported(title: name, reason: "Malformed widget: expected an object.")
                            continue
                        }
                        guard let widgetType = widget["type"] as? String, widgetType == "customapi" || widgetType == "beszel" else {
                            try appendUnsupported(title: name, reason: "Unsupported widget type: only explicitly bound customapi and Beszel widgets are imported.")
                            continue
                        }
                        let widgetIndex = (widget["index"] as? NSNumber)?.stringValue
                        let source = widgetIndex.flatMap { sourcesByBinding[.init(group: groupName, service: name, index: $0)] }
                        guard let source else {
                            try appendUnsupported(title: name, reason: "No configured source binding matches this group, service and widget index.")
                            continue
                        }
                        guard widget["service_name"] as? String == name,
                              widget["service_group"] as? String == groupName else {
                            try appendUnsupported(title: name, reason: "Widget binding metadata disagrees with its containing group or service.")
                            continue
                        }
                        guard seen.insert(source.rawValue).inserted else { throw ConfigurationError.invalid }
                        if widgetType == "beszel" {
                            guard let provider = source.homepageBeszel,
                                  let selected = provider.importedFields(widget: widget) else {
                                try appendUnsupported(title: name, reason: "Homepage Beszel needs a matching typed systems source and systemId, supported version (1 or 2), and known mode-compatible fields.")
                                continue
                            }
                            cards.append(.init(id: source.rawValue, type: "statistics", title: name,
                                binding: .init(source: source.rawValue, fieldKeys: selected),
                                notice: "Homepage Beszel systems proxy; authentication stays on Homepage. History is not supplied by this widget. " + normalization))
                            continue
                        }
                        guard source.homepageBeszel == nil else {
                            try appendUnsupported(title: name, reason: "This customapi widget is bound to a Beszel provider. Correct the source type before importing.")
                            continue
                        }
                        let allowed = Set(source.fields.map(\.key))
                        var keys: [String] = [], seenKeys = Set<String>(), labels: [String: String] = [:]
                        var translated = 0, unsupported = 0
                        let hasMappings = widget.keys.contains("mappings")
                        let mappings = widget["mappings"] as? [Any]
                        for rawMapping in mappings ?? [] {
                            guard let mapping = rawMapping as? [String: Any], let field = mapping["field"] as? String else {
                                unsupported += 1; continue
                            }
                            if allowed.contains(field) {
                                guard seenKeys.insert(field).inserted else { throw ConfigurationError.invalid }
                                keys.append(field)
                                if let label = mapping["label"] as? String { labels[field] = label }
                            } else if let freshness = source.freshness,
                                      field == freshness.stateKey || field == freshness.ageKey || field == freshness.timestampKey {
                                translated += 1
                            } else { unsupported += 1 }
                        }
                        let mappingNotice: String
                        if !hasMappings {
                            mappingNotice = "Mappings absent; using all configured source fields."
                        } else if mappings == nil {
                            mappingNotice = "Malformed mappings: no fields selected."
                        } else {
                            mappingNotice = "Mappings: \(keys.count) selected, \(translated) freshness translations, \(unsupported) unsupported. Freshness fields become status/sample time."
                        }
                        cards.append(.init(id: source.rawValue, type: source.family.rawValue, title: name,
                            binding: .init(source: source.rawValue, fieldKeys: hasMappings ? keys : nil, fieldLabels: labels),
                            notice: mappingNotice + " " + normalization))
                    }
                }
                if cards.count > firstCard {
                    let layout = try HomepageLayoutProjection.group(names: names, indices: indices)
                    sections.append(.init(id: sectionID, title: layout.title, cardIDs: cards[firstCard...].map(\.id), sourcePath: layout.sourcePath))
                }
                if let rawNested = group["groups"] {
                    guard let nested = rawNested as? [[String: Any]] else { throw ConfigurationError.invalid }
                    try visit(nested, depth: depth + 1, ancestorNames: names, ancestorIndices: indices)
                }
            }
        }
        try visit(groups, depth: 0)
        let original = SourceDocument(data: data)
        if requireInspection {
            guard original.root != nil else { throw BoardImportPreviewError.inspectionUnavailable }
            guard !original.hasDuplicateObjectKeys else { throw BoardImportPreviewError.ambiguousObjectKeys }
        }
        for card in cards { _ = try DashboardConfiguration(title: "Validation", cards: [card]).validated() }
        guard Set(cards.map(\.id)).count == cards.count else { throw ConfigurationError.invalid }
        let projection = BoardImportReport.homepage(document: original, deployment: deployment)
        let report = BoardImportReport(entries: projection.entries,
            normalization: "Projection outcomes describe available source translations, not selected cards. Services encounter order and groups are retained. Source layout settings are unavailable; no columns, tabs, headers or bookmark interleaving are inferred. Independent Beszel Computers cards are not part of this source inventory.",
            unavailableReason: projection.unavailableReason)
        return Self(cards: cards, sections: sections, report: report, document: original.redactedForBoardInspection())
    }

    /// Compatibility callers still receive the historic independent Computers card and32-card cap.
    func compatibilityConfiguration() throws -> DashboardConfiguration {
        let normalization = Self.legacyNormalization
        let computers = DashboardConfiguration.Card(id: "computers", type: "hosts", title: "Computers", binding: .init(source: "beszel"),
            notice: "Independent Beszel host source; not inferred from Homepage service links. " + normalization)
        let legacyCards = cards.map { card in
            var result = card
            result.notice = card.notice?.replacingOccurrences(of: Self.projectionNormalization, with: Self.legacyNormalization)
            return result
        }
        return try DashboardConfiguration(title: "Home", cards: [computers] + legacyCards,
            sections: [.init(id: "beszel-computers", title: "Computers", cardIDs: ["computers"])] + sections).validated()
    }

    private static let hexLookup: [UInt8] = Array("0123456789abcdef".utf8)

    private static func hexDigest(_ digest: SHA256.Digest) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hexLookup[Int(byte >> 4)])
            bytes.append(hexLookup[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    public func baseline(deployment: DeploymentConfiguration) throws -> SourceLayoutBaseline {
        _ = try deployment.validated()
        guard let url = deployment.boardURL else { throw DashboardOwnershipError.unavailableSource }
        let connection = try SourceLayoutConnection(provider: "homepage", boardURL: url, authorization: deployment.boardAuthorization)
        var sourcesByID: [String: OperationalSource] = Dictionary(minimumCapacity: deployment.sources.count)
        for source in deployment.sources where sourcesByID[source.id] == nil {
            sourcesByID[source.id] = source
        }
        let encoder = JSONEncoder()
        let entities = try cards.map { card -> SourceLayoutBaseline.Card in
            var identity: SourceLayoutMatchKey?
            if let source = sourcesByID[card.binding.source], let binding = source.homepage {
                let transport = try SourceLayoutConnection(provider: "homepage-widget", boardURL: source.endpoint, authorization: source.authorization)
                let material = try encoder.encode([transport.fingerprint, binding.group, binding.service, String(binding.index), source.homepageBeszel?.systemID ?? ""])
                identity = .binding(Self.hexDigest(SHA256.hash(data: material)))
            }
            return .init(id: card.id, identity: identity, card: card)
        }
        return try SourceLayoutBaseline(connection: connection, cards: entities, sections: sections.map {
            .init(id: $0.id, identity: nil, title: $0.title, cardIDs: $0.cardIDs)
        }, unsupported: [
            "Services API encounter order and grouping are available. Source title, columns, tabs, header settings and bookmark interleaving are unavailable and are not inferred.",
            "Independent native Computers cards stay native-only; no Homepage host widget is inferred. Unsupported translations remain selectable or inspectable in original coverage."
        ]).validated()
    }

    public func evidence(selecting mappings: [String: String]) throws -> BoardImportEvidence {
        let sourceIDs = cards.map(\.id)
        guard Set(mappings.keys).isSubset(of: Set(sourceIDs)) else { throw DashboardOwnershipError.invalidSelection }
        let evidence = BoardImportEvidence(document: document, report: report, cardIDs: sourceIDs)
        guard evidence.root != nil else { throw ConfigurationError.tooLarge }
        let selected = sourceIDs.filter { mappings[$0] != nil }
        return try evidence.selecting(sourceCardIDs: selected, nativeCardIDs: selected.compactMap { mappings[$0] })
    }
}
