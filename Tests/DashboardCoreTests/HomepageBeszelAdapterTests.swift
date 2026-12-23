import XCTest
@testable import DashboardCore

final class HomepageBeszelAdapterTests: XCTestCase {
    func testHomepageFormQuerySpacesAndLiteralPlusKeepDistinctBindings() throws {
        let provider = HomepageBeszelBinding()
        let binding = OperationalSource.HomepageBinding(group: "Home Lab", service: "C++ hosts")
        let origin = try XCTUnwrap(URL(string: "https://dashboard.example.invalid"))
        let endpoint = try HomepageBeszelBinding.endpoint(origin: origin, homepage: binding)
        XCTAssertTrue(endpoint.absoluteString.contains("C%2B%2B"), "Homepage's form query parser must receive literal plus as %2B")
        var source = OperationalSource(id: "plus-space", title: "Computers", presentation: .statistics, endpoint: endpoint, fields: provider.fields, homepage: binding, homepageBeszel: provider)
        source.endpoint = try XCTUnwrap(URL(string: origin.absoluteString + "/api/services/proxy?group=Home+Lab&service=C%2B%2B+hosts&index=0&endpoint=systems"))
        XCTAssertNoThrow(try source.validated())
        source.endpoint = try XCTUnwrap(URL(string: origin.absoluteString + "/api/services/proxy?group=Home+Lab&service=C%2B%2B+hosts&index=0&endpoint=systems&index=0"))
        XCTAssertThrowsError(try source.validated(), "Form decoding must preserve duplicate guards")
    }
    func testSystemsEndpointIsAcceptedOnlyForTypedProvider() throws {
        let data = Data(#"{"version":1,"sources":[{"id":"homepage-system","title":"Homepage computers","presentation":"statistics","endpoint":"https://dashboard.example.invalid/api/services/proxy?group=Lab&service=Computers&index=0&endpoint=systems","fields":[{"key":"systems","label":"Systems","kind":"count","unit":"","detail":""},{"key":"up","label":"Up","kind":"text","unit":"","detail":""}],"staleAfter":180,"homepage":{"group":"Lab","service":"Computers","index":0},"homepageBeszel":{}}]}"#.utf8)
        let deployment = try DeploymentConfiguration.decode(data)
        XCTAssertEqual(deployment.sources.count, 1)
    }
}

extension HomepageBeszelAdapterTests {
    private func source(_ selection: String? = nil) throws -> OperationalSource {
        let provider = HomepageBeszelBinding(systemID: selection)
        let homepage = OperationalSource.HomepageBinding(group: "Lab", service: "Computers")
        return try OperationalSource(id: "homepage-system", title: "Homepage computers", presentation: .statistics,
            endpoint: HomepageBeszelBinding.endpoint(origin: URL(string: "https://dashboard.example.invalid")!, homepage: homepage),
            fields: provider.fields, homepage: homepage, provenance: .fixture, homepageBeszel: provider).validated()
    }
    private func page(items: [[String: Any]], total: Int? = nil, pages: Int? = nil, perPage: Int = 500) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["page": 1, "perPage": perPage,
            "totalPages": pages ?? (items.isEmpty ? 0 : 1), "totalItems": total ?? items.count, "items": items])
    }
    private var systems: [[String: Any]] {
        [["id": "alpha", "name": "Server", "status": "up", "updated": "2026-10-16 12:00:00.000Z",
          "info": ["cpu": 0, "mp": 40, "dp": 25, "bb": 1024]],
         ["id": "beta", "name": "Workstation", "status": "down", "updated": "2026-10-16 11:59:00.000Z",
          "info": ["cpu": 18, "mp": 50, "dp": 30, "bb": 0]]]
    }
    func testProviderRetainsEntirePageOutsideSelectedSummaryAndOnUnsupported() throws {
        let data = try page(items: systems)
        let selected = HomepageBeszelAdapter.decode(data, source: try source("alpha"), now: Date())
        XCTAssertEqual(selected.sourceDocument, SourceDocument(data: data))
        let missing = HomepageBeszelAdapter.decode(data, source: try source("absent"), now: Date())
        XCTAssertEqual(missing.issue, .unsupported)
        XCTAssertEqual(missing.sourceDocument, selected.sourceDocument)
    }
    private func statistics(_ snapshot: WidgetSnapshot) throws -> [String: StatisticValue] {
        guard case .statistics(let fields) = snapshot.value else {
            XCTFail("Expected statistics"); return [:]
        }
        return Dictionary(uniqueKeysWithValues: fields.map { ($0.id, $0.value) })
    }
    private func board(widget: [String: Any], source: OperationalSource) throws -> DashboardConfiguration {
        var widget = widget
        widget["type"] = widget["type"] ?? "beszel"
        widget["service_group"] = "Lab"; widget["service_name"] = "Computers"; widget["index"] = 0
        let data = try JSONSerialization.data(withJSONObject: [["name": "Lab", "services": [["name": "Computers", "widgets": [widget]]]]])
        return try OperationalClient.decodeConfiguredBoard(data, deployment: .init(sources: [source]))
    }
    func testOverviewAndSelectedProjectionRetainAllNineFields() throws {
        let now = try XCTUnwrap(PBDate.parse("2026-10-16 12:00:10.000Z"))
        let overview = OperationalSnapshots.decode(try page(items: systems), source: try source(), now: now)
        XCTAssertEqual(try statistics(overview), ["systems": .number(2), "up": .text("1/2")])
        XCTAssertEqual(overview.sampledAt, PBDate.parse("2026-10-16 11:59:00.000Z"))
        XCTAssertEqual(overview.config.provenance, .fixture)
        XCTAssertTrue(overview.config.source.contains("Homepage Beszel"))
        for selection in ["alpha", "Server"] {
            let selected = OperationalSnapshots.decode(try page(items: systems), source: try source(selection), now: now)
            XCTAssertEqual(try statistics(selected), ["name": .text("Server"), "status": .text("up"),
                "updated": .text("2026-10-16 12:00:00.000Z"), "cpu": .number(0), "memory": .number(40),
                "disk": .number(25), "network": .number(1024)])
            XCTAssertEqual(selected.sampledAt, PBDate.parse("2026-10-16 12:00:00.000Z"))
            XCTAssertFalse(selected.isStale(at: now))
            XCTAssertTrue(selected.isStale(at: now.addingTimeInterval(200)))
        }
    }
    func testMissingValuesNeverBecomeZerosOrFreshLocalTime() throws {
        let data = try page(items: [["id": "alpha", "name": "Server", "status": "up", "updated": "invalid",
            "info": ["cpu": true, "mp": -1, "dp": 101, "bb": "0"]]])
        let snapshot = OperationalSnapshots.decode(data, source: try source("alpha"), now: Date())
        let values = try statistics(snapshot)
        for key in ["cpu", "memory", "disk", "network", "updated"] { XCTAssertEqual(values[key], .missing) }
        XCTAssertNil(snapshot.sampledAt)
        XCTAssertTrue(snapshot.isStale(at: Date()))
    }
    func testLegacyBeszelV1BandwidthFallbackAndExplicitZeroPrecedence() throws {
        let legacyData = try page(items: [["id": "legacy", "name": "Legacy", "status": "up", "updated": "2026-10-16 12:00:00.000Z",
            "info": ["cpu": 10, "mp": 20, "dp": 30, "b": 1.5]]])
        let legacySnapshot = OperationalSnapshots.decode(legacyData, source: try source("legacy"), now: Date())
        XCTAssertEqual(try statistics(legacySnapshot)["network"], .number(1_572_864))

        let zeroBBData = try page(items: [["id": "zero", "name": "Zero", "status": "up", "updated": "2026-10-16 12:00:00.000Z",
            "info": ["cpu": 10, "mp": 20, "dp": 30, "bb": 0, "b": 1.5]]])
        let zeroBBSnapshot = OperationalSnapshots.decode(zeroBBData, source: try source("zero"), now: Date())
        XCTAssertEqual(try statistics(zeroBBSnapshot)["network"], .number(0))
    }
    func testEmptyOverviewAndUnavailableSelectedSystemAreDistinct() throws {
        let empty = try page(items: [])
        XCTAssertEqual(try statistics(OperationalSnapshots.decode(empty, source: source(), now: Date())),
            ["systems": .number(0), "up": .text("0/0")])
        let missing = OperationalSnapshots.decode(empty, source: try source("alpha"), now: Date())
        XCTAssertEqual(missing.issue, .unsupported)
        guard case .unsupported(let reason) = missing.value else { return XCTFail("Expected reason") }
        XCTAssertTrue(reason.contains("Selected system"))
    }
    func testPaginationIsExplicitAndSelectedPresentSystemRemainsUseful() throws {
        let data = try page(items: systems, total: 3, pages: 2, perPage: 2)
        let overview = OperationalSnapshots.decode(data, source: try source(), now: Date())
        XCTAssertEqual(overview.issue, .unsupported)
        guard case .unsupported(let reason) = overview.value else { return XCTFail("Expected reason") }
        XCTAssertTrue(reason.contains("2 of 3"))
        let selected = OperationalSnapshots.decode(data, source: try source("alpha"), now: Date())
        XCTAssertNil(selected.issue)
        XCTAssertTrue(selected.config.source.contains("bounded first page"))
        let absent = OperationalSnapshots.decode(data, source: try source("unseen"), now: Date())
        guard case .unsupported(let missingReason) = absent.value else { return XCTFail("Expected bounded lookup reason") }
        XCTAssertTrue(missingReason.contains("additional systems were not fetched"))
    }
    func testMalformedEnvelopeAndAmbiguousNameHaveUsefulSanitizedReasons() throws {
        for body in ["not JSON", #"{"error":"secret upstream detail"}"#, #"{"totalItems":1}"#] {
            let snapshot = OperationalSnapshots.decode(Data(body.utf8), source: try source(), now: Date())
            XCTAssertEqual(snapshot.issue, .unsupported)
            guard case .unsupported(let reason) = snapshot.value else { return XCTFail("Expected reason") }
            XCTAssertFalse(reason.contains("secret"))
        }
        var duplicateName = systems
        duplicateName[1]["name"] = "Server"
        XCTAssertEqual(OperationalSnapshots.decode(try page(items: duplicateName), source: try source("Server"), now: Date()).issue, .unsupported)
    }
    func testImportDefaultsExplicitOrderAndPersistence() throws {
        let overview = try board(widget: [:], source: source())
        XCTAssertEqual(overview.cards[1].binding.fieldKeys, ["systems", "up"])
        XCTAssertEqual(overview.cards[0].binding.source, "beszel")
        let selected = try board(widget: ["systemId": "alpha"], source: source("alpha"))
        XCTAssertEqual(selected.cards[1].binding.fieldKeys, ["name", "status", "cpu", "memory"])
        let explicit = try board(widget: ["systemId": "alpha", "version": 2, "fields": ["network", "updated", "disk", "cpu"]], source: source("alpha"))
        XCTAssertEqual(explicit.cards[1].binding.fieldKeys, ["network", "updated", "disk", "cpu"])
        let deployment = DeploymentConfiguration(sources: [try source("alpha")])
        let roundTrip = try DeploymentConfiguration.decode(deployment.encoded())
        XCTAssertEqual(roundTrip.sources, deployment.sources)
        let data = try JSONEncoder().encode(explicit)
        XCTAssertEqual(try JSONDecoder().decode(DashboardConfiguration.self, from: data), explicit)
    }
    func testImportRejectsMismatchedSelectionUnknownFieldsAndProviderType() throws {
        for widget: [String: Any] in [
            ["systemId": "beta"], ["systemId": "alpha", "fields": ["temperature"]],
            ["systemId": "alpha", "fields": ["cpu", "cpu"]], ["systemId": "alpha", "fields": "cpu"],
            ["systemId": "alpha", "fields": []], ["systemId": "alpha", "version": 3],
            ["systemId": "alpha", "version": true], ["type": "customapi"]
        ] {
            let result = try board(widget: widget, source: source("alpha"))
            XCTAssertEqual(result.cards[1].type, "unsupported")
            XCTAssertNotNil(result.cards[1].notice)
        }
    }
    func testExactEndpointScopeAndLegacyCustomAPICompatibility() throws {
        let original = try source()
        for endpoint in [
            "https://dashboard.example.invalid/api/services/proxy?group=Lab&service=Computers&index=0&endpoint=history",
            "https://dashboard.example.invalid/api/services/proxy?group=Lab&service=Other&index=0&endpoint=systems",
            "https://dashboard.example.invalid/api/services/proxy?group=Lab&service=Computers&index=0&endpoint=systems&token=not-a-secret",
            "https://dashboard.example.invalid/api/services/proxy?group=Lab&service=Computers&index=0&endpoint=systems&endpoint=systems",
            "https://dashboard.example.invalid/other?group=Lab&service=Computers&index=0&endpoint=systems"
        ] {
            var invalid = original; invalid.endpoint = URL(string: endpoint)!
            XCTAssertThrowsError(try invalid.validated())
        }
        var custom = original; custom.homepageBeszel = nil
        XCTAssertThrowsError(try custom.validated())
        custom.endpoint = URL(string: "https://dashboard.example.invalid/api/services/proxy?group=Lab&service=Computers&index=0")!
        let data = try DeploymentConfiguration(sources: [custom]).encoded()
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("homepageBeszel"))
        XCTAssertNil(try DeploymentConfiguration.decode(data).sources[0].homepageBeszel)
        let escaped = try HomepageBeszelBinding.endpoint(origin: URL(string: "https://dashboard.example.invalid")!,
            homepage: .init(group: "Lab & office", service: "CPU / memory", index: 2))
        let query = URLComponents(url: escaped, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(query.first { $0.name == "group" }?.value, "Lab & office")
        XCTAssertEqual(query.first { $0.name == "service" }?.value, "CPU / memory")
    }
}

private final class HomepageBeszelStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var body = Data()
    nonisolated(unsafe) private static var status = 200
    nonisolated(unsafe) private static var received: [URLRequest] = []
    static func prepare(_ data: Data, status: Int = 200) {
        lock.lock(); defer { lock.unlock() }
        body = data; self.status = status; received = []
    }
    static func requests() -> [URLRequest] { lock.lock(); defer { lock.unlock() }; return received }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.received.append(request)
        let body = Self.body, status = Self.status
        Self.lock.unlock()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

extension HomepageBeszelAdapterTests {
    func testProductionClientFetchUsesOnlyHomepageSystemsProxyAndPreservesHTTPFailures() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HomepageBeszelStub.self]
        let client = OperationalClient(session: URLSession(configuration: config))
        let configured = try source("alpha")
        HomepageBeszelStub.prepare(try page(items: systems))
        let snapshot = try await client.fetch(source: configured)
        XCTAssertEqual(try statistics(snapshot)["cpu"], .number(0))
        let requests = HomepageBeszelStub.requests()
        XCTAssertEqual(requests.count, 1)
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.url, configured.endpoint)
        XCTAssertEqual(request.url?.host, "dashboard.example.invalid")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.httpBody)
        for code in [401, 403, 500] {
            HomepageBeszelStub.prepare(Data("private upstream error".utf8), status: code)
            do { _ = try await client.fetch(source: configured); XCTFail("Expected HTTP error") }
            catch { XCTAssertEqual(error as? DashboardError, code == 500 ? .http(500) : .authentication) }
            XCTAssertEqual(HomepageBeszelStub.requests().count, 1, "No direct Beszel fallback or client login")
        }
    }
    func testWidgetCredentialsAreNotImported() throws {
        let result = try board(widget: ["systemId": "alpha", "username": "server-only-user",
            "password": "server-only-password", "token": "server-only-token", "url": "https://private-upstream.example.invalid"], source: source("alpha"))
        let serialized = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        XCTAssertFalse(serialized.contains("server-only"))
        XCTAssertFalse(serialized.contains("private-upstream"))
        XCTAssertEqual(result.cards[1].binding.source, "homepage-system")
    }
}
