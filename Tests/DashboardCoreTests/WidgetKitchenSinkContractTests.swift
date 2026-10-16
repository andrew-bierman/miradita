import Foundation
import XCTest
@testable import DashboardCore

/// Synthetic integration coverage: no real deployment or credentials are contacted.
final class WidgetKitchenSinkContractTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "kitchen-sink-" + name, withExtension: "json", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }
    func testConfiguredBoardFetchProjectsEveryFamilyWithoutInventingMeasurements() async throws {
        let deployment = try DeploymentConfiguration.decode(fixture("deployment"))
        let payloads = try XCTUnwrap(JSONSerialization.jsonObject(with: fixture("payloads")) as? [String: Any])
        var responses = try payloads.mapValues { try JSONSerialization.data(withJSONObject: $0) }
        responses["/board"] = try fixture("homepage")
        KitchenSinkProtocol.install(responses)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [KitchenSinkProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = OperationalClient(session: session)
        let board = try await client.fetchConfiguredBoard(deployment: deployment)
        XCTAssertEqual(board.cards.map(\.binding.source), ["beszel"] + deployment.sources.map(\.id))
        XCTAssertEqual(board.cards.map(\.type), ["hosts", "statistics", "list", "health", "gauges", "list"])
        var snapshots: [String: WidgetSnapshot] = [:]
        for source in deployment.sources { snapshots[source.id] = try await client.fetch(source: source, now: now) }
        let queue = try XCTUnwrap(snapshots["example:queue"])
        XCTAssertEqual(queue.issue, .authentication)
        guard case .statistics(let counts) = queue.value else { return XCTFail("Queue lost statistics family") }
        XCTAssertTrue(counts.allSatisfy { $0.value == .missing }, "Credential-required zero payloads are never actual zero counts")
        let workers = try XCTUnwrap(snapshots["example:workers"])
        XCTAssertEqual(workers.sampledAt, now.addingTimeInterval(-5))
        XCTAssertFalse(workers.isStale(at: now))
        guard case .list(let rows) = workers.value else { return XCTFail("Worker list lost family") }
        XCTAssertEqual(rows.map(\.state), ["Running", "Unknown"])
        let health = try XCTUnwrap(snapshots["example:health"])
        guard case .health(let services) = health.value else { return XCTFail("Health lost typed payload") }
        XCTAssertEqual(services.map(\.state), [.warning])
        XCTAssertEqual(health.sampledAt, now.addingTimeInterval(-3))
        let capacity = try XCTUnwrap(snapshots["example:capacity"])
        guard case .gauges(let gauges) = capacity.value else { return XCTFail("Gauge lost typed payload") }
        XCTAssertEqual(gauges.first?.value, 94.5)
        XCTAssertEqual(try XCTUnwrap(gauges.first?.fraction), 0.945, accuracy: 0.0001)
        XCTAssertTrue(capacity.isStale(at: now), "Retained capacity remains visibly stale")
        XCTAssertEqual(capacity.sampledAt, now.addingTimeInterval(-240))
        let activity = try XCTUnwrap(snapshots["example:activity"])
        guard case .list(let agents) = activity.value else { return XCTFail("Activity lost list family") }
        XCTAssertEqual(agents.last?.state, "Running: Unknown · Idle: Unknown")
        XCTAssertTrue(activity.config.source.contains("Partial coverage"))
        let requests = KitchenSinkProtocol.requests()
        XCTAssertEqual(Set(requests.compactMap { $0.url?.path }), Set(responses.keys))
        XCTAssertTrue(requests.allSatisfy { $0.httpMethod == "GET" && $0.value(forHTTPHeaderField: "Authorization") == nil && $0.value(forHTTPHeaderField: "Cookie") == nil })
    }
    func testExplicitCardsCanProjectOneEndpointWithoutDuplicateHomepageBindings() async throws {
        var deployment = try DeploymentConfiguration.decode(fixture("deployment"))
        deployment.boardURL = nil
        deployment.sources.removeAll { $0.activity != nil }
        for index in deployment.sources.indices {
            deployment.sources[index].endpoint = URL(string: "https://dashboard.example.invalid/shared")!
            deployment.sources[index].homepage = nil
        }
        let restored = try DeploymentConfiguration.decode(deployment.encoded())
        let layout = try DashboardConfiguration.decode(fixture("layout"))
        KitchenSinkProtocol.install(["/shared": Data(#"{"state":"Fresh","age":"2s","pending":7,"claimed":2,"gateway":"Running","heartbeat":"Unknown","status":"ok","used":42}"#.utf8)])
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [KitchenSinkProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = OperationalClient(session: session)
        var values: [String: WidgetSnapshot] = [:]
        for source in restored.sources {
            let card = try XCTUnwrap(layout.cards.first { $0.binding.source == source.id })
            let snapshot = try await client.fetch(source: source, now: now)
            XCTAssertEqual(snapshot.value.family.rawValue, card.type)
            XCTAssertEqual(snapshot.sampledAt, now.addingTimeInterval(-2))
            XCTAssertNil(snapshot.issue)
            values[source.id] = snapshot
        }
        XCTAssertEqual(values.count, 4, "A shared URL does not collapse independently configured cards")
        guard case .statistics(let counts) = values["example:queue"]?.value,
              case .health(let health) = values["example:health"]?.value,
              case .gauges(let gauges) = values["example:capacity"]?.value else { return XCTFail("Shared response lost configured types") }
        XCTAssertEqual(counts.first?.value, .number(7))
        XCTAssertEqual(health.first?.state, .healthy)
        XCTAssertEqual(gauges.first?.value, 42)
        XCTAssertEqual(Set(KitchenSinkProtocol.requests().compactMap { $0.url?.path }), ["/shared"])
    }
    func testExternallySuppliedKitchenSinkConfigurationWhenExplicitlyEnabled() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let deploymentPath = environment["PERCH_KITCHEN_SINK_DEPLOYMENT_PATH"],
              let layoutPath = environment["PERCH_KITCHEN_SINK_LAYOUT_PATH"] else {
            throw XCTSkip("Provide external kitchen-sink deployment and layout paths to validate real configuration without network access.")
        }
        let deployment = try DeploymentConfiguration.decode(Data(contentsOf: URL(fileURLWithPath: deploymentPath)))
        let layout = try DashboardConfiguration.decode(Data(contentsOf: URL(fileURLWithPath: layoutPath)))
        XCTAssertFalse(layout.cards.isEmpty)
        for card in layout.cards {
            XCTAssertFalse(card.binding.source.hasPrefix("demo:"), "A live board cannot contain a fixture source")
            if card.type == "hosts" { XCTAssertEqual(card.binding.source, "beszel"); continue }
            let source = try XCTUnwrap(deployment.source(id: card.binding.source), "Every live card must resolve an explicit source")
            XCTAssertEqual(source.family.rawValue, card.type)
            if let keys = card.binding.fieldKeys {
                XCTAssertTrue(Set(keys).isSubset(of: Set(source.fields.map(\.key))))
            }
        }
        XCTAssertEqual(Set(layout.cards.filter { $0.type != "hosts" }.map(\.binding.source)), Set(deployment.sources.map(\.id)), "Every supplied source is represented in the full board")
    }
    @MainActor func testExampleLayoutAndDeploymentPersistAllBindingsAndTypedOptions() throws {
        let suite = "KitchenSinkTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let layout = try fixture("layout")
        let sources = try fixture("deployment")
        let configuration = ConfigurationStore(defaults: defaults)
        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(configuration.apply(layout))
        XCTAssertTrue(deployment.apply(sources))
        let restoredBoard = ConfigurationStore(defaults: defaults).configuration
        let restoredSources = DeploymentStore(defaults: defaults, arguments: []).configuration
        XCTAssertEqual(restoredBoard, try DashboardConfiguration.decode(layout))
        XCTAssertEqual(restoredSources.sources, try DeploymentConfiguration.decode(sources).sources)
        for card in restoredBoard.cards where card.type != "hosts" {
            let source = try XCTUnwrap(restoredSources.source(id: card.binding.source))
            XCTAssertEqual(source.family.rawValue, card.type)
        }
        XCTAssertEqual(restoredSources.source(id: "example:health")?.fields.first?.healthStates?["degraded"], .warning)
        XCTAssertEqual(restoredSources.source(id: "example:capacity")?.fields.first?.range?.maximum, 100)
        XCTAssertTrue(restoredSources.sources.allSatisfy { $0.endpoint.host == "dashboard.example.invalid" })
    }
}
private final class KitchenSinkProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var bodies: [String: Data] = [:]
    nonisolated(unsafe) private static var captured: [URLRequest] = []
    static func install(_ values: [String: Data]) { lock.lock(); defer { lock.unlock() }; bodies = values; captured = [] }
    static func requests() -> [URLRequest] { lock.lock(); defer { lock.unlock() }; return captured }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "dashboard.example.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.captured.append(request); let data = Self.bodies[request.url!.path]; Self.lock.unlock()
        guard let data else { client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable)); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Length": String(data.count)])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
