import Foundation

public enum BoardImportPreviewError: LocalizedError {
    case ambiguousObjectKeys
    case inspectionUnavailable
    public var errorDescription: String? {
        switch self {
        case .ambiguousObjectKeys:
            "The board contains duplicate object keys. Its import outcomes are ambiguous; correct the source configuration before previewing."
        case .inspectionUnavailable:
            "The board cannot be fully inspected within the source-data limits. Import was stopped because field identity and ambiguity cannot be verified. Your saved layout is unchanged."
        }
    }
}

/// Transient preview. Persist only the bounded, redacted BoardImportEvidence projection.
public struct BoardImportPreview: Sendable {
    public let configuration: DashboardConfiguration
    public let report: BoardImportReport
    public let document: SourceDocument
}

public struct BoardImportReport: Sendable {
    public enum Outcome: String, Sendable { case retainedForInspection, applied, translated, unsupported, normalized }
    public struct Entry: Sendable {
        public let path: SourceFieldPath
        public let outcome: Outcome
        public let reason: String
    }
    public let entries: [Entry]
    public let normalization: String
    public let unavailableReason: String?

    static func homepage(document: SourceDocument, deployment: DeploymentConfiguration) -> Self {
        var entries: [Entry] = []
        var invalidPathCount = 0
        func record(_ path: [SourceFieldPath.Component], _ outcome: Outcome, _ reason: String) {
            guard let path = try? SourceFieldPath(components: path) else { invalidPathCount += 1; return }
            entries.append(.init(path: path, outcome: outcome, reason: reason))
        }
        func object(_ value: SourceValue) -> [SourceField] {
            if case .object(let fields) = value { return fields }; return []
        }
        func value(_ fields: [SourceField], _ key: String) -> SourceValue? { fields.first { $0.name == key }?.value }
        func string(_ fields: [SourceField], _ key: String) -> String? {
            if case .string(let text) = value(fields, key) { return text }; return nil
        }
        // Match the legacy Foundation decoder exactly, including booleans and numeric coercion.
        // Parsing the isolated token uses NSNumber.stringValue rather than Decimal equality.
        func legacyIndex(_ value: SourceValue?) -> String? {
            let token: String
            switch value {
            case .boolean(let flag): token = flag ? "true" : "false"
            case .number(let number): token = number
            default: return nil
            }
            guard let number = (try? JSONSerialization.jsonObject(with: Data(token.utf8), options: [.fragmentsAllowed])) as? NSNumber else { return nil }
            return number.stringValue
        }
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
        func visit(_ groups: SourceValue, _ path: [SourceFieldPath.Component], ancestorNames: [String] = []) {
            guard case .array(let groups) = groups else { return }
            for (groupIndex, group) in groups.enumerated() {
                let groupPath = path + [.index(groupIndex)]
                let groupFields = object(group)
                let groupName = string(groupFields, "name")
                let names = ancestorNames + [groupName ?? ""]
                let indices = groupPath.compactMap { component -> Int? in
                    if case .index(let index) = component { return index }; return nil
                }
                let layout = try? HomepageLayoutProjection.group(names: names, indices: indices)
                record(groupPath, .normalized, layout?.titleNotice ?? "Group ancestry is retained in section labels and typed source locations; native sections remain flat and preserve source order. Empty groups remain in the source evidence but do not create cards.")
                for field in groupFields where field.name != "services" && field.name != "groups" {
                    record(groupPath + [.key(field.name)], field.name == "name" ? .applied : .retainedForInspection,
                           field.name == "name" ? "Used in the native section breadcrumb when the group contains cards; the exact group remains at its typed source location." : "Group metadata is inspectable but not applied to the native layout.")
                }
                if case .array(let services) = value(groupFields, "services") {
                    for (serviceIndex, service) in services.enumerated() {
                        let servicePath = groupPath + [.key("services"), .index(serviceIndex)]
                        let serviceFields = object(service)
                        let serviceName = string(serviceFields, "name")
                        for field in serviceFields where field.name != "widgets" {
                            record(servicePath + [.key(field.name)], field.name == "name" ? .applied : .retainedForInspection,
                                   field.name == "name" ? "Used for card title and explicit source binding." : "Service metadata is inspectable but not applied; links do not infer a data source.")
                        }
                        guard case .array(let widgets) = value(serviceFields, "widgets"), !widgets.isEmpty else {
                            record(servicePath + [.key("widgets")], .unsupported, "Absent, empty or malformed widget collection produces an explanatory unsupported card.")
                            continue
                        }
                        for (widgetPosition, widget) in widgets.enumerated() {
                            let widgetPath = servicePath + [.key("widgets"), .index(widgetPosition)]
                            let fields = object(widget)
                            let widgetType = string(fields, "type")
                            let widgetIndex = legacyIndex(value(fields, "index"))
                            let source: OperationalSource?
                            if let groupName, let serviceName, let widgetIndex {
                                source = sourcesByBinding[.init(group: groupName, service: serviceName, index: widgetIndex)]
                            } else {
                                source = nil
                            }
                            let supportedType = widgetType == "customapi" || widgetType == "beszel"
                            record(widgetPath, supportedType && source != nil ? .retainedForInspection : .unsupported,
                                   supportedType && source != nil
                                   ? "Original widget array position; declared index is a separate binding field. See candidate card notes for provider acceptance."
                                   : "Unsupported widget type, malformed widget or absent explicit source binding; an explanatory card is produced.")
                            for field in fields where field.name != "mappings" {
                                let bindingKey = field.name == "type" || field.name == "index" || field.name == "service_name" || field.name == "service_group"
                                record(widgetPath + [.key(field.name)], bindingKey ? .translated : .retainedForInspection,
                                       bindingKey ? "Consulted for explicit provider/source binding; not a native presentation field." : "Original widget metadata is retained for inspection; application is provider-specific and described by candidate notes.")
                            }
                            let mappingsPath = widgetPath + [.key("mappings")]
                            guard let mappingsValue = value(fields, "mappings") else {
                                record(mappingsPath, .translated, "Mappings absent; custom-API candidates use configured source fields. Typed providers use their own field contract.")
                                continue
                            }
                            guard case .array(let mappings) = mappingsValue else {
                                record(mappingsPath, .unsupported, "Mappings are not an array; custom-API candidates select no fields.")
                                continue
                            }
                            let canBindCustomAPI = widgetType == "customapi"
                                && source != nil
                                && source?.homepageBeszel == nil
                                && string(fields, "service_name") == serviceName
                                && string(fields, "service_group") == groupName
                            let allowedFieldKeys: Set<String> = canBindCustomAPI
                                ? Set(source!.fields.map(\.key))
                                : []
                            for (mappingIndex, mapping) in mappings.enumerated() {
                                let mappingPath = mappingsPath + [.index(mappingIndex)]
                                let mappingFields = object(mapping)
                                let key = string(mappingFields, "field")
                                let outcome: Outcome
                                let reason: String
                                if !canBindCustomAPI {
                                    outcome = .unsupported; reason = "No accepted custom-API field binding; inspect the candidate's provider/binding notice."
                                } else if let key, allowedFieldKeys.contains(key) {
                                    outcome = .applied; reason = "Selected configured source field, preserving mapping order; string label overrides its card label. Other mapping properties are not applied."
                                } else if let key, let freshness = source?.freshness,
                                          key == freshness.stateKey || key == freshness.ageKey || key == freshness.timestampKey {
                                    outcome = .translated; reason = "Translated into freshness status/sample time, not a displayed scalar field."
                                } else {
                                    outcome = .unsupported; reason = "Missing/non-string field or no matching configured field. Original mapping remains inspectable; no value was substituted."
                                }
                                record(mappingPath, outcome, reason)
                                for field in mappingFields {
                                    if field.name == "label", string(mappingFields, "label") == nil {
                                        record(mappingPath + [.key(field.name)], .unsupported, "Only a string label is applied. This original value is inspectable but not used as a card label.")
                                    } else {
                                        let isMappingKey = field.name == "field" || field.name == "label"
                                        record(mappingPath + [.key(field.name)], isMappingKey ? outcome : .retainedForInspection,
                                               isMappingKey ? reason : "Unknown mapping property retained for inspection, not applied to native formatting.")
                                    }
                                }
                            }
                        }
                    }
                }
                if let nested = value(groupFields, "groups") { visit(nested, groupPath + [.key("groups")], ancestorNames: names) }
            }
        }
        if let root = document.root { visit(root, []) }
        return .init(entries: entries, normalization: "Native layout uses two columns and standard density. Web styling, links and refresh settings are not applied. An independent Beszel host card is added. This report does not claim lossless rendering.", unavailableReason: document.unavailableReason ?? (invalidPathCount == 0 ? nil : "Report incomplete: \(invalidPathCount) source paths exceed inspection limits. The source document remains separately inspectable."))
    }
}

extension SourceDocument {
    private static let redactedBoardTransportKeys: Set<String> = [
        "headers", "header", "auth", "authentication", "environment", "env", "href", "endpoint", "sitemonitor"
    ]

    /// Matches `(^|\s)//[^\s]+` without compiling an NSRegularExpression per string.
    private static func containsProtocolRelativeURL(_ text: String) -> Bool {
        var idx = text.startIndex
        let end = text.endIndex
        while idx < end {
            let next = text.index(after: idx)
            if text[idx] == "/", next < end, text[next] == "/" {
                let afterSlashes = text.index(after: next)
                if afterSlashes < end, !text[afterSlashes].isWhitespace {
                    if idx == text.startIndex || text[text.index(before: idx)].isWhitespace {
                        return true
                    }
                }
            }
            idx = next
        }
        return false
    }

    /// Import configuration is more sensitive than measurement payloads; hide entire transport containers.
    func redactedForBoardInspection() -> SourceDocument {
        func redact(_ value: SourceValue) -> SourceValue {
            switch value {
            case .object(let fields):
                return .object(fields.map { field in
                    let key = field.name.lowercased().filter { $0.isLetter || $0.isNumber }
                    let hidden = Self.isCredentialKey(field.name)
                        || Self.redactedBoardTransportKeys.contains(key)
                        || key.contains("url")
                    return SourceField(name: field.name, value: hidden ? .redacted : redact(field.value))
                })
            case .array(let values): return .array(values.map(redact))
            case .string(let text):
                // Also catches embedded URLs under unfamiliar keys and in arrays.
                let hasURL = text.contains("://") || (text.contains("//") && Self.containsProtocolRelativeURL(text))
                return hasURL ? .redacted : value
            default: return value
            }
        }
        return SourceDocument(root: root.map(redact), unavailableReason: unavailableReason)
    }
}
