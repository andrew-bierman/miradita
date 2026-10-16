import XCTest
import Foundation
@testable import DashboardCore

private final class OperationalStub: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var response: (Int, Data) = (200, Data())
    nonisolated(unsafe) static var networkError: URLError?
    nonisolated(unsafe) static var headers: [String: String] = [:]
    nonisolated(unsafe) static var nonHTTP = false
    nonisolated(unsafe) static var requests: [URLRequest] = []
    static func set(status: Int = 200, body: String, networkError: URLError? = nil, headers: [String: String] = [:], nonHTTP: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        response = (status, Data(body.utf8)); requests = []; self.networkError = networkError; self.headers = headers; self.nonHTTP = nonHTTP
    }
    static func lastRequest() -> URLRequest? {
        lock.lock(); defer { lock.unlock() }; return requests.last
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let result = Self.response
        let networkError = Self.networkError
        let headers = Self.headers, nonHTTP = Self.nonHTTP
        Self.lock.unlock()
        if let networkError { client?.urlProtocol(self, didFailWithError: networkError); return }
        let response: URLResponse = nonHTTP ? URLResponse(url: request.url!, mimeType: "application/json", expectedContentLength: result.1.count, textEncodingName: "utf-8") : HTTPURLResponse(url: request.url!, statusCode: result.0, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: result.1)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class OperationalClientTests: XCTestCase {
    private func client() -> OperationalClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OperationalStub.self]
        return OperationalClient(session: URLSession(configuration: configuration))
    }
    func testConfiguredFixedRoutesAndSourceFreshness() async throws {
        let now = Date(timeIntervalSince1970: 10_000)
        for source in DeploymentConfiguration.sample.sources {
            OperationalStub.set(body: #"{"state":"Fresh","age":"18s","gateway":"Stopped","active_agents":0,"heartbeat":"Unknown","pending":0,"claimed":2,"blocked":1,"completed":5}"#)
            let snapshot = try await client().fetch(source: source, now: now)
            let request = try XCTUnwrap(OperationalStub.lastRequest())
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertEqual(request.url?.host, "dashboard.example.invalid")
            XCTAssertEqual(request.url?.path, "/api/services/proxy")
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            XCTAssertEqual(query.first { $0.name == "service" }?.value, source.title)
            XCTAssertEqual(query.first { $0.name == "index" }?.value, "0")
            XCTAssertEqual(query.first { $0.name == "group" }?.value, "Work")
            XCTAssertEqual(query.count, 3)
            XCTAssertEqual(snapshot.id, source.rawValue)
            XCTAssertEqual(snapshot.sampledAt, now.addingTimeInterval(-18))
            XCTAssertFalse(snapshot.config.source.contains("Demo"))
            XCTAssertEqual(snapshot.config.staleAfter, 91)
        }
    }
    func testMissingSourceCredentialRemainsAuthenticationState() async throws {
        OperationalStub.set(body: #"{"state":"Credential required","age":"Never","pending":"—"}"#)
        let snapshot = try await client().fetch(source: .sampleStats)
        XCTAssertEqual(snapshot.issue, .authentication)
        XCTAssertNil(snapshot.sampledAt)
        guard case .statistics(let fields) = snapshot.value else { return XCTFail("Expected statistics") }
        XCTAssertTrue(fields.allSatisfy { $0.value == .missing })
    }
    func testFailuresAreRedactedAndRedirectStatusRejected() async {
        for status in [302, 401, 403, 500] {
            OperationalStub.set(status: status, body: "private upstream error")
            do { _ = try await client().fetch(source: .sampleList); XCTFail("Expected failure") }
            catch { XCTAssertEqual(error as? DashboardError, [401, 403].contains(status) ? .authentication : .http(status)) }
        }
    }
    @MainActor func testSimulatedSummaryConnectionLossRetainsOldSampleThenReplacesIt() async throws {
        OperationalStub.set(body: #"{"state":"Fresh","age":"18s","gateway":"Running","active_agents":2,"heartbeat":"Fresh"}"#)
        let store = OperationalStore(provider: client())
        await store.refresh(sources: [.sampleList])
        let initial = try XCTUnwrap(store.snapshots[OperationalSource.sampleList.rawValue])
        let sampledAt = try XCTUnwrap(initial.sampledAt)
        OperationalStub.set(body: "", networkError: URLError(.networkConnectionLost))
        await store.refresh(sources: [.sampleList])
        let failed = try XCTUnwrap(store.snapshots[OperationalSource.sampleList.rawValue])
        XCTAssertEqual(failed.issue, .unavailable)
        XCTAssertEqual(failed.sampledAt, sampledAt)
        XCTAssertTrue(failed.isStale(at: sampledAt.addingTimeInterval(92)))
        guard case .list(let retained) = failed.value else { return XCTFail("Last-good list was lost") }
        XCTAssertEqual(retained.first { $0.id == "active_agents" }?.state, "2")
        OperationalStub.set(body: #"{"state":"Fresh","age":"0s","gateway":"Stopped","active_agents":0,"heartbeat":"Unknown"}"#)
        await store.refresh(sources: [.sampleList])
        let recovered = try XCTUnwrap(store.snapshots[OperationalSource.sampleList.rawValue])
        XCTAssertNil(recovered.issue)
        XCTAssertGreaterThan(try XCTUnwrap(recovered.sampledAt), sampledAt)
        XCTAssertFalse(recovered.isStale(at: recovered.sampledAt!))
        guard case .list(let updated) = recovered.value else { return XCTFail("Expected recovered list") }
        XCTAssertEqual(updated.first { $0.id == "active_agents" }?.state, "0")
        XCTAssertEqual(updated.first { $0.id == "gateway" }?.state, "Stopped")
    }
    func testMalformedResponseDoesNotBecomeFresh() async throws {
        OperationalStub.set(body: #"{"error":"private upstream error"}"#)
        let snapshot = try await client().fetch(source: .sampleList)
        XCTAssertEqual(snapshot.issue, .unavailable)
        XCTAssertNil(snapshot.sampledAt)
    }
    func testOversizedStreamRejected() async {
        OperationalStub.set(body: String(repeating: "x", count: 262_145))
        do { _ = try await client().fetch(source: .sampleStats); XCTFail("Expected bounded response") }
        catch { XCTAssertEqual(error as? DashboardError, .invalidResponse) }
    }
    func testDeclaredOversizeAndNonHTTPResponseAreRejectedBeforeProjection() async {
        for nonHTTP in [false, true] {
            OperationalStub.set(body: "{}", headers: nonHTTP ? [:] : ["Content-Length": "262145"], nonHTTP: nonHTTP)
            do { _ = try await client().fetch(source: .sampleStats); XCTFail("Expected invalid response") }
            catch { XCTAssertEqual(error as? DashboardError, .invalidResponse) }
        }
    }
    func testMissingBoardEndpointCannotIssueRequest() async {
        OperationalStub.set(body: "[]")
        do { _ = try await client().fetchConfiguredBoard(deployment: .empty); XCTFail("Expected configuration failure") }
        catch { XCTAssertTrue(error is ConfigurationError) }
        XCTAssertNil(OperationalStub.lastRequest())
    }
    func testBoardNestingLimitAndRequiredStructure() throws {
        func nested(_ depth: Int) throws -> Data {
            var groups: [[String: Any]] = [["name": "Leaf", "services": []]]
            for _ in 0..<depth { groups = [["name": "Parent", "services": [], "groups": groups]] }
            return try JSONSerialization.data(withJSONObject: groups)
        }
        XCTAssertEqual(try OperationalClient.decodeConfiguredBoard(nested(8), deployment: .sample).cards.count, 1)
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoard(nested(9), deployment: .sample))
        for malformed in [#"{}"#, #"[{"services":[]}]"#, #"[{"name":"Work"}]"#, #"[{"name":"Work","services":[{}]}]"#] {
            XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoard(Data(malformed.utf8), deployment: .sample))
        }
    }
    func testBoardCardLimitAndDuplicateMappingsRejectRatherThanTruncate() throws {
        let widgets = Array(repeating: ["type": "unsupported", "index": 0] as [String: Any], count: 32)
        let tooMany = try JSONSerialization.data(withJSONObject: [["name": "Work", "services": [["name": "Other", "widgets": widgets]]]])
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoard(tooMany, deployment: .sample))
        let duplicate = #"[{"name":"Work","services":[{"name":"Queue","widgets":[{"type":"customapi","service_group":"Work","service_name":"Queue","index":0,"mappings":[{"field":"pending"},{"field":"pending"}]}]}]}]"#
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoard(Data(duplicate.utf8), deployment: .sample))
    }
    func testServicesWithoutWidgetsRemainExplicitUnsupportedCards() throws {
        let input = Data(#"[{"name":"Work","services":[{"name":"Plain link"},{"name":"Empty","widgets":[]}]}]"#.utf8)
        let board = try OperationalClient.decodeConfiguredBoard(input, deployment: .sample)
        XCTAssertEqual(board.cards.count, 3)
        XCTAssertEqual(board.cards.dropFirst().map(\.type), ["unsupported", "unsupported"])
        XCTAssertTrue(board.cards.dropFirst().allSatisfy { $0.notice?.contains("No widget") == true })
        XCTAssertEqual(board.sections?.map(\.title), ["Computers", "Work"])
        XCTAssertEqual(board.sections?.flatMap(\.cardIDs), board.cards.map(\.id))
    }
    func testBoardImportKeepsOnlyKnownBindingsAndLabels() async throws {
        OperationalStub.set(body: #"[{"name":"Work","services":[{"name":"Queue","widgets":[{"type":"customapi","service_group":"Work","service_name":"Queue","index":0,"url":"https://secret.invalid","token":"secret","mappings":[{"field":"pending","label":"Waiting"},{"field":"private","label":"Do not import"}]}]},{"name":"Weather","widgets":[{"type":"weather","index":0}]}],"groups":[]}]"#)
        let board = try await client().fetchConfiguredBoard(deployment: .sample)
        XCTAssertEqual(OperationalStub.lastRequest()?.url?.path, "/api/services")
        XCTAssertEqual(board.cards.count, 3)
        XCTAssertEqual(board.cards[0].binding.source, "beszel")
        XCTAssertEqual(board.cards[1].binding.fieldKeys, ["pending"])
        XCTAssertEqual(board.cards[1].binding.fieldLabels, ["pending": "Waiting"])
        XCTAssertEqual(board.cards[2].type, "unsupported")
        let encoded = String(data: try board.encoded(), encoding: .utf8)!
        XCTAssertFalse(encoded.contains("secret"))
        XCTAssertFalse(encoded.contains("private"))
    }
    func testSevenServicesConserveFourLinkOnlyAndThreeBoundWidgets() throws {
        var sources = DeploymentConfiguration.sample.sources
        var third = sources[0]
        third.id = "homepage:third"
        third.title = "Third"
        third.homepage = .init(group: "Work", service: "Third")
        sources.append(third)
        var deployment = DeploymentConfiguration.sample
        deployment.sources = sources
        let serviceWidgets: [[String: Any]] = sources.map { source in
            ["name": source.homepage!.service, "widgets": [["type": "customapi", "service_group": "Work", "service_name": source.homepage!.service, "index": 0]]]
        }
        let groups: [[String: Any]] = [
            ["name": "Links", "services": (1...4).map { ["name": "Computer \($0)", "widgets": []] as [String: Any] }],
            ["name": "Work", "services": serviceWidgets]
        ]
        let board = try OperationalClient.decodeConfiguredBoard(JSONSerialization.data(withJSONObject: groups), deployment: deployment)
        XCTAssertEqual(board.cards.count, 8, "Seven source outcomes plus the independent Beszel hosts card")
        XCTAssertEqual(board.cards.filter { $0.type == "unsupported" }.count, 4)
        XCTAssertEqual(board.sections?.map(\.title), ["Computers", "Links", "Work"])
        XCTAssertEqual(board.sections?.flatMap(\.cardIDs), board.cards.map(\.id))
        XCTAssertTrue(board.cards.suffix(3).allSatisfy { $0.binding.fieldKeys == nil })
    }
    func testExplicitUnsupportedMappingsDoNotExpandToAllFields() throws {
        let input = Data(#"[{"name":"Work","services":[{"name":"Queue","widgets":[{"type":"customapi","service_group":"Work","service_name":"Queue","index":0,"mappings":[{"field":"state"},{"field":"age"},{"field":"secret-key"}]}]}]}]"#.utf8)
        let board = try OperationalClient.decodeConfiguredBoard(input, deployment: .sample)
        XCTAssertEqual(board.cards[1].binding.fieldKeys, [])
        XCTAssertTrue(board.cards[1].notice?.contains("2 freshness") == true)
        XCTAssertTrue(board.cards[1].notice?.contains("1 unsupported") == true)
        XCTAssertFalse(String(decoding: try board.encoded(), as: UTF8.self).contains("secret-key"))
    }
    func testMalformedWidgetsAndMissingBindingsHaveDistinctSafeReasons() throws {
        let input = Data(#"[{"name":"Work","services":[{"name":"Malformed","widgets":{}},{"name":"Mixed","widgets":[null,{"type":"weather"}]},{"name":"Unbound","widgets":[{"type":"customapi","index":0}]}]}]"#.utf8)
        let board = try OperationalClient.decodeConfiguredBoard(input, deployment: .sample)
        guard board.cards.count == 5 else { return XCTFail("Expected four conserved service/widget outcomes") }
        XCTAssertTrue(board.cards[1].notice?.contains("Malformed widget collection") == true)
        XCTAssertTrue(board.cards[2].notice?.contains("Malformed widget") == true)
        XCTAssertTrue(board.cards[3].notice?.contains("Unsupported widget type") == true)
        XCTAssertTrue(board.cards[4].notice?.contains("No configured source binding") == true)
    }
    func testMalformedNestedGroupsRejectAtomically() {
        let input = Data(#"[{"name":"Work","services":[],"groups":{}}]"#.utf8)
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoard(input, deployment: .sample))
    }
    func testBoardRejectsDuplicateBindingsAndOversizedInput() {
        let widget = #"{"name":"Queue","widgets":[{"type":"customapi","service_group":"Work","service_name":"Queue","index":0}]}"#
        let duplicate = "[{\"name\":\"Work\",\"services\":[\(widget),\(widget)]}]"
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoard(Data(duplicate.utf8), deployment: .sample))
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoard(Data(repeating: 32, count: 262_145), deployment: .sample))
    }
    func testLiveConfiguredHomepageSummariesWhenExplicitlyEnabled() async throws {
        guard let path = ProcessInfo.processInfo.environment["DASHBOARD_PRIVATE_DEPLOYMENT"] else {
            throw XCTSkip("Set DASHBOARD_PRIVATE_DEPLOYMENT to an external configuration for an explicitly enabled live read-only check")
        }
        let deployment = try DeploymentConfiguration.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        let live = OperationalClient()
        let board = try await live.fetchConfiguredBoard(deployment: deployment)
        XCTAssertEqual(Set(board.cards.compactMap { deployment.source(id: $0.binding.source)?.id }), Set(deployment.sources.map(\.id)))
        for source in deployment.sources {
            let snapshot = try await live.fetch(source: source)
            XCTAssertEqual(snapshot.id, source.id)
            XCTAssertTrue(snapshot.issue == nil || snapshot.issue == .authentication)
        }
    }
}
