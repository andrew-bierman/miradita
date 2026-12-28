import XCTest
import Foundation
@testable import DashboardCore

private final class SessionMemoryStore: SessionTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: SessionCredential?
    var locked = false
    var failSave = false
    var failDelete = false
    private(set) var saves = 0
    func loadSelected() throws -> SessionCredential? { try lock.withLock { if locked { throw KeychainSessionStoreError.unavailable }; return value } }
    func save(_ credential: SessionCredential) throws {
        try lock.withLock { if failSave { throw DashboardError.unavailable }; value = credential; saves += 1 }
    }
    func deleteAll() throws {
        try lock.withLock { if failDelete { throw DashboardError.unavailable }; value = nil }
    }
    func delete(_ identity: SessionIdentity) throws {
        try lock.withLock { if failDelete { throw DashboardError.unavailable }; if value?.identity == identity { value = nil } }
    }
}
private final class SessionStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var response: @Sendable (URLRequest) throws -> (Int, String) = { _ in (200, "") }
    static func set(_ body: @escaping @Sendable (URLRequest) throws -> (Int, String)) { lock.withLock { response = body } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let handler = Self.lock.withLock { Self.response }
        do {
            let (status, body) = try handler(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_800_000_000)
    var now: @Sendable () -> Date { { self.lock.withLock { self.date } } }
    func advance(hours: Double) { lock.withLock { date += hours * 3600 } }
}
private final class RequestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    var count: Int { lock.withLock { value } }
    func next() -> Int { lock.withLock { value += 1; return value } }
}
@MainActor final class BeszelSessionTests: XCTestCase {
    private let server = try! ServerAddress("https://metrics.example.invalid")
    private func coordinator(_ store: SessionMemoryStore, now: @escaping @Sendable () -> Date = { Date() }) -> BeszelSessionCoordinator {
        BeszelSessionCoordinator(store: store, clientFactory: { server in
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [SessionStub.self]
            return BeszelClient(session: URLSession(configuration: config), server: server, now: now)
        })
    }
    private func success() {
        SessionStub.set { request in
            if request.httpMethod == "POST" { return (200, #"{"token":"synthetic-token","record":{"id":"account-a"}}"#) }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "synthetic-token")
            return (200, #"{"items":[],"totalPages":0}"#)
        }
    }
    func testSignInDistinguishesTransportRejectionResponseAndStorageWithoutLeakingDetails() async throws {
        let storage = SessionMemoryStore()
        let session = coordinator(storage)
        SessionStub.set { _ in throw URLError(.appTransportSecurityRequiresSecureConnection, userInfo: [NSLocalizedDescriptionKey: "private-secret-response"]) }
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        XCTAssertTrue(session.error?.contains("-1022") == true)
        XCTAssertTrue(session.error?.contains("transport security") == true)
        XCTAssertFalse(session.error?.contains("private-secret-response") == true)
        SessionStub.set { _ in (400, #"{"message":"private-secret-response"}"#) }
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        XCTAssertEqual(session.error, "The server rejected sign-in. Check your existing Beszel email and password.")
        SessionStub.set { _ in (200, "{}") }
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        XCTAssertEqual(session.error, DashboardError.invalidResponse.localizedDescription)
        success(); storage.failSave = true
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        XCTAssertEqual(session.error, "The server accepted sign-in, but this device could not save the session securely. Turn off Remember to use this app session only, or retry secure storage.")
        XCTAssertNil(session.client)
        XCTAssertNil(try storage.loadSelected())
        storage.failSave = false; storage.failDelete = true
        await session.signIn(server: server, email: "fixture", password: "synthetic", remember: false)
        XCTAssertEqual(session.error, "The server accepted sign-in, but this device could not remove its previously saved session. Retry before using a session without Remember.")
        XCTAssertNil(session.client)
    }

    func testRelaunchRestoresServerAccountAndDisconnectDeletes() async throws {
        success()
        let storage = SessionMemoryStore()
        let first = coordinator(storage)
        await first.signIn(server: server, email: "fixture@example.invalid", password: "synthetic")
        XCTAssertEqual(first.identity?.accountID, "account-a")
        XCTAssertNotNil(try storage.loadSelected())
        let relaunched = coordinator(storage)
        await relaunched.restore()
        XCTAssertNotNil(relaunched.client)
        XCTAssertEqual(relaunched.identity, first.identity)
        await relaunched.disconnect()
        XCTAssertNil(try storage.loadSelected())
        XCTAssertNil(relaunched.client)
    }
    func testOfflineRestoreRetainsCredentialAnd403DoesNotForgetBut401Does() async throws {
        success(); let storage = SessionMemoryStore(); let original = coordinator(storage)
        await original.signIn(server: server, email: "fixture", password: "synthetic")
        SessionStub.set { _ in throw URLError(.networkConnectionLost) }
        let offline = coordinator(storage); await offline.restore()
        XCTAssertNotNil(offline.client); XCTAssertNotNil(offline.error)
        success(); try await offline.client?.validateSession(); offline.handleSuccessfulFetch()
        XCTAssertNil(offline.error)
        SessionStub.set { _ in (403, "{}") }
        let denied = coordinator(storage); await denied.restore()
        XCTAssertNotNil(try storage.loadSelected()); XCTAssertNotNil(denied.client)
        SessionStub.set { _ in (401, "{}") }
        let expired = coordinator(storage); await expired.restore()
        XCTAssertNil(try storage.loadSelected()); XCTAssertNil(expired.client); XCTAssertNotNil(expired.error)
    }
    func testSaveFailureKeepsExistingClientAndForgetFailureCanRetry() async throws {
        success(); let storage = SessionMemoryStore(); let session = coordinator(storage)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        let first = session.client
        storage.failSave = true
        await session.signIn(server: try ServerAddress("https://other.example.invalid"), email: "fixture", password: "synthetic")
        XCTAssertTrue(first === session.client); XCTAssertNotNil(session.error)
        storage.failDelete = true
        await session.disconnect()
        XCTAssertNil(session.client); XCTAssertNotNil(session.error); XCTAssertNotNil(try storage.loadSelected())
        storage.failDelete = false
        await session.disconnect()
        XCTAssertNil(try storage.loadSelected()); XCTAssertNil(session.error)
    }
    func testSessionOnlyReauthenticationRemovesPreviousSavedSelection() async throws {
        success(); let storage = SessionMemoryStore(); let session = coordinator(storage)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        await session.signIn(server: server, email: "fixture", password: "synthetic", remember: false)
        XCTAssertNotNil(session.client); XCTAssertNil(try storage.loadSelected())
        try await session.client?.validateSession()
    }
    func testCanceledCandidateCannotReplaceOrPersistSession() async throws {
        success(); let storage = SessionMemoryStore(); let session = coordinator(storage)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        let first = session.client
        let started = expectation(description: "candidate request")
        let release = DispatchSemaphore(value: 0)
        SessionStub.set { _ in
            started.fulfill()
            guard release.wait(timeout: .now() + 5) == .success else { throw URLError(.timedOut) }
            return (200, #"{"token":"late-token","record":{"id":"late-account"}}"#)
        }
        let pending = Task { await session.signIn(server: server, email: "fixture", password: "synthetic") }
        await fulfillment(of: [started], timeout: 3)
        session.cancelPending(); release.signal(); await pending.value
        XCTAssertTrue(first === session.client)
        XCTAssertEqual(try storage.loadSelected()?.identity.accountID, "account-a")
    }
    func testLockedStorageRetriesOnlyUntilExplicitDisconnect() async throws {
        success(); let storage = SessionMemoryStore(); let original = coordinator(storage)
        await original.signIn(server: server, email: "fixture", password: "synthetic")
        storage.locked = true
        let relaunched = coordinator(storage); await relaunched.restore()
        XCTAssertTrue(relaunched.canRetryRestore); XCTAssertNil(relaunched.client)
        storage.locked = false
        await relaunched.restore()
        XCTAssertNotNil(relaunched.client); XCTAssertFalse(relaunched.canRetryRestore)
        await relaunched.disconnect()
        XCTAssertFalse(relaunched.canRetryRestore); XCTAssertNil(try storage.loadSelected())
    }
    func testDisconnectDuringRestoreCannotResurrectRememberedSession() async throws {
        success(); let storage = SessionMemoryStore(); let original = coordinator(storage)
        await original.signIn(server: server, email: "fixture", password: "synthetic")
        let started = expectation(description: "restore validation")
        let release = DispatchSemaphore(value: 0)
        SessionStub.set { _ in
            started.fulfill()
            guard release.wait(timeout: .now() + 5) == .success else { throw URLError(.timedOut) }
            return (200, #"{"token":"late-token","record":{"id":"account-a"}}"#)
        }
        let relaunched = coordinator(storage)
        let pending = Task { await relaunched.restore() }
        await fulfillment(of: [started], timeout: 3)
        await relaunched.disconnect()
        release.signal(); await pending.value
        XCTAssertNil(relaunched.client); XCTAssertNil(relaunched.identity)
        XCTAssertNil(try storage.loadSelected()); XCTAssertNil(relaunched.error)
        XCTAssertEqual(storage.saves, 1, "Only the sign-in may have saved")
    }
    func testReplacementUsesNewAccountAndLateOldClientDisposalDoesNotForgetIt() async throws {
        success(); let storage = SessionMemoryStore(); let session = coordinator(storage)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        let old = session.client
        SessionStub.set { request in
            if request.httpMethod == "POST" { return (200, #"{"token":"replacement","record":{"id":"account-b"}}"#) }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "replacement")
            return (200, #"{"items":[],"totalPages":0}"#)
        }
        let different = try ServerAddress("https://other.example.invalid")
        await session.signIn(server: different, email: "fixture", password: "synthetic")
        await old?.signOut()
        XCTAssertEqual(try storage.loadSelected()?.identity.accountID, "account-b")
        XCTAssertEqual(session.identity?.origin, different.url)
        try await session.client?.validateSession()
        SessionStub.set { _ in (200, #"{"token":"unscoped"}"#) }
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        XCTAssertEqual(session.identity?.accountID, "account-b")
        XCTAssertEqual(try storage.loadSelected()?.identity.accountID, "account-b")
    }
    func testRevokedActiveSessionForgetsAndExplainsSignInRequired() async throws {
        success(); let storage = SessionMemoryStore(); let session = coordinator(storage)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        SessionStub.set { _ in (401, "{}") }
        do { try await session.client?.validateSession(); XCTFail("Expected revoked session") } catch {}
        await session.handleAuthenticationFailure()
        XCTAssertNil(session.client); XCTAssertNil(try storage.loadSelected())
        XCTAssertTrue(session.error?.contains("expired") == true)
        XCTAssertEqual(session.ending, .expired)
        success()
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        XCTAssertNil(session.ending)
        await session.disconnect()
        XCTAssertEqual(session.ending, .forgotten)
    }
    func testRejectedSavedSessionEndsAsExpiredOnRelaunch() async throws {
        success(); let storage = SessionMemoryStore()
        await coordinator(storage).signIn(server: server, email: "fixture", password: "synthetic")
        SessionStub.set { _ in (401, "{}") }
        let relaunched = coordinator(storage)
        await relaunched.restore()
        XCTAssertNil(relaunched.client); XCTAssertNil(try storage.loadSelected())
        XCTAssertEqual(relaunched.ending, .expired)
        XCTAssertEqual(relaunched.error, "Your saved session expired or was revoked. Connect to sign in again.")
    }
    func testRestoreExplainsSelfHostedDNSAndTLSFailuresAndKeepsSavedSession() async throws {
        success()
        let storage = SessionMemoryStore()
        let server = try ServerAddress("http://hub.example.ts.net:8090/")
        await coordinator(storage).signIn(server: server, email: "fixture", password: "synthetic")
        XCTAssertEqual(try storage.loadSelected()?.identity.origin.absoluteString, "http://hub.example.ts.net:8090")
        for (code, expected) in [
            (URLError.cannotFindHost, "Could not find that server (Network -1003)."),
            (URLError.secureConnectionFailed, "Could not establish a secure connection (Network -1200).")
        ] {
            let rawCode = code.rawValue
            SessionStub.set { _ in throw URLError(URLError.Code(rawValue: rawCode)) }
            let relaunched = coordinator(storage)
            await relaunched.restore()
            XCTAssertNotNil(relaunched.client)
            XCTAssertEqual(relaunched.identity?.origin, server.url)
            XCTAssertTrue(relaunched.error?.contains("Saved session could not be verified. \(expected)") == true)
            XCTAssertNotNil(try storage.loadSelected())
        }
        SessionStub.set { _ in (403, "{}") }
        let denied = coordinator(storage)
        await denied.restore()
        XCTAssertNotNil(denied.client)
        XCTAssertTrue(denied.error?.contains("Saved session could not be verified. Hub request failed (HTTP 403).") == true)
        XCTAssertNotNil(try storage.loadSelected())
    }
    /// Answers `auth-refresh` with `status` and a token naming how many renewals there have been.
    private func hub(renewals: RequestCounter, status: Int = 200) {
        SessionStub.set { request in
            if request.url!.path.hasSuffix("auth-refresh") {
                return (status, #"{"token":"renewed-\#(renewals.next())","record":{"id":"account-a"}}"#)
            }
            if request.httpMethod == "POST" { return (200, #"{"token":"signed-in","record":{"id":"account-a"}}"#) }
            return (200, #"{"items":[{"id":"host1","name":"Host","status":"up"}],"totalPages":1}"#)
        }
    }
    func testRestoreRenewsOnceAndAgainAfterTwelveHours() async throws {
        let storage = SessionMemoryStore(), clock = TestClock(), renewals = RequestCounter()
        hub(renewals: renewals)
        await coordinator(storage, now: clock.now).signIn(server: server, email: "fixture", password: "synthetic")
        XCTAssertEqual(renewals.count, 0)
        let session = coordinator(storage, now: clock.now)
        await session.restore()
        XCTAssertEqual(renewals.count, 1)
        XCTAssertEqual(try storage.loadSelected()?.token, "renewed-1")
        clock.advance(hours: 11.9)
        session.handleSuccessfulFetch(); await session.renewal?.value
        XCTAssertEqual(renewals.count, 1, "A recent session must not renew on every refresh")
        clock.advance(hours: 0.2)
        session.handleSuccessfulFetch(); await session.renewal?.value
        XCTAssertEqual(renewals.count, 2)
        XCTAssertEqual(try storage.loadSelected()?.token, "renewed-2")
        XCTAssertNil(session.error)
    }
    func testSessionRestoredOfflineRenewsAndSavesOnceTheHubAnswers() async throws {
        let storage = SessionMemoryStore(), clock = TestClock(), renewals = RequestCounter()
        hub(renewals: renewals)
        await coordinator(storage, now: clock.now).signIn(server: server, email: "fixture", password: "synthetic")
        SessionStub.set { _ in throw URLError(.notConnectedToInternet) }
        let session = coordinator(storage, now: clock.now)
        await session.restore()
        XCTAssertNotNil(session.client); XCTAssertNotNil(session.error)
        XCTAssertEqual(try storage.loadSelected()?.token, "signed-in")
        hub(renewals: renewals)
        session.handleSuccessfulFetch(); await session.renewal?.value
        XCTAssertNil(session.error)
        XCTAssertEqual(try storage.loadSelected()?.token, "renewed-1")
    }
    func testRenewalWithoutRememberWritesNothing() async throws {
        let storage = SessionMemoryStore(), clock = TestClock(), renewals = RequestCounter()
        hub(renewals: renewals)
        let session = coordinator(storage, now: clock.now)
        await session.signIn(server: server, email: "fixture", password: "synthetic", remember: false)
        clock.advance(hours: 13)
        session.handleSuccessfulFetch(); await session.renewal?.value
        XCTAssertEqual(renewals.count, 1)
        XCTAssertEqual(storage.saves, 0)
        XCTAssertNil(try storage.loadSelected())
        XCTAssertNotNil(session.client)
    }
    func testFailedSaveKeepsRenewedTokenUntilTheNextRenewal() async throws {
        let storage = SessionMemoryStore(), clock = TestClock(), renewals = RequestCounter()
        hub(renewals: renewals)
        let session = coordinator(storage, now: clock.now)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        storage.failSave = true
        clock.advance(hours: 13)
        session.handleSuccessfulFetch(); await session.renewal?.value
        XCTAssertNotNil(session.client)
        XCTAssertNil(session.error)
        let inMemory = await session.client?.credential?.token
        XCTAssertEqual(inMemory, "renewed-1")
        storage.failSave = false
        session.handleSuccessfulFetch(); await session.renewal?.value
        XCTAssertEqual(try storage.loadSelected()?.token, "signed-in")
        clock.advance(hours: 13)
        session.handleSuccessfulFetch(); await session.renewal?.value
        XCTAssertEqual(try storage.loadSelected()?.token, "renewed-2")
    }
    func testDisconnectDuringRenewalNeverWritesTheTokenBack() async throws {
        let storage = SessionMemoryStore(), clock = TestClock(), renewals = RequestCounter()
        hub(renewals: renewals)
        let session = coordinator(storage, now: clock.now)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        clock.advance(hours: 13)
        let started = expectation(description: "renewal request")
        let release = DispatchSemaphore(value: 0)
        SessionStub.set { _ in
            started.fulfill()
            guard release.wait(timeout: .now() + 5) == .success else { throw URLError(.timedOut) }
            return (200, #"{"token":"late-token","record":{"id":"account-a"}}"#)
        }
        session.handleSuccessfulFetch()
        let renewal = session.renewal
        await fulfillment(of: [started], timeout: 3)
        let leaving = Task { await session.disconnect() }
        while session.client != nil { await Task.yield() }
        release.signal(); await leaving.value; await renewal?.value
        XCTAssertNil(try storage.loadSelected())
        XCTAssertNil(session.client)
        XCTAssertEqual(storage.saves, 1, "Only the sign-in may have saved")
    }
    func testOnlyTheHubRejectingTheTokenEndsASessionDuringRenewal() async throws {
        for status in [403, 404, 500, 401] {
            let storage = SessionMemoryStore(), clock = TestClock(), renewals = RequestCounter()
            hub(renewals: renewals)
            let session = coordinator(storage, now: clock.now)
            await session.signIn(server: server, email: "fixture", password: "synthetic")
            clock.advance(hours: 13)
            hub(renewals: renewals, status: status)
            session.handleSuccessfulFetch(); await session.renewal?.value
            if status == 401 {
                XCTAssertNil(session.client); XCTAssertNil(try storage.loadSelected())
                XCTAssertTrue(session.error?.contains("expired") == true)
            } else {
                XCTAssertNotNil(session.client, "HTTP \(status) must keep the session")
                XCTAssertEqual(try storage.loadSelected()?.token, "signed-in")
                XCTAssertNil(session.error)
            }
        }
    }
    func testRenewalNeverSavesOverWhatAnotherWindowDid() async throws {
        let storage = SessionMemoryStore(), clock = TestClock(), renewals = RequestCounter()
        hub(renewals: renewals)
        let first = coordinator(storage, now: clock.now), second = coordinator(storage, now: clock.now)
        await first.signIn(server: server, email: "fixture", password: "synthetic")
        await second.restore()
        await second.disconnect()
        clock.advance(hours: 13)
        first.handleSuccessfulFetch(); await first.renewal?.value
        XCTAssertNil(try storage.loadSelected(), "A forgotten session must stay forgotten")

        let other = try SessionCredential(identity: SessionIdentity(server: server, accountID: "account-b"), token: "other-token")
        try storage.save(other)
        clock.advance(hours: 13)
        first.handleSuccessfulFetch(); await first.renewal?.value
        XCTAssertEqual(try storage.loadSelected()?.token, "other-token")
    }
    func testRejectedTokenContinuesWithTheOneAnotherWindowRenewed() async throws {
        success(); let storage = SessionMemoryStore(); let session = coordinator(storage)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        let identity = try XCTUnwrap(session.identity)
        try storage.save(SessionCredential(identity: identity, token: "renewed-elsewhere"))
        SessionStub.set { request in
            request.value(forHTTPHeaderField: "Authorization") == "renewed-elsewhere"
                ? (200, #"{"token":"renewed-here","record":{"id":"account-a"}}"#) : (401, "{}")
        }
        do { try await session.client?.validateSession(); XCTFail("Expected a rejected token") } catch {}
        let revision = session.revision
        await session.handleAuthenticationFailure()
        XCTAssertNotNil(session.client); XCTAssertNil(session.error)
        XCTAssertGreaterThan(session.revision, revision)
        XCTAssertEqual(try storage.loadSelected()?.token, "renewed-here")

        try storage.save(SessionCredential(identity: identity, token: "also-expired"))
        SessionStub.set { _ in (401, "{}") }
        do { try await session.client?.validateSession(); XCTFail("Expected a rejected token") } catch {}
        await session.handleAuthenticationFailure()
        XCTAssertNil(session.client); XCTAssertNil(session.identity)
        XCTAssertNil(try storage.loadSelected())
        XCTAssertTrue(session.error?.contains("expired") == true)
    }
    func testRenewalForAnotherAccountIsNotAccepted() async throws {
        success(); let storage = SessionMemoryStore(); let session = coordinator(storage)
        await session.signIn(server: server, email: "fixture", password: "synthetic")
        SessionStub.set { _ in (200, #"{"token":"someone-else","record":{"id":"account-b"}}"#) }
        do { try await session.client?.validateSession(); XCTFail("Expected a mismatched account") }
        catch { XCTAssertEqual(error as? DashboardError, .invalidResponse) }
        let token = await session.client?.credential?.token
        XCTAssertEqual(token, "synthetic-token")
    }
    func testLegacyPrivateIdentityPreservesSelectionAndRejectsDNSPolicyForgery() async throws {
        let json = #"{"origin":"http://100.64.0.10:8090","accountID":"fixture","transportPolicy":"developerPrivateIPv4","version":1,"collection":"users"}"#
        let legacy = try JSONDecoder().decode(SessionIdentity.self, from: Data(json.utf8))
        XCTAssertEqual(legacy.transportPolicy, "developerPrivateIPv4")
        success()
        let storage = SessionMemoryStore()
        let saved = try SessionCredential(identity: legacy, token: "synthetic-token")
        try storage.save(saved)
        let restored = coordinator(storage)
        await restored.restore()
        XCTAssertEqual(restored.identity, legacy)
        XCTAssertNotNil(restored.client)
        SessionStub.set { _ in (401, "{}") }
        do { try await restored.client?.validateSession(); XCTFail("Expected revoked legacy session") } catch {}
        await restored.handleAuthenticationFailure()
        XCTAssertNil(restored.client)
        XCTAssertNil(try storage.loadSelected(), "Revocation must delete the original legacy selection")

        XCTAssertEqual(try JSONDecoder().decode(SessionIdentity.self, from: JSONEncoder().encode(legacy)), legacy)
        let forged = json.replacingOccurrences(of: "100.64.0.10", with: "example.invalid")
        XCTAssertThrowsError(try JSONDecoder().decode(SessionIdentity.self, from: Data(forged.utf8)))
    }
    func testPrivateOriginRelaunchNeedsNoLaunchArgumentAndIdentityRejectsTampering() async throws {
        for origin in ["http://hub.example.ts.net:8090/", "http://100.64.0.10:8090/"] {
            success(); let storage = SessionMemoryStore(); let session = coordinator(storage)
            let supplied = try ServerAddress(origin)
            await session.signIn(server: supplied, email: "fixture", password: "synthetic")
            XCTAssertNotNil(session.client)
            let relaunched = coordinator(storage); await relaunched.restore()
            XCTAssertEqual(relaunched.identity?.origin, supplied.url)
            XCTAssertEqual(relaunched.identity?.transportPolicy, "http")
            XCTAssertNotNil(relaunched.client)
        }
        let identity = try SessionIdentity(server: ServerAddress("https://EXAMPLE.invalid:443/"), accountID: "a")
        XCTAssertEqual(identity.origin.absoluteString, "https://example.invalid")
        let data = try JSONEncoder().encode(identity)
        XCTAssertEqual(try JSONDecoder().decode(SessionIdentity.self, from: data), identity)
        let tampered = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "https", with: "developerPrivateIPv4")
        XCTAssertThrowsError(try JSONDecoder().decode(SessionIdentity.self, from: Data(tampered.utf8)))
        let credential = try SessionCredential(identity: identity, token: "synthetic-secret")
        XCTAssertFalse(String(reflecting: credential).contains("synthetic-secret"))
        XCTAssertThrowsError(try SessionCredential(identity: identity, token: "bad\nheader"))
    }
}
