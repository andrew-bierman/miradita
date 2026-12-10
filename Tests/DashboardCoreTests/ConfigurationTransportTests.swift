import XCTest
import Foundation
@testable import DashboardCore

private final class ConfigStub: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var headers: [String: String] = [:]
    nonisolated(unsafe) static var started: XCTestExpectation?
    nonisolated(unsafe) static var suspend = false
    nonisolated(unsafe) static var networkError: URLError?
    static func set(status: Int = 200, body: Data = Data(), headers: [String: String] = [:], started: XCTestExpectation? = nil, suspend: Bool = false, networkError: URLError? = nil) {
        lock.lock(); defer { lock.unlock() }
        self.status = status; self.body = body; self.headers = headers; self.started = started; self.suspend = suspend; self.networkError = networkError
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        let status = Self.status, body = Self.body, headers = Self.headers, started = Self.started, suspend = Self.suspend
        let networkError = Self.networkError
        Self.lock.unlock()
        if let networkError { client?.urlProtocol(self, didFailWithError: networkError); return }
        started?.fulfill()
        if suspend { return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class ConfigurationTransportTests: XCTestCase, @unchecked Sendable {
    @MainActor private func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ConfigStub.self]
        return ConfigurationStore.downloadSession(configuration: configuration)
    }
    @MainActor private func store() -> ConfigurationStore {
        ConfigurationStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }
    @MainActor func testSuccessfulDownloadCanonicalizesWithoutSecrets() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(store.apply(try DashboardConfiguration.standard.encoded()))
        let saved = defaults.data(forKey: ConfigurationStore.storageKey)
        ConfigStub.set(body: Data(#"{"version":1,"title":"Downloaded","columns":1,"cards":[],"token":"never retain"}"#.utf8))
        let candidate = await store.load(from: "https://fixture.invalid/config", session: session())
        XCTAssertEqual(store.configuration, .standard)
        let preview = try XCTUnwrap(candidate)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), saved)
        XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).configuration, .standard)
        XCTAssertEqual(preview.title, "Downloaded")
        XCTAssertTrue(store.apply(try preview.encoded()))
        XCTAssertEqual(store.configuration.title, "Downloaded")
        XCTAssertFalse(store.loading)
        XCTAssertNil(store.error)
        XCTAssertFalse(String(data: try store.configuration.encoded(), encoding: .utf8)!.contains("token"))
    }
    @MainActor func testStatusAndInvalidPayloadPreserveLastGood() async throws {
        let store = store()
        XCTAssertTrue(store.apply(try DashboardConfiguration.showcase.encoded()))
        for status in [302, 401, 403, 500, 200] {
            ConfigStub.set(status: status, body: Data("sensitive upstream error".utf8))
            await store.load(from: "https://fixture.invalid/config", session: session())
            XCTAssertEqual(store.configuration, .showcase)
            XCTAssertNotNil(store.error)
            XCTAssertFalse(store.error!.contains("sensitive"))
            XCTAssertFalse(store.loading)
        }
    }
    @MainActor func testDeclaredAndStreamedSizeLimitsPreserveLastGood() async {
        let store = store()
        for declared in [true, false] {
            ConfigStub.set(body: declared ? Data() : Data(repeating: 32, count: 262_145), headers: declared ? ["Content-Length":"262145"] : [:])
            await store.load(from: "https://fixture.invalid/config", session: session())
            XCTAssertEqual(store.error, ConfigurationError.tooLarge.localizedDescription)
            XCTAssertEqual(store.configuration, .standard)
            XCTAssertFalse(store.loading)
        }
    }
    @MainActor func testCancellationPreservesBoardAndAllowsReconnect() async throws {
        let store = store()
        let started = expectation(description: "request started")
        ConfigStub.set(started: started, suspend: true)
        let session = session()
        let task = Task { await store.load(from: "https://fixture.invalid/config", session: session) }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        _ = await task.value
        XCTAssertEqual(store.configuration, .standard)
        XCTAssertNil(store.error)
        XCTAssertFalse(store.loading)
        ConfigStub.set(body: try DashboardConfiguration.showcase.encoded())
        let candidate = await store.load(from: "https://fixture.invalid/config", session: self.session())
        XCTAssertEqual(store.configuration, .standard)
        XCTAssertTrue(store.apply(try XCTUnwrap(candidate).encoded()))
        XCTAssertEqual(store.configuration, .showcase)
    }
    @MainActor func testOverlappingDownloadDoesNotReplaceInFlightBoardOrErrorState() async throws {
        let store = store()
        XCTAssertTrue(store.apply(try DashboardConfiguration.showcase.encoded()))
        let started = expectation(description: "first request suspended")
        ConfigStub.set(started: started, suspend: true)
        let firstSession = session()
        let first = Task { await store.load(from: "https://fixture.invalid/first", session: firstSession) }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertTrue(store.loading)
        // An invalid second URL must be ignored while a valid request owns the state.
        await store.load(from: "http://fixture.invalid/second", session: session())
        XCTAssertTrue(store.loading)
        XCTAssertNil(store.error)
        XCTAssertEqual(store.configuration, .showcase)
        first.cancel()
        _ = await first.value
        XCTAssertFalse(store.loading)
        XCTAssertNil(store.error)
        XCTAssertEqual(store.configuration, .showcase)
    }
    @MainActor func testNetworkFailureIsRedactedAndKeepsSavedBoard() async throws {
        let store = store()
        XCTAssertTrue(store.apply(try DashboardConfiguration.showcase.encoded()))
        ConfigStub.set(networkError: URLError(.cannotFindHost, userInfo: [NSLocalizedDescriptionKey: "private network detail"]))
        await store.load(from: "https://fixture.invalid/config", session: session())
        XCTAssertEqual(store.error, ConfigurationError.download.localizedDescription)
        XCTAssertFalse(store.error?.contains("private") ?? true)
        XCTAssertFalse(store.loading)
        XCTAssertEqual(store.configuration, .showcase)
    }
    @MainActor func testProductionSessionAndRedirectPolicy() {
        let session = ConfigurationStore.downloadSession()
        defer { session.invalidateAndCancel() }
        XCTAssertNil(session.configuration.urlCache)
        XCTAssertNil(session.configuration.httpCookieStorage)
        XCTAssertNil(session.configuration.urlCredentialStorage)
        XCTAssertFalse(session.configuration.httpShouldSetCookies)
        let request = URLRequest(url: URL(string: "https://fixture.invalid/redirect")!)
        let task = session.dataTask(with: request)
        let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location":"https://other.invalid"])!
        let checked = expectation(description: "redirect denied")
        ConfigDownloadDelegate().urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: request) { next in
            XCTAssertNil(next); checked.fulfill()
        }
        wait(for: [checked], timeout: 1)
    }
    @MainActor func testServerTrustUsesSystemValidationWithoutSupplyingCredentials() {
        let session = ConfigurationStore.downloadSession()
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: URL(string: "https://fixture.invalid")!)
        let space = URLProtectionSpace(host: "fixture.invalid", port: 443, protocol: "https", realm: nil, authenticationMethod: NSURLAuthenticationMethodServerTrust)
        let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0, failureResponse: nil, error: nil, sender: ChallengeSender())
        let checked = expectation(description: "system trust handling")
        ConfigDownloadDelegate().urlSession(session, task: task, didReceive: challenge) { disposition, credential in
            XCTAssertEqual(disposition, .performDefaultHandling)
            XCTAssertNil(credential, "Never override certificate validation with an accepted trust credential")
            checked.fulfill()
        }
        wait(for: [checked], timeout: 1)
    }
    @MainActor func testHTTPAuthenticationChallengeIsCancelled() {
        let session = ConfigurationStore.downloadSession()
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: URL(string: "https://fixture.invalid")!)
        let space = URLProtectionSpace(host: "fixture.invalid", port: 443, protocol: "https", realm: "private", authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0, failureResponse: nil, error: nil, sender: ChallengeSender())
        let checked = expectation(description: "authentication denied")
        ConfigDownloadDelegate().urlSession(session, task: task, didReceive: challenge) { disposition, credential in
            XCTAssertEqual(disposition, .cancelAuthenticationChallenge)
            XCTAssertNil(credential); checked.fulfill()
        }
        wait(for: [checked], timeout: 1)
    }
}
private final class ChallengeSender: NSObject, URLAuthenticationChallengeSender {
    func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
    func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
    func cancel(_ challenge: URLAuthenticationChallenge) {}
}
