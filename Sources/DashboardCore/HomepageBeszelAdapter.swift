import Foundation

/// Homepage owns Beszel authentication. This binding selects only the public widget projection.
public struct HomepageBeszelBinding: Codable, Hashable, Sendable {
    public var systemID: String?
    public init(systemID: String? = nil) { self.systemID = systemID }
    public var defaultFields: [String] { systemID == nil ? ["systems", "up"] : ["name", "status", "cpu", "memory"] }
    public var fields: [OperationalField] {
        if systemID == nil {
            return [.init(key: "systems", label: "Systems", kind: .count), .init(key: "up", label: "Up / total")]
        }
        return [.init(key: "name", label: "Name"), .init(key: "status", label: "Status"),
                .init(key: "updated", label: "Updated"), .init(key: "cpu", label: "CPU", kind: .number, unit: "%"),
                .init(key: "memory", label: "Memory", kind: .number, unit: "%"),
                .init(key: "disk", label: "Disk", kind: .number, unit: "%"),
                .init(key: "network", label: "Network", kind: .number, unit: "B/s")]
    }

    public static func endpoint(origin: URL, homepage: OperationalSource.HomepageBinding) throws -> URL {
        let origin = try ServerAddress(origin.absoluteString)
        guard homepage.index >= 0, homepage.index < 32, !homepage.group.isEmpty, !homepage.service.isEmpty,
              homepage.group.count <= 120, homepage.service.count <= 120,
              var parts = URLComponents(url: origin.url, resolvingAgainstBaseURL: false) else { throw ConfigurationError.invalid }
        parts.path = "/api/services/proxy"
        parts.queryItems = [.init(name: "group", value: homepage.group), .init(name: "service", value: homepage.service),
                            .init(name: "index", value: String(homepage.index)), .init(name: "endpoint", value: "systems")]
        // Homepage's URLSearchParams parser uses form semantics: literal plus must be escaped.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw ConfigurationError.invalid }
        try DeploymentConfiguration.validateEndpoint(url, allowsHomepageSystems: true)
        return url
    }

    func validate(source: OperationalSource) throws {
        guard systemID.map({ !$0.isEmpty && $0.count <= 120 }) ?? true,
              source.presentation == .statistics, source.activity == nil, source.freshness == nil,
              Set(source.fields.map(\.key)) == Set(fields.map(\.key)),
              let homepage = source.homepage,
              var parts = URLComponents(url: source.endpoint, resolvingAgainstBaseURL: false),
              parts.percentEncodedPath == "/api/services/proxy",
              parts.percentEncodedQuery != nil else { throw ConfigurationError.invalid }
        // Decode only literal query '+' as space. %2B must remain a literal plus.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        guard let query = parts.queryItems, query.count == 4,
              Set(query.map(\.name)) == Set(["group", "service", "index", "endpoint"]),
              query.first(where: { $0.name == "group" })?.value == homepage.group,
              query.first(where: { $0.name == "service" })?.value == homepage.service,
              query.first(where: { $0.name == "index" })?.value == String(homepage.index),
              query.first(where: { $0.name == "endpoint" })?.value == "systems" else { throw ConfigurationError.invalid }
    }

    /// Nil means malformed or incompatible metadata; the importer keeps an explanatory card.
    func importedFields(widget: [String: Any]) -> [String]? {
        if let raw = widget["systemId"], !(raw is String) { return nil }
        guard (widget["systemId"] as? String) == systemID else { return nil }
        if let version = widget["version"] {
            let supported = (version as? String).map { ["1", "2"].contains($0) }
                ?? (version as? NSNumber).map { String(cString: $0.objCType) != "c" && ["1", "2"].contains($0.stringValue) } ?? false
            guard supported else { return nil }
        }
        // Homepage withWidgetFields uses defaults for absent or null field selections.
        guard let rawFields = widget["fields"], !(rawFields is NSNull) else { return defaultFields }
        guard let chosen = rawFields as? [String], !chosen.isEmpty,
              Set(chosen).count == chosen.count, chosen.allSatisfy({ fields.map(\.key).contains($0) }) else { return nil }
        return chosen
    }
}

public enum HomepageBeszelAdapter {
    private struct Page: Decodable {
        let page: Int, perPage: Int, totalPages: Int, totalItems: Int
        let items: [System]
    }
    private struct System: Decodable {
        let id: String
        let name: String?
        let status: String?
        let updated: String?
        let info: Info?
        enum CodingKeys: String, CodingKey { case id, name, status, updated, info }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(String.self, forKey: .id)
            name = try? values.decode(String.self, forKey: .name)
            status = try? values.decode(String.self, forKey: .status)
            updated = try? values.decode(String.self, forKey: .updated)
            info = try? values.decode(Info.self, forKey: .info)
        }
    }
    private struct Info: Decodable {
        let cpu: Double?, mp: Double?, dp: Double?, bb: Double?, b: Double?
        enum CodingKeys: String, CodingKey { case cpu, mp, dp, bb, b }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            cpu = try? values.decode(Double.self, forKey: .cpu)
            mp = try? values.decode(Double.self, forKey: .mp)
            dp = try? values.decode(Double.self, forKey: .dp)
            bb = try? values.decode(Double.self, forKey: .bb)
            b = try? values.decode(Double.self, forKey: .b)
        }
    }

    public static func decode(_ data: Data, source: OperationalSource, now: Date) -> WidgetSnapshot {
        let document = SourceDocument(data: data)
        let provenance = "Homepage Beszel systems proxy — independent of direct Beszel"
        func config(_ family: WidgetConfig.Family, suffix: String = "") -> WidgetConfig {
            .init(id: source.id, title: source.title, family: family, source: provenance + suffix,
                  staleAfter: source.staleAfter, provenance: source.provenance ?? .live)
        }
        func unsupported(_ reason: String) -> WidgetSnapshot {
            .init(config: config(.unsupported), value: .unsupported(reason), sampledAt: nil, issue: .unsupported, sourceDocument: document, failureValuePolicy: .retainLastSuccessful)
        }
        guard let binding = source.homepageBeszel, (try? source.validated()) != nil else {
            return unsupported("Homepage Beszel requires a matching systems proxy source binding.")
        }
        guard document.root != nil else {
            return unsupported("Homepage Beszel summary could not be validated. " + (document.unavailableReason ?? "Source inspection is unavailable."))
        }
        guard !document.hasDuplicateObjectKeys else {
            return unsupported("Homepage Beszel returned duplicate JSON field names. The source document is retained, but its summary is ambiguous.")
        }
        guard data.count <= 262_144, let page = try? JSONDecoder().decode(Page.self, from: data),
              page.page == 1, (1...500).contains(page.perPage), page.totalPages >= 0, page.totalItems >= 0,
              page.items.count <= page.perPage, page.items.count <= page.totalItems,
              page.totalPages == (page.totalItems == 0 ? 0 : (page.totalItems - 1) / page.perPage + 1),
              page.items.allSatisfy({ !$0.id.isEmpty && $0.id.count <= 120 }),
              Set(page.items.map(\.id)).count == page.items.count else {
            return unsupported("Homepage Beszel returned an invalid systems page or error envelope. Check the Homepage widget and its server-side credentials.")
        }
        let incomplete = page.totalPages > 1 || page.totalItems != page.items.count
        var values: [String: StatisticValue] = [:]
        let sampledAt: Date?
        func text(_ string: String?) -> StatisticValue {
            guard let string, !string.isEmpty, string.count <= 512 else { return .missing }
            return .text(string)
        }
        func number(_ number: Double?, percent: Bool = false) -> StatisticValue {
            guard let number, number.isFinite, number >= 0, !percent || number <= 100 else { return .missing }
            return .number(number)
        }
        if let selection = binding.systemID {
            // Match the upstream ID-or-name lookup; ambiguous friendly names are not silently selected.
            let matches = page.items.filter { $0.id == selection || $0.name == selection }
            guard matches.count == 1, let item = matches.first else {
                return unsupported(incomplete
                    ? "Selected system is absent or ambiguous in Homepage's bounded first page; additional systems were not fetched."
                    : "Selected system is absent or ambiguous in the Homepage widget response. Check its systemId.")
            }
            sampledAt = item.updated.flatMap(PBDate.parse)
            let networkBytesPerSecond = item.info?.bb.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
                ?? item.info?.b.flatMap { $0.isFinite && $0 >= 0 ? $0 * 1_048_576 : nil }
            values = ["name": text(item.name), "status": text(item.status),
                      "updated": sampledAt == nil ? .missing : text(item.updated),
                      "cpu": number(item.info?.cpu, percent: true), "memory": number(item.info?.mp, percent: true),
                      "disk": number(item.info?.dp, percent: true), "network": number(networkBytesPerSecond)]
        } else {
            guard !incomplete else {
                return unsupported("Homepage returned only \(page.items.count) of \(page.totalItems) systems. Up/total cannot be calculated reliably from its bounded first page.")
            }
            values["systems"] = .number(Double(page.totalItems))
            values["up"] = page.items.allSatisfy({ $0.status != nil })
                ? .text("\(page.items.filter { $0.status == "up" }.count)/\(page.totalItems)") : .missing
            let times = page.items.compactMap { $0.updated.flatMap(PBDate.parse) }
            sampledAt = times.count == page.items.count ? times.min() : nil
        }
        let payload = binding.fields.map { field in
            Statistic(id: field.key, label: source.fields.first(where: { $0.key == field.key })?.label ?? field.label,
                      value: values[field.key] ?? .missing, unit: field.unit)
        }
        return .init(config: config(.statistics, suffix: incomplete ? " — selected system from bounded first page" : ""),
                     value: .statistics(payload), sampledAt: sampledAt, sourceDocument: document, failureValuePolicy: .retainLastSuccessful)
    }
}
