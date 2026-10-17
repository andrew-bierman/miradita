import Foundation
import XCTest
@testable import DashboardCore

final class HomepageLayoutInventoryTests: XCTestCase, @unchecked Sendable {
    @MainActor func testThirtyThreeHTTPItemsSelectTenSaveRelaunchAndKeepCompleteEvidence() async throws {
        #if os(macOS)
        let server = try OwnershipInventoryServer()
        defer { server.stop() }
        await fulfillment(of: [server.ready], timeout: 5)
        let origin = try XCTUnwrap(server.origin)
        let deployment = DeploymentConfiguration(boardURL: origin.appendingPathComponent("board"), sources: [])
        let inventory = try await OperationalClient().fetchConfiguredBoardInventory(deployment: deployment)
        XCTAssertEqual(inventory.cards.count, 33)
        XCTAssertFalse(inventory.cards.contains { $0.id == "computers" }, "Independent Beszel is never source-owned")
        let baseline = try inventory.baseline(deployment: deployment)
        let name = "OwnershipInventory-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try DashboardConfiguration(title: "Personal", cards: []).encoded()))
        var choices = DashboardLayoutReconciliation.Choices()
        for (index, item) in baseline.cards.enumerated() {
            choices.cards[item.id] = index < 10 ? .add(nativeID: "chosen-\(index)", destinationSectionID: nil) : .skip
        }
        var candidate = try DashboardLayoutResolver.resolve(.prepare(current: store.ownedLayout, update: .available(baseline), mode: .dataOnly, choices: choices))
        candidate.configuration.importEvidence = try inventory.evidence(selecting: candidate.ownership.cardMappings)
        XCTAssertTrue(store.applyImport(candidate, confirmation: store.importConfirmation(sourceGeneration: 1), sourceGeneration: 1))
        let restored = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(restored.configuration.cards.count, 10)
        XCTAssertEqual(restored.ownedLayout.ownership.baseline?.cards.count, 33)
        XCTAssertEqual(restored.ownedLayout.ownership.cardMappings.count, 10)
        let evidence = try XCTUnwrap(restored.configuration.importEvidence)
        XCTAssertEqual(evidence.originalCardIDs.count, 33)
        XCTAssertEqual(evidence.selectedSourceCardIDs?.count, 10)
        XCTAssertEqual(evidence.selectedNativeCardIDs?.count, 10)
        XCTAssertNotNil(evidence.root)
        XCTAssertTrue(evidence.report.normalization.contains("10 of 33"))
        XCTAssertTrue(evidence.report.normalization.contains("projection"))
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoardPreview(server.payload, deployment: deployment), "Legacy rendered-preview contract remains bounded")
        #else
        throw XCTSkip("Loopback HTTP process fixture is macOS-only")
        #endif
    }

    func testAmbiguousExplicitBindingsStayUnresolvedRatherThanPickingFirstSource() throws {
        let url = URL(string: "https://example.invalid/board")!
        let source = OperationalSource(id: "bound", title: "Bound", presentation: .statistics, endpoint: url, fields: [.init(key: "count", label: "Count")], homepage: .init(group: "Work", service: "Queue"))
        let data = Data(#"[{"name":"Work","services":[{"name":"Queue","widgets":[{"type":"customapi","index":0,"service_group":"Work","service_name":"Queue"},{"type":"customapi","index":0,"service_group":"Work","service_name":"Queue"}]}]}]"#.utf8)
        XCTAssertThrowsError(try HomepageLayoutInventory.decode(data, deployment: .init(boardURL: url, sources: [source])))
    }
}

#if os(macOS)
private final class OwnershipInventoryServer: @unchecked Sendable {
    let ready = XCTestExpectation(description: "ownership inventory loopback ready")
    let payload: Data
    private let process = Process()
    private let output = Pipe()
    private let lock = NSLock()
    private let exited = DispatchSemaphore(value: 0)
    private var bytes = Data()
    private var savedOrigin: URL?
    var origin: URL? { lock.lock(); defer { lock.unlock() }; return savedOrigin }
    init() throws {
        let services: [[String: Any]] = (0..<33).map { ["name": "Synthetic service \($0)", "widgets": [["type": "unconfigured-provider", "index": $0]]] }
        payload = try JSONSerialization.data(withJSONObject: [["name": "Synthetic group", "services": services]])
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-u", "-c", Self.script, String(decoding: payload, as: UTF8.self)]
        process.standardOutput = output; process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            guard let self else { return }
            let data = handle.availableData
            lock.lock(); bytes.append(data)
            let line = bytes.contains(10) ? String(decoding: bytes, as: UTF8.self).split(separator: "\n").first : nil
            let port = line.flatMap { Int($0) }
            let first = savedOrigin == nil && port != nil
            if let port { savedOrigin = URL(string: "http://127.0.0.1:\(port)") }
            lock.unlock()
            if first { ready.fulfill(); handle.readabilityHandler = nil }
        }
        process.terminationHandler = { [exited] _ in exited.signal() }
        try process.run()
    }
    func stop() {
        output.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }
        XCTAssertEqual(exited.wait(timeout: .now() + 5), .success)
        try? output.fileHandleForReading.close(); try? output.fileHandleForWriting.close()
    }
    private static let script = #"""
import http.server, sys
body = sys.argv[1].encode()
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)
server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
print(server.server_port, flush=True)
server.serve_forever()
"""#
}
#endif
