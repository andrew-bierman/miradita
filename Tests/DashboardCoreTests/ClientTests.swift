import XCTest
import Foundation
@testable import DashboardCore

private final class StubProtocol: URLProtocol, @unchecked Sendable {
    static let state = StubState()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (status, data) = try Self.state.respond(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
private final class StubState: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((URLRequest) throws -> (Int, Data))?
    func set(_ handler: @escaping (URLRequest) throws -> (Int, Data)) {
        lock.lock(); defer { lock.unlock() }; self.handler = handler
    }
    func respond(_ request: URLRequest) throws -> (Int, Data) {
        lock.lock(); defer { lock.unlock() }; return try handler!(request)
    }
}
final class ClientTests: XCTestCase {
    private func makeClient(server: ServerAddress = try! ServerAddress("https://metrics.example.invalid")) -> BeszelClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return BeszelClient(session: URLSession(configuration: config), server: server)
    }
    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!)
    }
    func testPaginationCollectsEveryHostAndFetchesItsOwnHistory() async throws {
        var requestedPages: [String] = []
        var filters: [String] = []
        StubProtocol.state.set { request in
            if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            if request.url!.path.contains("system_stats") {
                filters.append(query.first { $0.name == "filter" }!.value!)
                return (200, Data(#"{"totalPages":0,"items":[]}"#.utf8))
            }
            if request.url!.path.contains("container_stats") {
                return (200, Data(#"{"totalPages":0,"items":[]}"#.utf8))
            }
            let page = query.first { $0.name == "page" }!.value!
            requestedPages.append(page)
            XCTAssertEqual(query.first { $0.name == "perPage" }?.value, "100")
            let name = page == "1" ? "Zulu" : "Alpha"
            return (200, Data("{\"totalPages\":2,\"items\":[{\"id\":\"host\(page)\",\"name\":\"\(name)\",\"status\":\"up\"}]}".utf8))
        }
        let client = makeClient()
        try await client.signIn(email: "fixture", password: "fixture")
        let hosts = try await client.fetch()
        XCTAssertEqual(requestedPages, ["1", "2"])
        XCTAssertEqual(filters.sorted(), ["system = 'host1' && type = '1m'", "system = 'host2' && type = '1m'"])
        XCTAssertEqual(hosts.map(\.name), ["Alpha", "Zulu"])
        XCTAssertEqual(hosts.map(\.id), ["host2", "host1"])
    }
    func testContainerStatsAreAttachedToTheirSystemSampleWithMegabyteUnits() async throws {
        var containerFilters: [String] = []
        StubProtocol.state.set { request in
            if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
            let path = request.url!.path
            if path.contains("systems") {
                return (200, Data(#"{"totalPages":1,"items":[{"id":"host1","name":"Host","status":"up"}]}"#.utf8))
            }
            if path.contains("container_stats") {
                let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
                containerFilters.append(query.first { $0.name == "filter" }!.value!)
                return (200, Data(#"{"totalPages":1,"items":[{"created":"2026-10-15 12:00:00.000Z","stats":[{"n":"web","c":12.5,"m":256,"b":[1048576,2097152]},{"n":"db","c":0,"m":512,"ns":1,"nr":2}]}]}"#.utf8))
            }
            return (200, Data(#"{"totalPages":1,"items":[{"created":"2026-10-15 12:00:00.000Z","stats":{"cpu":10}}]}"#.utf8))
        }
        let client = makeClient()
        try await client.signIn(email: "fixture", password: "fixture")
        let hosts = try await client.fetch()
        let host = try XCTUnwrap(hosts.first)
        XCTAssertEqual(host.history.count, 1)
        XCTAssertEqual(containerFilters, ["system = 'host1' && type = '1m'"])
        let containers = try XCTUnwrap(host.metrics?.containers)
        XCTAssertEqual(containers.map(\.name), ["db", "web"])
        XCTAssertEqual(containers[0].cpuPercent, 0)
        XCTAssertEqual(containers[0].memoryBytes, 512 * 1_048_576)
        XCTAssertEqual(containers[0].networkUploadBytesPerSecond, 1_048_576)
        XCTAssertEqual(containers[1].cpuPercent, 12.5)
        XCTAssertEqual(containers[1].memoryBytes, 256 * 1_048_576)
        XCTAssertEqual(containers[1].networkDownloadBytesPerSecond, 2_097_152)
    }
    func testContainerStatsFailureDoesNotHideSystemHistory() async throws {
        StubProtocol.state.set { request in
            if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
            let path = request.url!.path
            if path.contains("systems") {
                return (200, Data(#"{"totalPages":1,"items":[{"id":"host1","name":"Host","status":"up"}]}"#.utf8))
            }
            if path.contains("container_stats") { return (500, Data("{}".utf8)) }
            return (200, Data(#"{"totalPages":1,"items":[{"created":"2026-10-15 12:00:00.000Z","stats":{"cpu":10}}]}"#.utf8))
        }
        let client = makeClient()
        try await client.signIn(email: "fixture", password: "fixture")
        let fetched = try await client.fetch()
        let host = try XCTUnwrap(fetched.first)
        XCTAssertEqual(host.history.map(\.cpu), [10])
        XCTAssertEqual(host.metrics?.containers.isEmpty, true)
    }
    func testHostSummaryCarriesUnavailableSampleCapabilitiesWithoutManufacturingMetrics() async throws {
        let systems = #"""
        {"totalPages":1,"items":[
          {"id":"host1","name":"Host","status":"up","info":{"cpu":10,"mp":20,"g":37.5,"dt":41.2,"rdn":" /dev/root ",
            "efs":{"data":20,"bad":-1},"sv":[12,2],"pu":[5,1],"bat":[87,3],
            "wf":{"wlan0":{"s":"Home","r":-52}}}},
          {"id":"host2","name":"Minimal","status":"up","info":{"cpu":5}}
        ]}
        """#
        StubProtocol.state.set { request in
            if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
            if request.url!.path.contains("systems") { return (200, Data(systems.utf8)) }
            return (200, Data(#"{"totalPages":0,"items":[]}"#.utf8))
        }
        let client = makeClient()
        try await client.signIn(email: "fixture", password: "fixture")
        let hosts = try await client.fetch()
        let summary = try XCTUnwrap(hosts[0].infoSummary)
        XCTAssertEqual(summary.gpuPercent, 37.5)
        XCTAssertEqual(summary.dashboardTemperatureCelsius, 41.2)
        XCTAssertEqual(summary.rootDiskName, "/dev/root")
        XCTAssertEqual(summary.extraFilesystemPercent, ["data": 20])
        XCTAssertEqual(summary.serviceTotal, 12)
        XCTAssertEqual(summary.serviceFailed, 2)
        XCTAssertEqual(summary.packageUpdatesTotal, 5)
        XCTAssertEqual(summary.packageUpdatesSecurity, 1)
        XCTAssertEqual(summary.batteryPercent, 87)
        XCTAssertEqual(summary.batteryState, .charging)
        XCTAssertEqual(summary.wifi["wlan0"], HostWiFiSummary(ssid: "Home", signalDBm: -52))
        XCTAssertNil(hosts[0].metrics)
        XCTAssertTrue(hosts[0].history.isEmpty)
        XCTAssertFalse(hosts[0].historyUnavailable)
        XCTAssertNil(hosts[1].infoSummary, "A summary with only values already on the snapshot is not duplicated")
    }
    func testSelectedHTTPSOriginAndEncodedHostFilter() async throws {
        let server = try ServerAddress("https://metrics.example.invalid:8443/")
        let systems = try fixture("systems"), history = try fixture("history")
        StubProtocol.state.set { request in
            XCTAssertEqual(request.url?.scheme, "https")
            XCTAssertEqual(request.url?.host, "metrics.example.invalid")
            XCTAssertEqual(request.url?.port, 8443)
            if request.httpMethod == "POST" {
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                return (200, Data(#"{"token":"selected-server-token"}"#.utf8))
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "selected-server-token")
            if request.url!.path.contains("system_stats") {
                let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
                let filter = query.first { $0.name == "filter" }!.value!
                XCTAssertTrue(["system = 'host1' && type = '1m'", "system = 'host2' && type = '1m'"].contains(filter))
                XCTAssertEqual(query.count, 3)
                return (200, history)
            }
            return (200, systems)
        }
        let client = makeClient(server: server)
        try await client.signIn(email: "fixture@example.invalid", password: "fixture-only")
        let hosts = try await client.fetch()
        XCTAssertEqual(hosts.count, 2)
    }
    func testExplicitHTTPDNSAndIPRootsSignInThenFetchHostsAndHistory() async throws {
        let systems = try fixture("systems"), history = try fixture("history")
        for (origin, host) in [
            ("http://hub.example.ts.net:8090/", "hub.example.ts.net"),
            ("http://100.64.0.10:8090/", "100.64.0.10")
        ] {
            StubProtocol.state.set { request in
                XCTAssertEqual(request.url?.scheme, "http")
                XCTAssertEqual(request.url?.host, host)
                XCTAssertEqual(request.url?.port, 8090)
                if request.httpMethod == "POST" {
                    XCTAssertEqual(request.url?.path, "/api/collections/users/auth-with-password")
                    return (200, Data(#"{"token":"http-root-token"}"#.utf8))
                }
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "http-root-token")
                if request.url!.path.contains("system_stats") {
                    let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
                    XCTAssertEqual(query.first { $0.name == "perPage" }?.value, "60")
                    return (200, history)
                }
                if request.url!.path.contains("container_stats") {
                    return (200, Data(#"{"totalPages":0,"items":[]}"#.utf8))
                }
                XCTAssertEqual(request.url?.path, "/api/collections/systems/records")
                return (200, systems)
            }
            let client = makeClient(server: try ServerAddress(origin))
            try await client.signIn(email: "fixture@example.invalid", password: "fixture-only")
            let hosts = try await client.fetch()
            XCTAssertEqual(hosts.count, 2, origin)
            XCTAssertFalse(hosts.contains { $0.history.isEmpty }, origin)
        }
    }
    func testAuthenticationDoesNotCrossServerInstances() async throws {
        let first = makeClient(server: try ServerAddress("https://first.example.invalid"))
        let second = makeClient(server: try ServerAddress("https://second.example.invalid"))
        StubProtocol.state.set { request in
            let host = request.url!.host!
            if request.url!.path.hasSuffix("auth-refresh") {
                // An empty systems list makes the client ask its own server whether the session is still valid.
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), host)
                return (200, try JSONEncoder().encode(["token": host]))
            }
            if request.httpMethod == "POST" {
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                return (200, try JSONEncoder().encode(["token": host]))
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), host)
            return (200, Data(#"{"totalPages":0,"items":[]}"#.utf8))
        }
        try await first.signIn(email: "first", password: "fixture-only")
        do { _ = try await second.fetch(); XCTFail("Another server must need its own authentication") }
        catch { XCTAssertEqual(error as? DashboardError, .authentication) }
        try await second.signIn(email: "second", password: "fixture-only")
        _ = try await first.fetch()
        _ = try await second.fetch()
    }
    func testAuthenticatedWireMappingAndUnits() async throws {
        let systems = try fixture("systems"), history = try fixture("history")
        StubProtocol.state.set { request in
            if request.httpMethod == "POST" {
                XCTAssertEqual(request.url?.path, "/api/collections/users/auth-with-password")
                return (200, Data(#"{"token":"fake-test-token"}"#.utf8))
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "fake-test-token")
            if request.url!.path.contains("system_stats") {
                let filter = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "filter" }!.value!
                XCTAssertTrue(filter.contains("type = '1m'"))
                if filter == "system = 'host1' && type = '1m'" { return (200, history) }
                XCTAssertEqual(filter, "system = 'host2' && type = '1m'")
                return (200, Data(#"{"totalPages":1,"items":[{"created":"2026-10-15 11:00:00.000Z","stats":{"cpu":77,"mp":56}}]}"#.utf8))
            }
            return (200, systems)
        }
        let client = makeClient()
        try await client.signIn(email: "fixture@example.invalid", password: "fixture-only")
        let hosts = try await client.fetch()
        let server = hosts.first { $0.name == "Server" }!
        XCTAssertEqual(server.cpu, 0)
        XCTAssertEqual(server.memory, 42)
        XCTAssertEqual(server.disk, 67)
        XCTAssertEqual(server.bytesPerSecond, 2_097_152)
        XCTAssertEqual(server.history.map(\.cpu), [12, 23])
        XCTAssertEqual(hosts.first { $0.name == "Workstation" }?.bytesPerSecond, 1_572_864)
        XCTAssertEqual(hosts.first { $0.name == "Workstation" }?.history.map(\.cpu), [77])
    }
    func testMissingSessionNeverRequestsRecords() async {
        StubProtocol.state.set { _ in XCTFail("Request without session"); return (500, Data()) }
        do { _ = try await makeClient().fetch(); XCTFail("Expected auth error") }
        catch { XCTAssertEqual(error as? DashboardError, .authentication) }
    }
    func testHTTPAndMalformedErrorsAreRedacted() async throws {
        for status in [401, 403, 500, 200] {
            StubProtocol.state.set { request in
                if request.url!.path.hasSuffix("auth-with-password") { return (200, Data(#"{"token":"fake"}"#.utf8)) }
                return (status, Data("sensitive-response-never-display".utf8))
            }
            let client = makeClient()
            try await client.signIn(email: "x", password: "x")
            do { _ = try await client.fetch(); XCTFail("Expected failure") }
            catch {
                XCTAssertFalse(error.localizedDescription.contains("sensitive"))
                XCTAssertEqual(error as? DashboardError, status == 401 ? .authentication : status == 200 ? .invalidResponse : .http(status))
            }
        }
    }
    func testRejectedCredentialsAndEmptyTokenNeverAuthorizeRecords() async {
        for (status, body) in [(400, "private authentication detail"), (200, #"{"token":""}"#)] {
            StubProtocol.state.set { request in
                XCTAssertEqual(request.httpMethod, "POST", "Rejected authentication must never issue a records request")
                return (status, Data(body.utf8))
            }
            let client = makeClient()
            do { try await client.signIn(email: "fixture", password: "fixture"); XCTFail("Expected rejection") }
            catch { XCTAssertEqual(error as? DashboardError, .authentication) }
            do { _ = try await client.fetch(); XCTFail("Expected unauthenticated") }
            catch { XCTAssertEqual(error as? DashboardError, .authentication) }
        }
    }
    func testUnsafeRecordIdentifierCannotReachHistoryFilter() async throws {
        for identifier in ["host' OR true", "é", "host/name"] {
            let page = try JSONSerialization.data(withJSONObject: ["totalPages": 1, "items": [["id": identifier, "name": "Fixture"]]])
            StubProtocol.state.set { request in
                if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
                XCTAssertFalse(request.url!.path.contains("system_stats"), "Do not construct a filter from an invalid ID")
                return (200, page)
            }
            let client = makeClient()
            try await client.signIn(email: "fixture", password: "fixture")
            do { _ = try await client.fetch(); XCTFail("Expected invalid record") }
            catch { XCTAssertEqual(error as? DashboardError, .invalidResponse) }
        }
    }
    func testUndatedHistoryIsDiscardedAndHostTimestampUsedAsFallback() async throws {
        let updated = "2026-10-16T12:00:00Z"
        StubProtocol.state.set { request in
            if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
            if request.url!.path.contains("system_stats") {
                return (200, Data(#"{"totalPages":1,"items":[{"created":"invalid-date","stats":{"cpu":50}}]}"#.utf8))
            }
            return (200, Data(#"{"totalPages":1,"items":[{"id":"host1","name":"Fixture","updated":"2026-10-16T12:00:00Z","info":{"b":1e308}}]}"#.utf8))
        }
        let client = makeClient()
        try await client.signIn(email: "fixture", password: "fixture")
        let fetched = try await client.fetch()
        let host = try XCTUnwrap(fetched.first)
        XCTAssertTrue(host.history.isEmpty)
        XCTAssertEqual(host.sampledAt, PBDate.parse(updated))
        XCTAssertNil(host.metrics)
        XCTAssertNil(host.bytesPerSecond, "Overflowed legacy rate must not reach the UI")
    }
    func testEmptyCollectionIsEmptyAndSignOutRemovesSession() async throws {
        StubProtocol.state.set { request in
            (200, Data((request.httpMethod == "POST" ? #"{"token":"fake"}"# : #"{"totalPages":0,"items":[]}"#).utf8))
        }
        let client = makeClient()
        try await client.signIn(email: "x", password: "x")
        let hosts = try await client.fetch()
        XCTAssertTrue(hosts.isEmpty)
        await client.signOut()
        do { _ = try await client.fetch(); XCTFail("Expected signed out") }
        catch { XCTAssertEqual(error as? DashboardError, .authentication) }
    }
    @MainActor func testSimulatedConnectionLossRetainsLastGoodAndRecoversWithoutSigningInAgain() async throws {
        let systems = try fixture("systems"), history = try fixture("history")
        StubProtocol.state.set { request in
            if request.httpMethod == "POST" { return (200, Data(#"{"token":"simulated-session"}"#.utf8)) }
            return (200, request.url!.path.contains("system_stats") ? history : systems)
        }
        let client = makeClient()
        try await client.signIn(email: "fixture@example.invalid", password: "fixture-only")
        let store = DashboardStore(provider: client)
        await store.refresh()
        let previous = try XCTUnwrap(store.hosts.first)
        let previousDate = try XCTUnwrap(previous.sampledAt)
        let lastSuccess = store.lastSuccess
        StubProtocol.state.set { _ in throw URLError(.networkConnectionLost) }
        await store.refresh()
        XCTAssertEqual(store.error, DashboardError.transport(URLError.networkConnectionLost.rawValue).localizedDescription)
        XCTAssertEqual(store.hosts.first?.sampledAt, previousDate)
        XCTAssertEqual(store.hosts.first?.cpu, previous.cpu)
        XCTAssertEqual(store.lastSuccess, lastSuccess)
        XCTAssertTrue(store.hosts[0].isStale(at: previousDate.addingTimeInterval(181)))
        XCTAssertFalse(store.needsSignIn)
        XCTAssertFalse(store.loading)
        let restoredHistory = Data(#"{"totalPages":1,"items":[{"created":"2026-10-16T12:00:00Z","stats":{"cpu":64,"mp":72}}]}"#.utf8)
        StubProtocol.state.set { request in
            XCTAssertEqual(request.httpMethod, "GET", "Recovery must reuse the session, not request credentials")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "simulated-session")
            return (200, request.url!.path.contains("system_stats") ? restoredHistory : systems)
        }
        await store.refresh()
        XCTAssertNil(store.error)
        XCTAssertFalse(store.needsSignIn)
        XCTAssertEqual(store.hosts.first?.sampledAt, PBDate.parse("2026-10-16T12:00:00Z"))
        XCTAssertEqual(store.hosts.first?.history.first?.cpu, 64)
        XCTAssertNotEqual(store.hosts.first?.sampledAt, previousDate)
        XCTAssertFalse(store.hosts[0].isStale(at: PBDate.parse("2026-10-16T12:00:01Z")!))
    }
    /// Answers as a hub with three computers, whose history requests `history` decides.
    private func threeComputers(cpu: Double, updated: String = "2026-10-15 12:05:00.000Z", refresh: Int = 200, ids: [String] = ["host1", "host2", "host3"],
                                history: @escaping @Sendable (String) -> Int) {
        StubProtocol.state.set { request in
            let path = request.url!.path
            if path.hasSuffix("auth-refresh") { return (refresh, Data(#"{"token":"renewed"}"#.utf8)) }
            if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
            if path.contains("system_stats") {
                let filter = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "filter" }!.value!
                let status = history(ids.first { filter.contains("'\($0)'") }!)
                return (status, Data(#"{"totalPages":1,"items":[{"created":"2026-10-15 12:00:00.000Z","stats":{"cpu":\#(cpu),"mp":40}}]}"#.utf8))
            }
            let items = ids.map { #"{"id":"\#($0)","name":"\#($0)","status":"up","updated":"\#(updated)","info":{"cpu":\#(cpu)}}"# }.joined(separator: ",")
            return (200, Data(#"{"totalPages":1,"items":[\#(items)]}"#.utf8))
        }
    }
    func testOneFailedHistoryKeepsItsOldChartAndNewReadingWhileOthersUpdate() async throws {
        let client = makeClient()
        threeComputers(cpu: 10) { _ in 200 }
        try await client.signIn(email: "fixture", password: "fixture")
        let before = try await client.fetch()
        XCTAssertFalse(before.contains { $0.historyUnavailable })
        threeComputers(cpu: 20) { $0 == "host2" ? 500 : 200 }
        let after = try await client.fetch()
        XCTAssertEqual(after.map(\.cpu), [20, 20, 20])
        XCTAssertEqual(after.map(\.historyUnavailable), [false, true, false])
        XCTAssertEqual(after.map { $0.history.map(\.cpu) }, [[20], [10], [20]])
        XCTAssertNotNil(before[1].metrics)
        XCTAssertNil(after[1].metrics, "Detailed readings from an old sample must not look current")
        XCTAssertEqual(after[1].sampledAt, PBDate.parse("2026-10-15 12:05:00.000Z"), "A fresh reading must not look as old as its chart")
        let stillFailing = try await client.fetch()
        XCTAssertEqual(stillFailing[1].history.map(\.cpu), [10], "The old chart stays for as long as its history fails")
        threeComputers(cpu: 30) { _ in 200 }
        let recovered = try await client.fetch()
        XCTAssertFalse(recovered.contains { $0.historyUnavailable })
        XCTAssertEqual(recovered[1].history.map(\.cpu), [30])
    }
    func testFailedHistoryWithNothingLoadedEarlierStaysEmpty() async throws {
        let client = makeClient()
        threeComputers(cpu: 10) { $0 == "host3" ? 503 : 200 }
        try await client.signIn(email: "fixture", password: "fixture")
        let hosts = try await client.fetch()
        XCTAssertEqual(hosts[2].cpu, 10)
        XCTAssertTrue(hosts[2].historyUnavailable)
        XCTAssertTrue(hosts[2].history.isEmpty)
    }
    func testMoreComputersThanRequestsAtOnceAllLoad() async throws {
        let client = makeClient(), ids = (10...24).map { "host\($0)" }
        threeComputers(cpu: 10, ids: ids) { _ in 200 }
        try await client.signIn(email: "fixture", password: "fixture")
        let hosts = try await client.fetch()
        XCTAssertEqual(hosts.map(\.id), ids)
        XCTAssertFalse(hosts.contains { $0.historyUnavailable || $0.history.isEmpty })
    }
    func testEveryHistoryFailingFailsTheRefresh() async throws {
        let client = makeClient()
        threeComputers(cpu: 10) { _ in 500 }
        try await client.signIn(email: "fixture", password: "fixture")
        do { _ = try await client.fetch(); XCTFail("Expected failure") }
        catch { XCTAssertEqual(error as? DashboardError, .http(500)) }
    }
    func testRejectedHistoryEndsTheSessionOnlyWhenTheHubConfirmsIt() async throws {
        let client = makeClient()
        threeComputers(cpu: 10, refresh: 200) { $0 == "host1" ? 401 : 200 }
        try await client.signIn(email: "fixture", password: "fixture")
        let hosts = try await client.fetch()
        XCTAssertEqual(hosts.map(\.historyUnavailable), [true, false, false])
        var invalidated = await client.authenticationInvalidated
        XCTAssertFalse(invalidated)
        threeComputers(cpu: 10, refresh: 401) { $0 == "host1" ? 401 : 200 }
        do { _ = try await client.fetch(); XCTFail("Expected a rejected session") }
        catch { XCTAssertEqual(error as? DashboardError, .authentication) }
        invalidated = await client.authenticationInvalidated
        XCTAssertTrue(invalidated)
    }
    func testRemovedComputerLeavesNoCachedHistory() async throws {
        let client = makeClient()
        threeComputers(cpu: 10) { _ in 200 }
        try await client.signIn(email: "fixture", password: "fixture")
        _ = try await client.fetch()
        threeComputers(cpu: 10, ids: ["host1", "host3"]) { _ in 200 }
        let remaining = try await client.fetch()
        XCTAssertEqual(remaining.map(\.id), ["host1", "host3"])
        threeComputers(cpu: 10) { $0 == "host2" ? 500 : 200 }
        let returned = try await client.fetch()
        XCTAssertTrue(returned[1].history.isEmpty, "A computer added again must not show history from before it was removed")
    }
    func testEmptyListWithExpiredSessionAsksToSignInAgain() async throws {
        let client = makeClient()
        for (status, expected) in [(401, DashboardError.authentication), (404, .http(404))] {
            StubProtocol.state.set { request in
                if request.url!.path.hasSuffix("auth-refresh") { return (status, Data("{}".utf8)) }
                if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
                return (200, Data(#"{"totalPages":0,"items":[]}"#.utf8))
            }
            try await client.signIn(email: "fixture", password: "fixture")
            do { _ = try await client.fetch(); XCTFail("An unconfirmed empty list must not be shown as no computers") }
            catch { XCTAssertEqual(error as? DashboardError, expected) }
        }
    }
    func testAlertsIncludeAnActiveOneOlderThanTheNewestPage() async throws {
        let client = makeClient()
        StubProtocol.state.set { request in
            if request.httpMethod == "POST" { return (200, Data(#"{"token":"fixture"}"#.utf8)) }
            XCTAssertTrue(request.url!.path.contains("alerts_history"))
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            XCTAssertEqual(query.first { $0.name == "perPage" }?.value, "50")
            let ended = #"{"id":"a2","system":"host1","name":"CPU","value":88,"created":"2026-10-15 12:00:00.000Z","resolved":"2026-10-15 12:30:00.000Z"}"#
            let active = #"{"id":"a1","system":"host1","name":"Disk","value":91.5,"created":"2026-10-01 12:00:00.000Z","resolved":""}"#
            let recent = #"{"id":"a3","system":"host1","name":"Memory","value":90,"created":"2026-10-14 12:00:00.000Z","resolved":""}"#
            let filter = query.first { $0.name == "filter" }?.value
            if let filter { XCTAssertEqual(filter, "resolved = ''") }
            return (200, Data(#"{"totalPages":\#(filter == nil ? 2 : 1),"items":[\#(filter == nil ? "\(ended),\(recent)" : "\(recent),\(active)")]}"#.utf8))
        }
        try await client.signIn(email: "fixture", password: "fixture")
        let alerts = try await client.alerts()
        XCTAssertEqual(alerts.map(\.id), ["a2", "a3", "a1"], "An alert on both pages must appear once")
        XCTAssertEqual(alerts.map(\.isActive), [false, true, true])
        XCTAssertEqual(alerts[0].endedAt, PBDate.parse("2026-10-15 12:30:00.000Z"))
        XCTAssertNil(alerts[2].endedAt)
        XCTAssertEqual(alerts[2].value, 91.5)
    }
    func testTimeoutIsActionable() async {
        StubProtocol.state.set { _ in throw URLError(.timedOut) }
        do { try await makeClient().signIn(email: "x", password: "x"); XCTFail("Expected timeout") }
        catch {
            XCTAssertEqual(error as? DashboardError, .transport(URLError.timedOut.rawValue))
            XCTAssertTrue(error.localizedDescription.contains("did not respond in time"))
            XCTAssertTrue(error.localizedDescription.contains("Network -1001"))
        }
    }
    func testDNSConnectionAndTLSFailuresExplainTheNextStepWithoutLeakingDetails() async {
        for (code, expected) in [
            (URLError.cannotFindHost, "Could not find that server (Network -1003)."),
            (URLError.dnsLookupFailed, "Could not find that server (Network -1006)."),
            (URLError.cannotConnectToHost, "Could not connect to that server (Network -1004)."),
            (URLError.secureConnectionFailed, "Could not establish a secure connection (Network -1200)."),
            (URLError.serverCertificateUntrusted, "Could not establish a secure connection (Network -1202)."),
            (URLError.notConnectedToInternet, "Could not reach the server (Network -1009).")
        ] {
            let message = DashboardError.transport(code.rawValue).localizedDescription
            XCTAssertTrue(message.contains(expected), message)
            XCTAssertTrue(message.contains("Check"), message)
        }
        StubProtocol.state.set { _ in throw URLError(.cannotFindHost, userInfo: [NSLocalizedDescriptionKey: "private-secret-response"]) }
        do { try await makeClient().signIn(email: "x", password: "x"); XCTFail("Expected DNS failure") }
        catch {
            XCTAssertEqual(error as? DashboardError, .transport(URLError.cannotFindHost.rawValue))
            XCTAssertTrue(error.localizedDescription.contains("Could not find that server"))
            XCTAssertFalse(error.localizedDescription.contains("private-secret-response"))
        }
    }
    func testCancelledRequestRemainsCancellation() async {
        StubProtocol.state.set { _ in throw URLError(.cancelled) }
        do { try await makeClient().signIn(email: "x", password: "x"); XCTFail("Expected cancellation") }
        catch { XCTAssertTrue(error is CancellationError) }
    }
    @MainActor func testLateSourceCannotOverwriteNewSource() async throws {
        let slow = SuspendedProvider()
        let store = DashboardStore(provider: slow)
        let pending = Task { await store.refresh() }
        while !(await slow.started) { await Task.yield() }
        store.use(FixtureProvider(scenario: .empty), demo: true)
        await store.refresh()
        await slow.finish()
        await pending.value
        XCTAssertTrue(store.hosts.isEmpty)
        XCTAssertNil(store.error)
        XCTAssertFalse(store.loading)
    }
    @MainActor func testUnexpectedProviderErrorIsRedactedAndDoesNotRequireSignIn() async {
        let store = DashboardStore(provider: UnexpectedFailureProvider())
        await store.refresh()
        XCTAssertEqual(store.error, "Refresh failed. Retrying automatically.")
        XCTAssertFalse(store.needsSignIn)
        XCTAssertFalse(store.loading)
        XCTAssertNil(store.lastSuccess)
        store.use(FixtureProvider(scenario: .empty), demo: true)
        await store.refresh()
        XCTAssertNil(store.error)
        XCTAssertNotNil(store.lastSuccess)
    }
    @MainActor func testAuthenticationFailureStopsAutomaticRequests() async {
        let provider = AuthFailureProvider()
        let store = DashboardStore(provider: provider)
        await store.refresh()
        await store.refresh()
        XCTAssertTrue(store.needsSignIn)
        let count = await provider.count
        XCTAssertEqual(count, 1)
    }
}
private actor SuspendedProvider: DashboardProvider {
    var started = false
    var continuation: CheckedContinuation<Void, Never>?
    func fetch() async throws -> [HostSnapshot] {
        await withCheckedContinuation { continuation = $0; started = true }
        return try await FixtureProvider().fetch()
    }
    func finish() { continuation?.resume(); continuation = nil }
}
private actor AuthFailureProvider: DashboardProvider {
    var count = 0
    func fetch() async throws -> [HostSnapshot] { count += 1; throw DashboardError.authentication }
}

private struct UnexpectedFailureProvider: DashboardProvider {
    func fetch() async throws -> [HostSnapshot] {
        throw NSError(domain: "private-provider-detail", code: 1, userInfo: [NSLocalizedDescriptionKey: "private upstream payload"])
    }
}
