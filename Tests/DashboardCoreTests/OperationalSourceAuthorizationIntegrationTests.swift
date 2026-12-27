#if os(macOS)
import Foundation
import XCTest
@testable import DashboardCore

/// Opt-in, disposable local workerd; credentials are public synthetic fixture values only.
final class OperationalSourceAuthorizationIntegrationTests: XCTestCase, @unchecked Sendable {
    @MainActor func testRealWorkerProtectedImportRecoveryAndIndependentDirectBeszel() async throws {
        guard ProcessInfo.processInfo.environment["MIRADITA_LOCAL_WORKER_TEST"] == "1" else { throw XCTSkip("Opt-in disposable local Worker integration") }
        let runtime = try SourceAuthWorkerRuntime()
        defer { runtime.stop() }
        await fulfillment(of: [runtime.ready], timeout: 15)
        let origin = try XCTUnwrap(runtime.origin)
        let credential = try SourceCredential(method: .basic, username: "synthetic@example.invalid", secret: "synthetic-local-integration-password")
        let reference = try SourceAuthorizationReference(origin: origin, method: .basic)
        let secure = MemorySourceCredentialStore(), authorization = SourceAuthorizationService(store: MemorySourceCredentialStore())
        let remembered = SourceAuthorizationService(store: secure)
        try await remembered.save(credential, for: reference, remember: true)
        let client = OperationalClient(authorization: remembered)
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let attachment = root.appendingPathComponent("services/miradita-worker/test/reviewer/reviewer-source.json")
        let json = try String(contentsOf: attachment, encoding: .utf8)
        let publicConfig = try DeploymentConfiguration.decode(Data(json.utf8))
        XCTAssertNil(publicConfig.boardAuthorization)
        XCTAssertTrue(publicConfig.sources.allSatisfy { $0.authorization == nil })
        let local = json.replacingOccurrences(of: "https://reviewer.example.invalid", with: origin.absoluteString)
        var deployment = try DeploymentConfiguration.decode(Data(local.utf8))
        let advertised = try await client.fetchDeployment(url: origin.appendingPathComponent("synthetic/deployment"), reference: reference)
        XCTAssertEqual(deployment, advertised)
        deployment.boardAuthorization = reference
        for index in deployment.sources.indices { deployment.sources[index].authorization = reference }
        let preview = try await client.fetchConfiguredBoardPreview(deployment: deployment)
        XCTAssertEqual(preview.configuration.cards.count, 4)
        XCTAssertNotNil(preview.configuration.importEvidence)
        let roundTrip = try DashboardConfiguration.decode(preview.configuration.encoded())
        XCTAssertEqual(roundTrip.importEvidence, preview.configuration.importEvidence)
        do {
            _ = try await client.fetchDeployment(url: origin.appendingPathComponent("synthetic/deployment"))
            XCTFail("An anonymous request must not inherit the previous Basic header or connection authentication")
        } catch { XCTAssertEqual(error as? DashboardError, .authentication) }
        let store = OperationalStore(provider: client)
        await store.refresh(sources: deployment.sources)
        XCTAssertEqual(store.snapshots.count, 3)
        for source in deployment.sources {
            let snapshot = try XCTUnwrap(store.snapshots[source.id])
            XCTAssertNil(snapshot.issue); XCTAssertNotNil(snapshot.sourceDocument?.root)
        }
        guard case .statistics(let overview) = store.snapshots["synthetic-overview"]?.value,
              case .statistics(let host) = store.snapshots["synthetic-host"]?.value else { return XCTFail("Expected typed Homepage Beszel projections") }
        XCTAssertEqual(overview.first { $0.id == "systems" }?.value, .number(2))
        XCTAssertEqual(Set(host.map(\.id)), Set(["name", "status", "updated", "cpu", "memory", "disk", "network"]))
        let queue = try XCTUnwrap(deployment.sources.first { $0.id == "synthetic-queue" })
        guard case .statistics(let initial) = store.snapshots[queue.id]?.value else { return XCTFail("Expected real queue response") }
        XCTAssertEqual(initial.first { $0.id == "pending" }?.value, .number(7))

        // A real production direct client has a separate login/token/session contract.
        let direct = try BeszelClient(server: ServerAddress(origin.absoluteString))
        let directCredential = try await direct.authenticate(email: "synthetic@example.invalid", password: "synthetic-local-integration-password")
        let bearerReference = try SourceAuthorizationReference(origin: origin, method: .bearer)
        try await remembered.save(SourceCredential(method: .bearer, secret: directCredential.token), for: bearerReference, remember: false)
        _ = try await client.fetchDeployment(url: origin.appendingPathComponent("synthetic/deployment"), reference: bearerReference)
        try await direct.validateSession()
        let hosts = try await direct.fetch()
        XCTAssertEqual(hosts.count, 2); XCTAssertTrue(hosts.allSatisfy { $0.history.count == 60 })
        let other = try BeszelClient(server: ServerAddress(origin.absoluteString))
        try await other.restore(directCredential); try await other.validateSession(); await direct.signOut(); await other.signOut()
        let afterDirectSignOut = try await client.fetch(source: queue)
        XCTAssertNil(afterDirectSignOut.issue)
        await store.refresh(sources: deployment.sources)

        let offline = try runtime.scenario("offline")
        await fulfillment(of: [offline], timeout: 15)
        XCTAssertEqual(runtime.origin, origin)
        await store.refresh(sources: [queue])
        let failed = try XCTUnwrap(store.snapshots[queue.id])
        XCTAssertEqual(failed.issue, .unavailable)
        guard case .statistics(let retained) = failed.value else { return XCTFail("Last known data lost") }
        XCTAssertEqual(retained.first { $0.id == "pending" }?.value, .number(7))
        let healthy = try runtime.scenario("healthy")
        await fulfillment(of: [healthy], timeout: 15)
        await store.refresh(sources: [queue]); XCTAssertNil(store.snapshots[queue.id]?.issue)
        try await remembered.save(SourceCredential(method: .basic, username: "synthetic@example.invalid", secret: "wrong-synthetic"), for: reference, remember: true)
        await store.refresh(sources: [queue]); XCTAssertEqual(store.snapshots[queue.id]?.issue, .authentication)
        try await remembered.save(credential, for: reference, remember: true)
        let restored = OperationalClient(authorization: SourceAuthorizationService(store: secure))
        let restoredSnapshot = try await restored.fetch(source: queue)
        XCTAssertNil(restoredSnapshot.issue)
        try await remembered.forget(reference)
        do { _ = try await OperationalClient(authorization: SourceAuthorizationService(store: secure)).fetch(source: queue); XCTFail("Forget must survive new client") }
        catch { XCTAssertEqual(error as? SourceAuthorizationError, .credentialsRequired) }
        do { _ = try await OperationalClient(authorization: authorization).fetchConfiguredBoardPreview(deployment: deployment); XCTFail("Unassigned service cannot reuse direct session") }
        catch { XCTAssertEqual(error as? SourceAuthorizationError, .credentialsRequired) }
    }
}

private final class SourceAuthWorkerRuntime: @unchecked Sendable {
    let ready = XCTestExpectation(description: "local workerd ready")
    private let process = Process(), output = Pipe(), input = Pipe(), exited = DispatchSemaphore(value: 0), lock = NSLock()
    private var bytes = Data(), savedOrigin: URL?, pending: XCTestExpectation?
    var origin: URL? { lock.withLock { savedOrigin } }
    init() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["node", "test/swift-client-server.mjs"]
        process.currentDirectoryURL = root.appendingPathComponent("services/miradita-worker")
        process.standardOutput = output; process.standardInput = input; process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [exited] _ in exited.signal() }
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            guard let self else { return }
            let data = handle.availableData
            // An empty read is end of file. Left installed, the handler would fire in a tight loop.
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            var completions: [XCTestExpectation] = []
            lock.withLock {
                bytes.append(data)
                while let newline = bytes.firstIndex(of: 10) {
                    let line = Data(bytes[..<newline]); bytes.removeSubrange(...newline)
                    guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: String], let text = object["origin"], let url = URL(string: text) else { continue }
                    savedOrigin = url
                    if object["event"] == "ready" { completions.append(ready) }
                    else if let waiting = pending { pending = nil; completions.append(waiting) }
                }
            }
            for completion in completions { completion.fulfill() }
        }
        try process.run()
    }
    func scenario(_ name: String) throws -> XCTestExpectation {
        let expectation = XCTestExpectation(description: "local workerd scenario updated")
        lock.withLock { pending = expectation }
        try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: ["scenario": name]) + Data([10]))
        return expectation
    }
    func stop() {
        output.fileHandleForReading.readabilityHandler = nil
        try? input.fileHandleForWriting.close()
        if exited.wait(timeout: .now() + 5) != .success {
            if process.isRunning { process.terminate() }
            XCTAssertEqual(exited.wait(timeout: .now() + 5), .success, "Local fixture did not stop")
        }
        try? output.fileHandleForReading.close(); try? output.fileHandleForWriting.close()
    }
}
#endif
