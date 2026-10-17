import XCTest
import Foundation
@testable import DashboardCore

final class SourceAuthorizationTests: XCTestCase {
    func testSelfHostedDNSHTTPIsNotRejectedByItsName() throws {
        XCTAssertNoThrow(try DeploymentConfiguration(boardURL: XCTUnwrap(URL(string: "http://dashboard.example.invalid:8090/api/services")), sources: []).validated())
    }
    func testOriginCanonicalizationAndCrossOriginRejection() throws {
        let reference = try SourceAuthorizationReference(origin: XCTUnwrap(URL(string: "HTTPS://EXAMPLE.invalid:443/path")), method: .basic)
        XCTAssertEqual(reference.origin.absoluteString, "https://example.invalid")
        XCTAssertNoThrow(try reference.validate(endpoint: XCTUnwrap(URL(string: "https://example.invalid/api/services?group=A"))))
        for url in ["http://example.invalid", "https://other.invalid", "https://example.invalid:8443"] {
            XCTAssertThrowsError(try reference.validate(endpoint: XCTUnwrap(URL(string: url))))
        }
        let ipv6 = try SourceAuthorizationReference(origin: XCTUnwrap(URL(string: "http://[::1]:8090/a")), method: .bearer)
        XCTAssertNoThrow(try ipv6.validate(endpoint: XCTUnwrap(URL(string: "http://[::1]:8090/b"))))
    }
    func testReferencesRoundTripWithoutSecretsAndValidateEndpoint() throws {
        let reference = try SourceAuthorizationReference(origin: XCTUnwrap(URL(string: "https://dashboard.example.invalid")), method: .bearer)
        var source = OperationalSource.sampleStats; source.authorization = reference
        let deployment = DeploymentConfiguration(boardURL: URL(string: "https://dashboard.example.invalid/api/services"), sources: [source], boardAuthorization: reference)
        let bytes = try deployment.encoded()
        XCTAssertEqual(try DeploymentConfiguration.decode(bytes).boardAuthorization, reference)
        source.endpoint = URL(string: "https://other.invalid/api")!
        XCTAssertThrowsError(try source.validated())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(reference)) as? [String: Any]); json["version"] = 2
        XCTAssertThrowsError(try JSONDecoder().decode(SourceAuthorizationReference.self, from: JSONSerialization.data(withJSONObject: json)))
    }
    func testBasicPreservesWhitespaceAndUnicodeAndSecretsAreRedacted() throws {
        let secret = "  Pässword with whitespace\n"
        let credential = try SourceCredential(method: .basic, username: "user@example.invalid", secret: secret)
        XCTAssertEqual(Data(base64Encoded: String(credential.header.dropFirst(6))).flatMap { String(data: $0, encoding: .utf8) }, "user@example.invalid:" + secret)
        XCTAssertFalse(String(reflecting: credential).contains(secret))
        XCTAssertFalse(String(reflecting: Mirror(reflecting: credential)).contains(secret))
        XCTAssertThrowsError(try SourceCredential(method: .basic, username: "bad:user", secret: secret))
        XCTAssertThrowsError(try SourceCredential(method: .basic, username: "bad\nuser", secret: secret))
        XCTAssertThrowsError(try SourceCredential(method: .basic, username: String(repeating: "a", count: 65_537), secret: secret))
        XCTAssertThrowsError(try SourceCredential(method: .bearer, secret: "token\r\ninjected"))
    }
    func testRememberOffAndForgetAndRevision() async throws {
        let store = MemorySourceCredentialStore(), service = SourceAuthorizationService(store: MemorySourceCredentialStore())
        let remembered = SourceAuthorizationService(store: store)
        let reference = try SourceAuthorizationReference(origin: XCTUnwrap(URL(string: "https://example.invalid")), method: .bearer)
        let credential = try SourceCredential(method: .bearer, secret: "synthetic-token")
        try await remembered.save(credential, for: reference, remember: true)
        let restored = try await SourceAuthorizationService(store: store).state(reference)
        XCTAssertEqual(restored, .remembered)
        try await remembered.save(credential, for: reference, remember: false)
        let state = try await remembered.state(reference)
        XCTAssertEqual(state, .sessionOnly)
        XCTAssertNil(store.load(reference))
        let old = await remembered.revision
        try await remembered.forget(reference)
        do { try await remembered.check(revision: old); XCTFail("Old request accepted") } catch is CancellationError {} catch { XCTFail("Unexpected error") }
        let forgotten = try await remembered.state(reference)
        XCTAssertEqual(forgotten, .missing)
        do { _ = try await service.header(for: reference.origin, reference: reference); XCTFail("Missing credential accepted") } catch { XCTAssertEqual(error as? SourceAuthorizationError, .credentialsRequired) }
    }
}

private final class AuthRequestStub: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var handler: (@Sendable (AuthRequestStub) -> Void)?
    static func set(_ value: @escaping @Sendable (AuthRequestStub) -> Void) { lock.withLock { handler = value } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { let action = Self.lock.withLock { Self.handler }; action?(self) }
    func respond(status: Int = 200, body: String) {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
private final class HeldAuthResponse: @unchecked Sendable {
    let lock = NSLock(); var value: AuthRequestStub?
    func set(_ value: AuthRequestStub) { lock.withLock { self.value = value } }
    func finish() { lock.withLock { value }?.respond(body: #"{"pending":12}"#) }
}

final class OperationalAuthorizationTransportTests: XCTestCase {
    private func client(_ service: SourceAuthorizationService) -> OperationalClient {
        let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [AuthRequestStub.self]
        return OperationalClient(session: URLSession(configuration: configuration), authorization: service)
    }
    @MainActor func testTwoWindowClientsShareSessionOnlyCorrectionAndForget() async throws {
        let storage = MemorySourceCredentialStore(), connections = SourceConnectionCoordinator(store: MemorySourceCredentialStore())
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://dashboard.example.invalid")!, method: .bearer)
        let coordinator = SourceConnectionCoordinator(store: storage)
        let windows = [client(coordinator.authorization), client(coordinator.authorization)]
        var source = OperationalSource.sampleStats; source.authorization = reference
        for token in ["synthetic-old", "synthetic-corrected"] {
            let saved = await coordinator.save(try SourceCredential(method: .bearer, secret: token), for: reference, remember: false)
            XCTAssertTrue(saved)
            AuthRequestStub.set { stub in XCTAssertEqual(stub.request.value(forHTTPHeaderField: "Authorization"), "Bearer " + token); stub.respond(body: #"{"pending":7}"#) }
            for window in windows { _ = try await window.fetch(source: source) }
            XCTAssertNil(storage.load(reference))
        }
        let separate = try await connections.state(reference); XCTAssertEqual(separate, .missing)
        let forgotten = await coordinator.forget(reference); XCTAssertTrue(forgotten)
        AuthRequestStub.set { _ in XCTFail("Neither window may send after shared Forget") }
        for window in windows {
            do { _ = try await window.fetch(source: source); XCTFail("Window reused forgotten credential") }
            catch { XCTAssertEqual(error as? SourceAuthorizationError, .credentialsRequired) }
        }
    }
    func testAssignedBoardAndProxyReceiveHeaderButAnonymousDoesNot() async throws {
        let service = SourceAuthorizationService()
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://dashboard.example.invalid")!, method: .basic)
        try await service.save(SourceCredential(method: .basic, username: "test", secret: "synthetic-password"), for: reference, remember: false)
        AuthRequestStub.set { stub in
            XCTAssertEqual(stub.request.value(forHTTPHeaderField: "Authorization"), "Basic " + Data("test:synthetic-password".utf8).base64EncodedString())
            stub.respond(body: stub.request.url!.path == "/api/services" ? "[]" : #"{"state":"Fresh","age":"0s","pending":12}"#)
        }
        var source = OperationalSource.sampleStats; source.authorization = reference
        let instance = client(service)
        _ = try await instance.fetch(source: source)
        _ = try await instance.fetchConfiguredBoardPreview(deployment: .init(boardURL: URL(string: "https://dashboard.example.invalid/api/services")!, sources: [], boardAuthorization: reference))
        AuthRequestStub.set { stub in XCTAssertNil(stub.request.value(forHTTPHeaderField: "Authorization")); stub.respond(body: #"{"pending":0}"#) }
        source.authorization = nil; source.freshness = nil
        _ = try await instance.fetch(source: source)
    }
    func testMissingCredentialsFailBeforeRequestAndBearerSendsOnlyItsAssignment() async throws {
        let service = SourceAuthorizationService()
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://dashboard.example.invalid")!, method: .bearer)
        var source = OperationalSource.sampleStats; source.authorization = reference
        AuthRequestStub.set { _ in XCTFail("Missing credential must not make a request") }
        do { _ = try await client(service).fetch(source: source); XCTFail("Missing credential accepted") } catch { XCTAssertEqual(error as? SourceAuthorizationError, .credentialsRequired) }
        try await service.save(SourceCredential(method: .bearer, secret: "synthetic-bearer"), for: reference, remember: false)
        for status in [401, 403] {
            AuthRequestStub.set { stub in XCTAssertEqual(stub.request.value(forHTTPHeaderField: "Authorization"), "Bearer synthetic-bearer"); stub.respond(status: status, body: "private failure") }
            do { _ = try await client(service).fetch(source: source); XCTFail("Unauthorized accepted") } catch { XCTAssertEqual(error as? SourceAuthorizationError, .credentialsRejected); XCTAssertTrue(error.localizedDescription.contains("source connection")) }
        }
    }
    @MainActor func testForgetWhileResponseIsPendingCannotPopulateStore() async throws {
        let service = SourceAuthorizationService()
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://dashboard.example.invalid")!, method: .bearer)
        try await service.save(SourceCredential(method: .bearer, secret: "synthetic-bearer"), for: reference, remember: false)
        var source = OperationalSource.sampleStats; source.authorization = reference; source.freshness = nil
        let store = OperationalStore(provider: client(service))
        let held = HeldAuthResponse(), started = expectation(description: "request started")
        AuthRequestStub.set { stub in held.set(stub); started.fulfill() }
        let fetch = Task { await store.refresh(sources: [source]) }
        await fulfillment(of: [started], timeout: 5)
        try await service.forget(reference); held.finish(); await fetch.value
        XCTAssertTrue(store.snapshots.isEmpty)
        await store.refresh(sources: [source])
        XCTAssertEqual(store.snapshots[source.id]?.issue, .authentication)
    }
    func testCredentialCorrectionWhileBoardPreviewIsPendingRejectsCandidate() async throws {
        let service = SourceAuthorizationService()
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://dashboard.example.invalid")!, method: .bearer)
        try await service.save(SourceCredential(method: .bearer, secret: "synthetic-old"), for: reference, remember: false)
        let held = HeldAuthResponse(), started = expectation(description: "preview started")
        AuthRequestStub.set { stub in held.set(stub); started.fulfill() }
        let instance = client(service)
        let deployment = DeploymentConfiguration(boardURL: URL(string: "https://dashboard.example.invalid/api/services")!, sources: [], boardAuthorization: reference)
        let preview = Task { try await instance.fetchConfiguredBoardPreview(deployment: deployment) }
        await fulfillment(of: [started], timeout: 5)
        try await service.save(SourceCredential(method: .bearer, secret: "synthetic-new"), for: reference, remember: false)
        held.finish()
        do { _ = try await preview.value; XCTFail("Old preview accepted") } catch is CancellationError {} catch { XCTFail("Expected cancellation, not a source/parser error") }
    }
}
