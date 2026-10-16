import Foundation

private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
public actor BeszelClient: DashboardProvider {
    private let baseURL: URL
    private let session: URLSession
    private var token: String?
    public private(set) var authenticationInvalidated = false
    public init(baseURL: URL) throws {
        try self.init(server: ServerAddress(baseURL.absoluteString))
    }
    public init(server: ServerAddress) throws {
        self.baseURL = server.url
        let config = URLSessionConfiguration.ephemeral
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }
    init(session: URLSession, server: ServerAddress) {
        self.baseURL = server.url
        self.session = session
    }
    public func signIn(email: String, password: String) async throws {
        struct Auth: Decodable { let token: String }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/collections/users/auth-with-password"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["identity": email, "password": password])
        let auth: Auth = try await send(request)
        guard !auth.token.isEmpty else { throw DashboardError.authentication }
        token = auth.token
    }
    /// Authentication intended for persistence requires the server's stable account identity.
    public func authenticate(email: String, password: String) async throws -> SessionCredential {
        struct Auth: Decodable { struct Record: Decodable { let id: String }; let token: String; let record: Record }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/collections/users/auth-with-password"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["identity": email, "password": password])
        let auth: Auth = try await send(request)
        let identity = try SessionIdentity(origin: baseURL, accountID: auth.record.id)
        let credential = try SessionCredential(identity: identity, token: auth.token)
        try Task.checkCancellation()
        token = credential.token
        authenticationInvalidated = false
        return credential
    }
    public func restore(_ credential: SessionCredential) throws {
        guard credential.identity.origin == baseURL else { throw DashboardError.unsafeURL }
        token = credential.token
        authenticationInvalidated = false
    }
    public func validateSession() async throws {
        guard token != nil else { throw DashboardError.authentication }
        let _: RecordPage<SystemRecord> = try await get("systems", query: [URLQueryItem(name: "perPage", value: "1")])
    }
    public func signOut() {
        token = nil
        session.invalidateAndCancel()
    }
    public func fetch() async throws -> [HostSnapshot] {
        guard token != nil else { throw DashboardError.authentication }
        var records: [SystemRecord] = []
        var page = 1
        while true {
            let result: RecordPage<SystemRecord> = try await get("systems", query: [URLQueryItem(name: "page", value: "\(page)"), URLQueryItem(name: "perPage", value: "100")])
            records += result.items
            if page >= result.totalPages { break }
            page += 1
        }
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
    private func get<T: Decodable>(_ collection: String, query: [URLQueryItem]) async throws -> T {
        var components = URLComponents(url: baseURL.appendingPathComponent("api/collections/\(collection)/records"), resolvingAgainstBaseURL: false)!
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.setValue(token, forHTTPHeaderField: "Authorization")
        return try await send(request)
    }
    private func send<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError { throw DashboardError.transport(error.code.rawValue) }
        catch { throw DashboardError.unavailable }
        guard let http = response as? HTTPURLResponse else { throw DashboardError.invalidResponse }
        if http.statusCode == 401 || (request.httpMethod == "POST" && http.statusCode == 400) {
            if http.statusCode == 401 { authenticationInvalidated = true }
            token = nil
            throw DashboardError.authentication
        }
        guard (200..<300).contains(http.statusCode) else { throw DashboardError.http(http.statusCode) }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw DashboardError.invalidResponse }
    }
}
