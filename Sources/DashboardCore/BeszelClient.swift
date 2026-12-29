import Foundation

private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
public actor BeszelClient: DashboardProvider, HostHistoryArchive {
    private let baseURL: URL
    private let session: URLSession
    private let now: @Sendable () -> Date
    private let decoder = JSONDecoder()
    private var token: String?
    private var identity: SessionIdentity?
    /// When the hub last issued this session's token. Nil until the hub has confirmed a restored one.
    private(set) var tokenIssuedAt: Date?
    /// True only after the hub itself rejected this session's token.
    public private(set) var authenticationInvalidated = false
    /// The token the hub rejected. Another window or device may have saved a newer one since.
    private(set) var rejectedToken: String?
    static let renewalInterval: TimeInterval = 12 * 60 * 60
    private static let maximumConcurrentRequests = 6
    /// The last history each computer answered with, shown while its history request fails.
    private var lastHistory: [String: [MetricPoint]] = [:]
    private struct ArchiveKey: Hashable { let hostID: String; let range: HostHistoryRange }
    private var archived: [ArchiveKey: (loadedAt: Date, points: [MetricPoint])] = [:]
    public init(baseURL: URL) throws {
        try self.init(server: ServerAddress(baseURL.absoluteString))
    }
    public init(server: ServerAddress) throws {
        self.baseURL = server.url
        self.now = { Date() }
        let config = URLSessionConfiguration.ephemeral
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }
    init(session: URLSession, server: ServerAddress, now: @escaping @Sendable () -> Date = { Date() }) {
        self.baseURL = server.url
        self.session = session
        self.now = now
    }
    public func signIn(email: String, password: String) async throws {
        struct Auth: Decodable { let token: String }
        let auth: Auth = try await sendPassword(email: email, password: password)
        guard !auth.token.isEmpty else { throw DashboardError.authentication }
        token = auth.token
        identity = nil
        tokenIssuedAt = now()
    }
    /// Authentication intended for persistence requires the server's stable account identity.
    public func authenticate(email: String, password: String) async throws -> SessionCredential {
        struct Auth: Decodable { struct Record: Decodable { let id: String }; let token: String; let record: Record }
        let auth: Auth = try await sendPassword(email: email, password: password)
        let identity = try SessionIdentity(origin: baseURL, accountID: auth.record.id)
        let credential = try SessionCredential(identity: identity, token: auth.token)
        try Task.checkCancellation()
        token = credential.token
        self.identity = identity
        tokenIssuedAt = now()
        authenticationInvalidated = false
        return credential
    }
    public func restore(_ credential: SessionCredential) throws {
        guard credential.identity.origin == baseURL else { throw DashboardError.unsafeURL }
        token = credential.token
        identity = credential.identity
        tokenIssuedAt = nil
        authenticationInvalidated = false
    }
    /// Asks the hub for a new token. This is the only proof that a session is valid: PocketBase
    /// answers a list request with an expired token as a guest, with 200 and no items.
    /// Only a 401 here ends the session. Any other failure keeps the current token.
    public func validateSession() async throws {
        struct Auth: Decodable { struct Record: Decodable { let id: String }; let token: String; let record: Record? }
        guard let sent = token else { throw DashboardError.authentication }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/collections/users/auth-refresh"))
        request.httpMethod = "POST"
        request.setValue(sent, forHTTPHeaderField: "Authorization")
        let auth: Auth
        do { auth = try await send(request) }
        catch DashboardError.http(401) {
            // A sign-out or a newer token may have replaced the one the hub rejected.
            if token == sent { token = nil; rejectedToken = sent; authenticationInvalidated = true }
            throw DashboardError.authentication
        }
        guard !auth.token.isEmpty, identity == nil || auth.record?.id == identity?.accountID else { throw DashboardError.invalidResponse }
        guard token != nil else { throw DashboardError.authentication }
        token = auth.token
        tokenIssuedAt = now()
    }
    func renewIfDue() async throws {
        if let tokenIssuedAt, now().timeIntervalSince(tokenIssuedAt) < Self.renewalInterval { return }
        try await validateSession()
    }
    /// The token to remember, once the account behind it is known.
    var credential: SessionCredential? {
        guard let identity, let token else { return nil }
        return try? SessionCredential(identity: identity, token: token)
    }
    public func signOut() {
        token = nil
        identity = nil
        session.invalidateAndCancel()
    }
    public func fetch() async throws -> [HostSnapshot] {
        guard token != nil else { throw DashboardError.authentication }
        let records = try await systems()
        // An expired session looks exactly like an account with no computers.
        if records.isEmpty { try await validateSession() }
        for record in records {
            guard Self.isRecordID(record.id) else { throw DashboardError.invalidResponse }
        }
        let histories = try await recentHistories(of: records.map(\.id))
        try Task.checkCancellation()
        // Rebuilt from the current list, so a computer removed from the hub leaves nothing behind.
        var kept: [String: [MetricPoint]] = [:]
        var hosts: [HostSnapshot] = []
        for record in records {
            let loaded = histories[record.id]
            let history = loaded ?? lastHistory[record.id] ?? []
            if loaded != nil || !history.isEmpty { kept[record.id] = history }
            // Older samples must not make fresh readings from the systems list look stale, and their
            // detailed readings must not look current.
            let sampledAt = (loaded == nil ? nil : history.last?.date) ?? record.updated.flatMap(PBDate.parse)
            let summary = record.info?.summary
            hosts.append(HostSnapshot(id: record.id, name: record.name, status: record.status ?? "unknown", sampledAt: sampledAt, cpu: nonnegative(record.info?.cpu), memory: nonnegative(record.info?.mp), disk: nonnegative(record.info?.dp), bytesPerSecond: nonnegative(record.info?.bb) ?? nonnegative(record.info?.b).flatMap { nonnegative($0 * 1_048_576) }, history: history, metrics: loaded?.last?.metrics, uptimeSeconds: nonnegative(record.info?.u), agentVersion: record.info?.v, loadAverage: validLoadAverage(record.info?.la), historyUnavailable: loaded == nil, archive: self, infoSummary: summary?.isEmpty == false ? summary : nil))
        }
        lastHistory = kept
        archived = archived.filter { kept[$0.key.hostID] != nil }
        return hosts.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// The newest 50 entries of the hub's alert history. An entry without an end time is still active.
    public func alerts() async throws -> [HubAlert] {
        let newest = [URLQueryItem(name: "sort", value: "-created"), URLQueryItem(name: "perPage", value: "50")]
        let page: RecordPage<AlertRecord> = try await get("alerts_history", query: newest)
        var records = page.items
        if page.totalPages > 1 {
            // A long-running alert can be older than the newest 50 entries.
            let active: RecordPage<AlertRecord> = try await get("alerts_history", query: newest + [URLQueryItem(name: "filter", value: "resolved = ''")])
            let known = Set(records.map(\.id))
            records += active.items.filter { !known.contains($0.id) }
        }
        return records.map { record in
            let resolved = record.resolved ?? ""
            return HubAlert(id: record.id, hostID: record.system ?? "", name: record.name ?? "", value: record.value,
                            startedAt: record.created.flatMap(PBDate.parse), endedAt: PBDate.parse(resolved), isActive: resolved.isEmpty)
        }
    }
    /// Loads every computer's history, a few at a time. A computer whose request fails is left out.
    /// A rejected session, or every request failing, still fails the refresh.
    private func recentHistories(of ids: [String]) async throws -> [String: [MetricPoint]] {
        var loaded: [String: [MetricPoint]] = [:]
        var firstFailure: (any Error)?
        try await withThrowingTaskGroup(of: (String, Result<[MetricPoint], any Error>).self) { group in
            var waiting = ids[...]
            func startNext() {
                guard let id = waiting.popFirst() else { return }
                group.addTask {
                    do { return (id, .success(try await self.recentHistory(of: id))) }
                    catch let error as CancellationError { throw error }
                    catch DashboardError.authentication { throw DashboardError.authentication }
                    catch { return (id, .failure(error)) }
                }
            }
            for _ in 0..<Self.maximumConcurrentRequests { startNext() }
            while let (id, result) = try await group.next() {
                switch result {
                case .success(let history): loaded[id] = history
                case .failure(let error): firstFailure = firstFailure ?? error
                }
                startNext()
            }
        }
        if loaded.isEmpty, let firstFailure { throw firstFailure }
        return loaded
    }
    private func recentHistory(of id: String) async throws -> [MetricPoint] {
        try await samples(filter: "system = '\(id)' && type = '1m'", limit: 60)
    }
    /// Loads on demand and keeps the answer until the hub can have a newer sample.
    public func history(of hostID: String, range: HostHistoryRange) async throws -> [MetricPoint] {
        guard Self.isRecordID(hostID) else { throw DashboardError.invalidResponse }
        let key = ArchiveKey(hostID: hostID, range: range), requested = now()
        if let kept = archived[key], requested.timeIntervalSince(kept.loadedAt) < range.sampleInterval { return kept.points }
        let start = PBDate.string(requested.addingTimeInterval(-range.span))
        // The longest range has 90 samples, so one page of 100 covers every range.
        let points = try await samples(filter: "system = '\(hostID)' && type = '\(range.recordType)' && created > '\(start)'", limit: 100)
        // An expired session looks exactly like a range without samples.
        if points.isEmpty { try await validateSession() }
        archived[key] = (requested, points)
        return points
    }
    private static func isRecordID(_ id: String) -> Bool {
        !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }
    private func samples(filter: String, limit: Int) async throws -> [MetricPoint] {
        async let systemTask: RecordPage<StatsRecord> = get("system_stats", query: [
            URLQueryItem(name: "filter", value: filter),
            URLQueryItem(name: "sort", value: "-created"), URLQueryItem(name: "perPage", value: "\(limit)")
        ])
        async let containersTask = containerSamples(filter: filter, limit: limit)
        let (result, containers) = try await (systemTask, containersTask)
        guard !result.items.isEmpty else { return [] }
        let sortedContainerDates = containers.keys.sorted()
        return result.items.compactMap { row -> MetricPoint? in
            guard let date = PBDate.parse(row.created) else { return nil }
            var metrics = row.stats.metrics
            if let reported = containers[date] ?? nearestContainers(to: date, sortedDates: sortedContainerDates, containers: containers) {
                metrics.containers = reported
            }
            return MetricPoint(date: date, cpu: nonnegative(row.stats.cpu), memory: nonnegative(row.stats.mp), metrics: metrics)
        }.sorted { $0.date < $1.date }
    }
    /// Container stats live in their own collection. A hub without it, or a failed read there,
    /// leaves container values unavailable instead of failing the host's system history.
    private func containerSamples(filter: String, limit: Int) async throws -> [Date: [ContainerMetrics]] {
        do {
            let result: RecordPage<ContainerStatsRecord> = try await get("container_stats", query: [
                URLQueryItem(name: "filter", value: filter),
                URLQueryItem(name: "sort", value: "-created"), URLQueryItem(name: "perPage", value: "\(limit)")
            ])
            var byDate: [Date: [ContainerMetrics]] = [:]
            for row in result.items {
                guard let date = PBDate.parse(row.created ?? ""), let stats = row.stats else { continue }
                byDate[date] = containerMetrics(from: stats)
            }
            return byDate
        } catch is CancellationError {
            throw CancellationError()
        } catch DashboardError.authentication {
            throw DashboardError.authentication
        } catch {
            return [:]
        }
    }
    private func nearestContainers(
        to date: Date,
        sortedDates: [Date],
        containers: [Date: [ContainerMetrics]]
    ) -> [ContainerMetrics]? {
        guard !sortedDates.isEmpty else { return nil }
        var low = 0
        var high = sortedDates.count
        while low < high {
            let mid = low + (high - low) / 2
            if sortedDates[mid] < date {
                low = mid + 1
            } else {
                high = mid
            }
        }
        var bestDate: Date?
        var bestDelta = Double.greatestFiniteMagnitude
        for idx in [low - 1, low] where idx >= 0 && idx < sortedDates.count {
            let candidate = sortedDates[idx]
            let delta = abs(candidate.timeIntervalSince(date))
            if delta < bestDelta {
                bestDelta = delta
                bestDate = candidate
            }
        }
        guard let bestDate, bestDelta <= 5 else { return nil }
        return containers[bestDate]
    }
    private func systems() async throws -> [SystemRecord] {
        var records: [SystemRecord] = []
        var page = 1
        while true {
            let result: RecordPage<SystemRecord> = try await get("systems", query: [URLQueryItem(name: "page", value: "\(page)"), URLQueryItem(name: "perPage", value: "100")])
            records += result.items
            if page >= result.totalPages { return records }
            page += 1
        }
    }
    private func get<T: Decodable>(_ collection: String, query: [URLQueryItem]) async throws -> T {
        guard let token else { throw DashboardError.authentication }
        var components = URLComponents(url: baseURL.appendingPathComponent("api/collections/\(collection)/records"), resolvingAgainstBaseURL: false)!
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.setValue(token, forHTTPHeaderField: "Authorization")
        do { return try await send(request) }
        catch DashboardError.http(401) {
            // PocketBase never answers a list with 401, so something between may have. Ask the hub itself.
            try await validateSession()
            throw DashboardError.http(401)
        }
    }
    private func sendPassword<T: Decodable>(email: String, password: String) async throws -> T {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/collections/users/auth-with-password"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["identity": email, "password": password])
        do { return try await send(request) }
        catch DashboardError.http(let status) where status == 400 || status == 401 {
            token = nil
            throw DashboardError.authentication
        }
    }
    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch let error as URLError { throw DashboardError.transport(error.code.rawValue) }
        catch { throw DashboardError.unavailable }
        guard let http = response as? HTTPURLResponse else { throw DashboardError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw DashboardError.http(http.statusCode) }
        do { return try decoder.decode(T.self, from: data) }
        catch { throw DashboardError.invalidResponse }
    }
}
