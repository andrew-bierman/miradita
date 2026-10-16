import Foundation

private final class OperationalNoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public protocol OperationalProviding: Sendable {
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot
}

public actor OperationalClient: OperationalProviding {
    private struct ActivityEntry {
        let source: OperationalSource
        var feed: AgentActivityFeed
        var requestID: UUID
    }
    private var activityFeeds: [String: ActivityEntry] = [:]
    private let session: URLSession
    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        session = URLSession(configuration: configuration, delegate: OperationalNoRedirect(), delegateQueue: nil)
    }
    init(session: URLSession) { self.session = session }

    public func fetch(source: OperationalSource, now: Date = Date()) async throws -> WidgetSnapshot {
        _ = try source.validated()
        guard let binding = source.activity else {
            activityFeeds.removeValue(forKey: source.id)
            return OperationalSnapshots.decode(try await requestData(source.endpoint), source: source, now: now)
        }
        let requestID = UUID()
        if activityFeeds[source.id]?.source != source {
            if activityFeeds.count >= 32, let key = activityFeeds.keys.sorted().first { activityFeeds.removeValue(forKey: key) }
            activityFeeds[source.id] = ActivityEntry(source: source, feed: AgentActivityFeed(host: binding.host, provider: binding.provider), requestID: requestID)
        }
        activityFeeds[source.id]?.requestID = requestID
        do {
            let data = try await requestData(source.endpoint)
            guard var entry = activityFeeds[source.id], entry.requestID == requestID else { throw CancellationError() }
            try entry.feed.ingest(data, now: now)
            activityFeeds[source.id] = entry
            return AgentActivitySnapshots.project(entry.feed, source: source, now: now)
        } catch {
            guard !(error is CancellationError), !Task.isCancelled else { throw CancellationError() }
            guard var entry = activityFeeds[source.id], entry.requestID == requestID else { throw CancellationError() }
            entry.feed.markUnavailable()
            activityFeeds[source.id] = entry
            let issue: WidgetIssue = error as? DashboardError == .authentication ? .authentication : .unavailable
            return AgentActivitySnapshots.project(entry.feed, source: source, now: now).failing(issue)
        }
    }
    public func fetchConfiguredBoard(deployment: DeploymentConfiguration) async throws -> DashboardConfiguration {
        let deployment = try deployment.validated()
        guard let url = deployment.boardURL else { throw ConfigurationError.invalid }
        return try Self.decodeConfiguredBoard(await requestData(url), deployment: deployment)
    }

    /// Rich import preview; original candidate-only APIs remain unchanged.
    public func fetchConfiguredBoardPreview(deployment: DeploymentConfiguration) async throws -> BoardImportPreview {
        let deployment = try deployment.validated()
        guard let url = deployment.boardURL else { throw ConfigurationError.invalid }
        return try Self.decodeConfiguredBoardPreview(await requestData(url), deployment: deployment)
    }

    static func decodeConfiguredBoardPreview(_ data: Data, deployment: DeploymentConfiguration) throws -> BoardImportPreview {
        let configuration = try decodeConfiguredBoard(data, deployment: deployment)
        let original = SourceDocument(data: data)
        guard !original.hasDuplicateObjectKeys else { throw BoardImportPreviewError.ambiguousObjectKeys }
        let report = BoardImportReport.homepage(document: original, deployment: deployment)
        let document = original.redactedForBoardInspection()
        var candidate = configuration
        candidate.importEvidence = BoardImportEvidence(document: document, report: report, cardIDs: candidate.cards.map(\.id))
        return BoardImportPreview(configuration: candidate, report: report, document: document)
    }

    static func decodeConfiguredBoard(_ data: Data, deployment: DeploymentConfiguration) throws -> DashboardConfiguration {
        _ = try deployment.validated()
        guard data.count <= DashboardConfiguration.maximumBytes,
              let groups = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw ConfigurationError.invalid
        }
        let normalization = "Native layout: two columns, standard density; web styling, links and refresh settings are not imported."
        var cards: [DashboardConfiguration.Card] = [.init(id: "computers", type: "hosts", title: "Computers",
            binding: .init(source: "beszel"), notice: "Independent Beszel host source; not inferred from Homepage service links. " + normalization)]
        var sections: [DashboardConfiguration.Section] = [.init(id: "beszel-computers", title: "Computers", cardIDs: ["computers"])]
        var seen = Set<String>()
        var groupOrdinal = 0
        func appendUnsupported(title: String, reason: String) throws {
            guard cards.count < 32 else { throw ConfigurationError.invalid }
            cards.append(.init(id: "homepage-unsupported-\(cards.count)", type: "unsupported", title: title,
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
                        guard cards.count < 32 else { throw ConfigurationError.invalid }
                        guard let widget = rawWidget as? [String: Any] else {
                            try appendUnsupported(title: name, reason: "Malformed widget: expected an object.")
                            continue
                        }
                        guard let widgetType = widget["type"] as? String, ["customapi", "beszel"].contains(widgetType) else {
                            try appendUnsupported(title: name, reason: "Unsupported widget type: only explicitly bound customapi and Beszel widgets are imported.")
                            continue
                        }
                        let source = deployment.sources.first {
                            $0.homepage?.service == name && $0.homepage?.group == groupName
                                && $0.homepage.map { String($0.index) } == (widget["index"] as? NSNumber)?.stringValue
                        }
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
                        let allowed = source.fields.map(\.key)
                        var keys: [String] = [], labels: [String: String] = [:]
                        var translated = 0, unsupported = 0
                        let hasMappings = widget.keys.contains("mappings")
                        let mappings = widget["mappings"] as? [Any]
                        for rawMapping in mappings ?? [] {
                            guard let mapping = rawMapping as? [String: Any], let field = mapping["field"] as? String else {
                                unsupported += 1; continue
                            }
                            if allowed.contains(field) {
                                guard !keys.contains(field) else { throw ConfigurationError.invalid }
                                keys.append(field)
                                if let label = mapping["label"] as? String { labels[field] = label }
                            } else if let freshness = source.freshness,
                                      [freshness.stateKey, freshness.ageKey, freshness.timestampKey].compactMap({ $0 }).contains(field) {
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
        return try DashboardConfiguration(title: "Home", cards: cards, sections: sections).validated()
    }

    private func requestData(_ url: URL) async throws -> Data {
        try Task.checkCancellation()
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let response = response as? HTTPURLResponse else { throw DashboardError.invalidResponse }
            if response.statusCode == 401 || response.statusCode == 403 { throw DashboardError.authentication }
            guard (200..<300).contains(response.statusCode) else { throw DashboardError.http(response.statusCode) }
            guard response.expectedContentLength <= 262_144 else { throw DashboardError.invalidResponse }
            var buffer = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard buffer.count < 262_144 else { throw DashboardError.invalidResponse }
                buffer.append(byte)
            }
            return buffer
        } catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch let error as DashboardError { throw error }
        catch { throw DashboardError.unavailable }
    }

}
