import Foundation

private final class OperationalNoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public protocol OperationalProviding: Sendable {
    var authorizationRevision: UInt64 { get async }
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot
}
public extension OperationalProviding { var authorizationRevision: UInt64 { get async { 0 } } }

public actor OperationalClient: OperationalProviding {
    private struct ActivityEntry {
        let source: OperationalSource
        var feed: AgentActivityFeed
        var requestID: UUID
    }
    private var activityFeeds: [String: ActivityEntry] = [:]
    private var activityAuthorizationRevision: UInt64?
    private let session: URLSession
    public let authorization: SourceAuthorizationService
    public var authorizationRevision: UInt64 { get async { await authorization.revision } }
    public init(authorization: SourceAuthorizationService = SourceAuthorizationService()) {
        self.authorization = authorization
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        session = URLSession(configuration: configuration, delegate: OperationalNoRedirect(), delegateQueue: nil)
    }
    init(session: URLSession, authorization: SourceAuthorizationService = SourceAuthorizationService()) { self.session = session; self.authorization = authorization }

    public func fetch(source: OperationalSource, now: Date = Date()) async throws -> WidgetSnapshot {
        _ = try source.validated()
        let credentialRevision = await authorization.revision
        if activityAuthorizationRevision != credentialRevision {
            activityFeeds.removeAll()
            activityAuthorizationRevision = credentialRevision
        }
        guard let binding = source.activity else {
            activityFeeds.removeValue(forKey: source.id)
            let data = try await requestData(source.endpoint, reference: source.authorization)
            try await authorization.check(revision: credentialRevision)
            return OperationalSnapshots.decode(data, source: source, now: now)
        }
        let requestID = UUID()
        if activityFeeds[source.id]?.source != source {
            if activityFeeds.count >= 32, let key = activityFeeds.keys.sorted().first { activityFeeds.removeValue(forKey: key) }
            activityFeeds[source.id] = ActivityEntry(source: source, feed: AgentActivityFeed(host: binding.host, provider: binding.provider), requestID: requestID)
        }
        activityFeeds[source.id]?.requestID = requestID
        do {
            let data = try await requestData(source.endpoint, reference: source.authorization)
            try await authorization.check(revision: credentialRevision)
            guard var entry = activityFeeds[source.id], entry.requestID == requestID else { throw CancellationError() }
            try entry.feed.ingest(data, now: now)
            activityFeeds[source.id] = entry
            return AgentActivitySnapshots.project(entry.feed, source: source, now: now)
        } catch {
            try await authorization.check(revision: credentialRevision)
            guard !(error is CancellationError), !Task.isCancelled else { throw CancellationError() }
            guard var entry = activityFeeds[source.id], entry.requestID == requestID else { throw CancellationError() }
            entry.feed.markUnavailable()
            activityFeeds[source.id] = entry
            let issue: WidgetIssue = error as? DashboardError == .authentication || error is SourceAuthorizationError ? .authentication : .unavailable
            return AgentActivitySnapshots.project(entry.feed, source: source, now: now).failing(issue, receivedAt: now)
        }
    }
    public func fetchConfiguredBoard(deployment: DeploymentConfiguration) async throws -> DashboardConfiguration {
        let deployment = try deployment.validated()
        guard let url = deployment.boardURL else { throw ConfigurationError.invalid }
        return try Self.decodeConfiguredBoard(await requestData(url, reference: deployment.boardAuthorization), deployment: deployment)
    }

    /// Rich import preview; original candidate-only APIs remain unchanged.
    public func fetchConfiguredBoardPreview(deployment: DeploymentConfiguration) async throws -> BoardImportPreview {
        let deployment = try deployment.validated()
        guard let url = deployment.boardURL else { throw ConfigurationError.invalid }
        return try Self.decodeConfiguredBoardPreview(await requestData(url, reference: deployment.boardAuthorization), deployment: deployment)
    }

    static func decodeConfiguredBoardPreview(_ data: Data, deployment: DeploymentConfiguration) throws -> BoardImportPreview {
        let original = SourceDocument(data: data)
        guard original.root != nil else { throw BoardImportPreviewError.inspectionUnavailable }
        guard !original.hasDuplicateObjectKeys else { throw BoardImportPreviewError.ambiguousObjectKeys }
        let configuration = try decodeConfiguredBoard(data, deployment: deployment)
        let report = BoardImportReport.homepage(document: original, deployment: deployment)
        let document = original.redactedForBoardInspection()
        var candidate = configuration
        candidate.importEvidence = BoardImportEvidence(document: document, report: report, cardIDs: candidate.cards.map(\.id))
        return BoardImportPreview(configuration: candidate, report: report, document: document)
    }

    static func decodeConfiguredBoard(_ data: Data, deployment: DeploymentConfiguration) throws -> DashboardConfiguration {
        try HomepageLayoutInventory.decodeProjection(data, deployment: deployment, requireInspection: false).compatibilityConfiguration()
    }

    /// All source items reach review before the selected renderer configuration is validated.
    public func fetchConfiguredBoardInventory(deployment: DeploymentConfiguration) async throws -> HomepageLayoutInventory {
        let deployment = try deployment.validated()
        guard let url = deployment.boardURL else { throw ConfigurationError.invalid }
        return try HomepageLayoutInventory.decode(await requestData(url, reference: deployment.boardAuthorization), deployment: deployment)
    }

    public func fetchDeployment(url: URL, reference: SourceAuthorizationReference? = nil) async throws -> DeploymentConfiguration {
        try DeploymentConfiguration.validateEndpoint(url)
        return try DeploymentConfiguration.decode(await requestData(url, reference: reference))
    }

    private func requestData(_ url: URL, reference: SourceAuthorizationReference? = nil) async throws -> Data {
        try Task.checkCancellation()
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let revision = await authorization.revision
        let header = try await authorization.header(for: url, reference: reference)
        try await authorization.check(revision: revision)
        request.setValue(header, forHTTPHeaderField: "Authorization")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let response = response as? HTTPURLResponse else { throw DashboardError.invalidResponse }
            if response.statusCode == 401 || response.statusCode == 403 {
                if reference != nil { throw SourceAuthorizationError.credentialsRejected }
                throw DashboardError.authentication
            }
            guard (200..<300).contains(response.statusCode) else { throw DashboardError.http(response.statusCode) }
            guard response.expectedContentLength <= 262_144 else { throw DashboardError.invalidResponse }
            var buffer = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard buffer.count < 262_144 else { throw DashboardError.invalidResponse }
                buffer.append(byte)
            }
            try await authorization.check(revision: revision)
            return buffer
        } catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch let error as DashboardError { throw error }
        catch let error as SourceAuthorizationError { throw error }
        catch { throw DashboardError.unavailable }
    }

}
