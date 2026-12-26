import Foundation

private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
public actor BeszelClient: DashboardProvider {
    private let baseURL: URL
    private let session: URLSession
    private let now: @Sendable () -> Date
    private var token: String?
    private var identity: SessionIdentity?
    /// When the hub last issued this session's token. Nil until the hub has confirmed a restored one.
    private(set) var tokenIssuedAt: Date?
    /// True only after the hub itself rejected this session's token.
    public private(set) var authenticationInvalidated = false
    static let renewalInterval: TimeInterval = 12 * 60 * 60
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
            if token == sent { token = nil; authenticationInvalidated = true }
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
        var hosts: [HostSnapshot] = []
        for record in records {
            guard record.id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { throw DashboardError.invalidResponse }
            let result: RecordPage<StatsRecord> = try await get("system_stats", query: [
                URLQueryItem(name: "filter", value: "system = '\(record.id)' && type = '1m'"),
                URLQueryItem(name: "sort", value: "-created"), URLQueryItem(name: "perPage", value: "60")
            ])
            let history = result.items.compactMap { row -> MetricPoint? in
                guard let date = PBDate.parse(row.created) else { return nil }
                return MetricPoint(date: date, cpu: nonnegative(row.stats.cpu), memory: nonnegative(row.stats.mp), metrics: row.stats.metrics)
            }.sorted { $0.date < $1.date }
            hosts.append(HostSnapshot(id: record.id, name: record.name, status: record.status ?? "unknown", sampledAt: history.last?.date ?? record.updated.flatMap(PBDate.parse), cpu: nonnegative(record.info?.cpu), memory: nonnegative(record.info?.mp), disk: nonnegative(record.info?.dp), bytesPerSecond: nonnegative(record.info?.bb) ?? nonnegative(record.info?.b).flatMap { nonnegative($0 * 1_048_576) }, history: history, metrics: history.last?.metrics, uptimeSeconds: nonnegative(record.info?.u), agentVersion: record.info?.v, loadAverage: validLoadAverage(record.info?.la)))
        }
        return hosts.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
        catch let error as URLError { throw DashboardError.transport(error.code.rawValue) }
        catch { throw DashboardError.unavailable }
        guard let http = response as? HTTPURLResponse else { throw DashboardError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw DashboardError.http(http.statusCode) }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw DashboardError.invalidResponse }
    }
}
