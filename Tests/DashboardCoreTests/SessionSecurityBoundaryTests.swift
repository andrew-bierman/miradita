import Foundation
import XCTest
@testable import DashboardCore

private struct BoundaryRequest: Sendable {
    let method: String
    let path: String
    let authorization: String?
}

private final class BoundaryRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [BoundaryRequest] = []

    func record(_ request: URLRequest) {
        let entry = BoundaryRequest(
            method: request.httpMethod ?? "",
            path: request.url?.path ?? "",
            authorization: request.value(forHTTPHeaderField: "Authorization")
        )
        lock.withLock { recorded.append(entry) }
    }

    var entries: [BoundaryRequest] { lock.withLock { recorded } }
    var count: Int { lock.withLock { recorded.count } }
}

private final class BoundaryCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.withLock {
            let current = value
            value += 1
            return current
        }
    }
}

private final class BoundaryKeychainFake: SessionKeychainAccess, @unchecked Sendable {
    struct Key: Hashable {
        let service: String
        let account: String
        let synchronizable: Bool
    }

    private let lock = NSLock()
    private var values: [Key: Data] = [:]
    private var recordedQueries: [[String: Any]] = []
    private var recordedWrites: [[String: Any]] = []

    var queries: [[String: Any]] { lock.withLock { recordedQueries } }
    var writes: [[String: Any]] { lock.withLock { recordedWrites } }
    var itemCount: Int { lock.withLock { values.count } }
    var accounts: [String] { lock.withLock { Array(Set(values.keys.map(\.account))) } }

    func anyStoredValueContains(_ text: String) -> Bool {
        lock.withLock {
            values.values.contains { String(decoding: $0, as: UTF8.self).contains(text) }
        }
    }

    private func parse(_ query: [String: Any]) -> (service: String, account: String?, synchronizable: Bool)? {
        guard let service = query[kSecAttrService as String] as? String else { return nil }
        return (
            service,
            query[kSecAttrAccount as String] as? String,
            query[kSecAttrSynchronizable as String] as? Bool ?? false
        )
    }

    func copy(_ query: [String: Any]) -> (OSStatus, CFTypeRef?) {
        lock.lock(); defer { lock.unlock() }
        recordedQueries.append(query)
        guard let parsed = parse(query), let account = parsed.account else { return (errSecItemNotFound, nil) }
        let key = Key(service: parsed.service, account: account, synchronizable: parsed.synchronizable)
        guard let value = values[key] else { return (errSecItemNotFound, nil) }
        return (errSecSuccess, value as CFData)
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        recordedQueries.append(attributes)
        recordedWrites.append(attributes)
        guard let parsed = parse(attributes), let account = parsed.account else { return errSecParam }
        let key = Key(service: parsed.service, account: account, synchronizable: parsed.synchronizable)
        guard values[key] == nil else { return errSecDuplicateItem }
        values[key] = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        recordedQueries.append(query)
        recordedWrites.append(attributes)
        guard let parsed = parse(query), let account = parsed.account else { return errSecParam }
        let key = Key(service: parsed.service, account: account, synchronizable: parsed.synchronizable)
        guard values[key] != nil else { return errSecItemNotFound }
        values[key] = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        recordedQueries.append(query)
        guard let parsed = parse(query) else { return errSecParam }
        if let account = parsed.account {
            let key = Key(service: parsed.service, account: account, synchronizable: parsed.synchronizable)
            return values.removeValue(forKey: key) == nil ? errSecItemNotFound : errSecSuccess
        }
        let matching = values.keys.filter { $0.service == parsed.service && $0.synchronizable == parsed.synchronizable }
        guard !matching.isEmpty else { return errSecItemNotFound }
        for key in matching { values.removeValue(forKey: key) }
        return errSecSuccess
    }
}

private final class BoundaryHTTPStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var response: @Sendable (URLRequest) throws -> (Int, String) = { _ in (200, "") }

    static func set(_ body: @escaping @Sendable (URLRequest) throws -> (Int, String)) {
        lock.withLock { response = body }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let handler = Self.lock.withLock { Self.response }
        do {
            let (status, body) = try handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func makeBoundaryClient(server: ServerAddress) -> BeszelClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [BoundaryHTTPStub.self]
    return BeszelClient(session: URLSession(configuration: configuration), server: server)
}

private func persistedText(_ defaults: UserDefaults) -> String {
    func render(_ value: Any) -> String {
        if let data = value as? Data { return String(decoding: data, as: UTF8.self) }
        if let string = value as? String { return string }
        if let dictionary = value as? [String: Any] {
            return dictionary.map { $0.key + "\n" + render($0.value) }.joined(separator: "\n")
        }
        if let array = value as? [Any] { return array.map(render).joined(separator: "\n") }
        return String(describing: value)
    }
    return defaults.dictionaryRepresentation().map { $0.key + "\n" + render($0.value) }.joined(separator: "\n")
}

final class SessionSecurityBoundaryTests: XCTestCase {
    private func assertDeviceLocalKeychainPolicy(
        queries: [[String: Any]],
        writes: [[String: Any]],
        service: String,
        sensitiveValues: [String] = [],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(queries.isEmpty, "Keychain operations must be exercised", file: file, line: line)
        for query in queries {
            XCTAssertEqual(query[kSecAttrService as String] as? String, service, file: file, line: line)
            XCTAssertEqual(query[kSecAttrSynchronizable as String] as? Bool, false, file: file, line: line)
            XCTAssertNil(query[kSecAttrAccessGroup as String], file: file, line: line)
            #if os(macOS)
            XCTAssertEqual(query[kSecUseDataProtectionKeychain as String] as? Bool, true, file: file, line: line)
            #endif
            if let account = query[kSecAttrAccount as String] as? String {
                for secret in sensitiveValues {
                    XCTAssertFalse(account.contains(secret), file: file, line: line)
                }
            }
        }
        for write in writes {
            XCTAssertEqual(
                write[kSecAttrAccessible as String] as? String,
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String,
                file: file,
                line: line
            )
        }
    }

    private func assertNoSensitiveValues(
        in error: Error,
        secrets: [String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let text = [
            error.localizedDescription,
            String(describing: error),
            String(reflecting: error),
        ].joined(separator: "\n")
        for secret in secrets {
            XCTAssertFalse(text.contains(secret), "Error text must not echo sensitive values", file: file, line: line)
        }
    }

    @MainActor
    func testNormalSignInRestoreForgetAndReLoginUseDeviceLocalKeychain() async throws {
        let identifier = UUID().uuidString
        let server = try ServerAddress("https://session-\(identifier).invalid")
        let sessionService = "boundary-session-\(identifier)"
        let email = "fixture-\(identifier)@example.invalid"
        let password = "synthetic-password-\(identifier)"
        let tokenV1 = "synthetic-session-v1-\(identifier)"
        let tokenV2 = "synthetic-session-v2-\(identifier)"
        let keychain = BoundaryKeychainFake()
        let requestLog = BoundaryRequestLog()
        let loginCounter = BoundaryCounter()

        BoundaryHTTPStub.set { request in
            requestLog.record(request)
            let path = request.url?.path ?? ""
            if path.hasSuffix("/auth-with-password") {
                let token = loginCounter.next() == 0 ? tokenV1 : tokenV2
                return (200, #"{"token":"\#(token)","record":{"id":"account-boundary"}}"#)
            }
            if path.hasSuffix("/auth-refresh") {
                let token = request.value(forHTTPHeaderField: "Authorization") ?? ""
                return (200, #"{"token":"\#(token)","record":{"id":"account-boundary"}}"#)
            }
            return (200, #"{"items":[],"totalPages":0}"#)
        }

        let store = KeychainSessionTokenStore(service: sessionService, access: keychain)
        let first = BeszelSessionCoordinator(
            store: store,
            clientFactory: { makeBoundaryClient(server: $0) }
        )
        await first.signIn(server: server, email: email, password: password, remember: true)
        XCTAssertNil(first.error)
        XCTAssertEqual(first.identity?.accountID, "account-boundary")
        XCTAssertNotNil(first.client)

        let saved = try XCTUnwrap(store.loadSelected())
        XCTAssertEqual(saved.token, tokenV1)
        XCTAssertEqual(saved.identity.origin, server.url)
        XCTAssertTrue(keychain.anyStoredValueContains(tokenV1))
        XCTAssertFalse(keychain.anyStoredValueContains(password))
        assertDeviceLocalKeychainPolicy(
            queries: keychain.queries,
            writes: keychain.writes,
            service: sessionService,
            sensitiveValues: [password, tokenV1, tokenV2]
        )
        let credentialDescriptions = [
            String(describing: saved),
            String(reflecting: saved),
            String(reflecting: Mirror(reflecting: saved)),
        ]
        for description in credentialDescriptions {
            XCTAssertFalse(description.contains(tokenV1))
            XCTAssertFalse(description.contains(password))
        }

        let relaunched = BeszelSessionCoordinator(
            store: KeychainSessionTokenStore(service: sessionService, access: keychain),
            clientFactory: { makeBoundaryClient(server: $0) }
        )
        await relaunched.restore()
        XCTAssertNil(relaunched.error)
        XCTAssertEqual(relaunched.identity, saved.identity)
        XCTAssertNotNil(relaunched.client)
        let restoredRefresh = try XCTUnwrap(requestLog.entries.last { $0.path.hasSuffix("/auth-refresh") })
        XCTAssertEqual(restoredRefresh.authorization, tokenV1)

        await relaunched.disconnect()
        XCTAssertNil(relaunched.client)
        XCTAssertNil(relaunched.identity)
        XCTAssertNil(try store.loadSelected())
        XCTAssertEqual(keychain.itemCount, 0)
        let requestsAfterForget = requestLog.count

        let afterForgetStore = KeychainSessionTokenStore(service: sessionService, access: keychain)
        let afterForget = BeszelSessionCoordinator(
            store: afterForgetStore,
            clientFactory: { makeBoundaryClient(server: $0) }
        )
        await afterForget.restore()
        XCTAssertNil(afterForget.client)
        XCTAssertNil(afterForget.identity)
        XCTAssertNil(afterForget.error)
        XCTAssertEqual(requestLog.count, requestsAfterForget, "Restoring after explicit forget must not contact a server")

        await afterForget.signIn(server: server, email: email, password: password, remember: true)
        XCTAssertNil(afterForget.error)
        let relogged = try XCTUnwrap(afterForgetStore.loadSelected())
        XCTAssertEqual(relogged.token, tokenV2)
        XCTAssertNotEqual(relogged.token, tokenV1)
        XCTAssertFalse(keychain.anyStoredValueContains(password))
        assertDeviceLocalKeychainPolicy(
            queries: keychain.queries,
            writes: keychain.writes,
            service: sessionService,
            sensitiveValues: [password, tokenV1, tokenV2]
        )

        let reloginRestored = BeszelSessionCoordinator(
            store: KeychainSessionTokenStore(service: sessionService, access: keychain),
            clientFactory: { makeBoundaryClient(server: $0) }
        )
        await reloginRestored.restore()
        XCTAssertNil(reloginRestored.error)
        XCTAssertEqual(reloginRestored.identity, relogged.identity)
        XCTAssertNotNil(reloginRestored.client)
        let reloginRefresh = try XCTUnwrap(requestLog.entries.last { $0.path.hasSuffix("/auth-refresh") })
        XCTAssertEqual(reloginRefresh.authorization, tokenV2)
    }

    func testSourceCredentialsAreIsolatedAcrossServersAndForgetOnlyOneReference() async throws {
        let identifier = UUID().uuidString
        let serviceName = "boundary-source-\(identifier)"
        let keychain = BoundaryKeychainFake()
        let store = KeychainSourceCredentialStore(service: serviceName, access: keychain)
        let alphaOrigin = try XCTUnwrap(URL(string: "https://alpha-\(identifier).invalid"))
        let betaOrigin = try XCTUnwrap(URL(string: "https://beta-\(identifier).invalid"))
        let gammaOrigin = try XCTUnwrap(URL(string: "https://gamma-\(identifier).invalid"))
        let alpha = try SourceAuthorizationReference(origin: alphaOrigin, method: .basic)
        let beta = try SourceAuthorizationReference(origin: betaOrigin, method: .bearer)
        let alphaSecret = "synthetic-alpha-secret-\(identifier)"
        let betaSecret = "synthetic-beta-secret-\(identifier)"
        let alphaCredential = try SourceCredential(method: .basic, username: "alpha-user", secret: alphaSecret)
        let betaCredential = try SourceCredential(method: .bearer, secret: betaSecret)

        let authorization = SourceAuthorizationService(store: store)
        try await authorization.save(alphaCredential, for: alpha, remember: true)
        try await authorization.save(betaCredential, for: beta, remember: true)
        XCTAssertEqual(Set(keychain.accounts), Set([alpha.id.uuidString, beta.id.uuidString]))
        XCTAssertTrue(keychain.anyStoredValueContains(alphaSecret))
        XCTAssertTrue(keychain.anyStoredValueContains(betaSecret))
        assertDeviceLocalKeychainPolicy(
            queries: keychain.queries,
            writes: keychain.writes,
            service: serviceName,
            sensitiveValues: [alphaSecret, betaSecret]
        )

        let alphaEndpoint = try XCTUnwrap(URL(string: "https://alpha-\(identifier).invalid/api/stats"))
        let betaEndpoint = try XCTUnwrap(URL(string: "https://beta-\(identifier).invalid/api/stats"))
        let restored = SourceAuthorizationService(store: store)
        let alphaHeader = try await restored.header(for: alphaEndpoint, reference: alpha)
        let betaHeader = try await restored.header(for: betaEndpoint, reference: beta)
        XCTAssertEqual(alphaHeader, alphaCredential.header)
        XCTAssertEqual(betaHeader, betaCredential.header)
        XCTAssertNotEqual(alphaHeader, betaHeader)

        do {
            _ = try await restored.header(for: betaEndpoint, reference: alpha)
            XCTFail("Alpha credentials must not be sent to beta origin")
        } catch let error as SourceAuthorizationError {
            XCTAssertEqual(error, .originMismatch)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let forged = try SourceAuthorizationReference(id: alpha.id, origin: gammaOrigin, method: .basic)
        XCTAssertThrowsError(try store.load(forged)) { error in
            XCTAssertEqual(error as? SourceAuthorizationError, .secureStorage)
        }
        XCTAssertEqual(try store.load(beta)?.header, betaCredential.header)

        try await restored.forget(alpha)
        let alphaState = try await restored.state(alpha)
        let betaState = try await restored.state(beta)
        XCTAssertEqual(alphaState, .missing)
        XCTAssertEqual(betaState, .remembered)
        XCTAssertNil(try store.load(alpha))
        XCTAssertFalse(keychain.anyStoredValueContains(alphaSecret))
        XCTAssertTrue(keychain.anyStoredValueContains(betaSecret))
        XCTAssertEqual(Set(keychain.accounts), Set([beta.id.uuidString]))

        let betaAfterForget = SourceAuthorizationService(store: store)
        let survivingBetaHeader = try await betaAfterForget.header(for: betaEndpoint, reference: beta)
        XCTAssertEqual(survivingBetaHeader, betaCredential.header)
        do {
            _ = try await betaAfterForget.header(for: alphaEndpoint, reference: alpha)
            XCTFail("Forgotten credentials must not remain available")
        } catch let error as SourceAuthorizationError {
            XCTAssertEqual(error, .credentialsRequired)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testAuthenticationFailuresAndErrorDescriptionsNeverEchoSyntheticSecrets() async throws {
        let identifier = UUID().uuidString
        let server = try ServerAddress("https://failure-\(identifier).invalid")
        let password = "synthetic-error-password-\(identifier)"
        let token = "synthetic-error-token-\(identifier)"
        let sourceSecret = "synthetic-error-source-\(identifier)"
        let secrets = [password, token, sourceSecret]
        let keychain = BoundaryKeychainFake()
        let store = KeychainSessionTokenStore(service: "boundary-error-\(identifier)", access: keychain)
        let session = BeszelSessionCoordinator(
            store: store,
            clientFactory: { makeBoundaryClient(server: $0) }
        )

        BoundaryHTTPStub.set { _ in (400, #"{"message":"\#(password)"}"#) }
        await session.signIn(server: server, email: "fixture", password: password, remember: true)
        let rejectedSignIn = try XCTUnwrap(session.error)
        XCTAssertFalse(rejectedSignIn.contains(password))
        XCTAssertFalse(rejectedSignIn.contains(token))
        XCTAssertNil(session.client)
        XCTAssertEqual(keychain.itemCount, 0)

        BoundaryHTTPStub.set { _ in
            throw URLError(.networkConnectionLost, userInfo: [NSLocalizedDescriptionKey: "private-message \(password)"])
        }
        await session.signIn(server: server, email: "fixture", password: password, remember: true)
        let transportFailure = try XCTUnwrap(session.error)
        XCTAssertFalse(transportFailure.contains(password))
        XCTAssertFalse(transportFailure.contains(token))
        XCTAssertEqual(keychain.itemCount, 0)

        let errors: [Error] = [
            DashboardError.authentication,
            DashboardError.unavailable,
            DashboardError.invalidResponse,
            DashboardError.unsafeURL,
            DashboardError.http(401),
            DashboardError.transport(URLError.appTransportSecurityRequiresSecureConnection.rawValue),
            KeychainSessionStoreError.unavailable,
            KeychainSessionStoreError.accessDenied,
            KeychainSessionStoreError.invalidData,
            KeychainSessionStoreError.unexpectedStatus(errSecParam),
            SourceAuthorizationError.invalidOrigin,
            SourceAuthorizationError.invalidCredential,
            SourceAuthorizationError.originMismatch,
            SourceAuthorizationError.credentialsRequired,
            SourceAuthorizationError.credentialsRejected,
            SourceAuthorizationError.secureStorage,
            SourceAuthorizationError.configurationChanged,
            ConfigurationError.invalid,
            ConfigurationError.tooLarge,
            ConfigurationError.download,
            ConfigurationError.featureUnavailable("Unavailable in this build."),
        ]
        for error in errors {
            assertNoSensitiveValues(in: error, secrets: secrets)
        }

        let leakedAddress = "https://user:\(password)@example.invalid"
        var capturedError: Error?
        XCTAssertThrowsError(try ServerAddress(leakedAddress)) { capturedError = $0 }
        let addressError = try XCTUnwrap(capturedError)
        XCTAssertEqual(addressError as? DashboardError, .unsafeURL)
        assertNoSensitiveValues(in: addressError, secrets: secrets)

        let leakedOrigin = try XCTUnwrap(URL(string: leakedAddress))
        capturedError = nil
        XCTAssertThrowsError(try SourceAuthorizationReference(origin: leakedOrigin, method: .bearer)) { capturedError = $0 }
        let originError = try XCTUnwrap(capturedError)
        XCTAssertEqual(originError as? SourceAuthorizationError, .invalidOrigin)
        assertNoSensitiveValues(in: originError, secrets: secrets)

        let leakedSource = OperationalSource(
            id: "leaked",
            title: "Leaked",
            presentation: .statistics,
            endpoint: leakedOrigin,
            fields: [.init(key: "count", label: "Count", kind: .count)]
        )
        let leakedDeployment = try JSONEncoder().encode(DeploymentConfiguration(sources: [leakedSource]))
        capturedError = nil
        XCTAssertThrowsError(try DeploymentConfiguration.decode(leakedDeployment)) { capturedError = $0 }
        let deploymentError = try XCTUnwrap(capturedError)
        XCTAssertTrue(deploymentError is ConfigurationError)
        assertNoSensitiveValues(in: deploymentError, secrets: secrets)

        let credential = try SourceCredential(method: .bearer, secret: sourceSecret)
        let credentialDescriptions = [
            String(describing: credential),
            String(reflecting: credential),
            String(reflecting: Mirror(reflecting: credential)),
        ]
        for description in credentialDescriptions {
            XCTAssertFalse(description.contains(sourceSecret))
        }
    }

    @MainActor
    func testPersonalConfigurationSurvivesSignInRestoreSignOutAndSourceForget() async throws {
        let identifier = UUID().uuidString
        let suite = "boundary-personal-\(identifier)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("keep-me", forKey: "unrelated-boundary-setting")

        let personalBoard = DashboardConfiguration(
            title: "Personal board \(identifier)",
            columns: 3,
            cards: [
                .init(id: "personal-hosts", type: "hosts", title: "My computers", binding: .init(source: "beszel")),
                .init(id: "personal-stats", type: "statistics", title: "My source", binding: .init(source: "personal-source")),
            ],
            visualDensity: .comfortable
        )
        let configurationStore = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        XCTAssertTrue(configurationStore.apply(try personalBoard.encoded()))
        let savedConfigurationData = defaults.data(forKey: ConfigurationStore.storageKey)
        let savedCollectionData = defaults.data(forKey: ConfigurationStore.collectionStorageKey)
        let savedLayouts = configurationStore.layouts
        let savedActiveLayoutID = configurationStore.activeLayoutID

        let sourceOrigin = try XCTUnwrap(URL(string: "https://personal-\(identifier).invalid"))
        let sourceEndpoint = try XCTUnwrap(URL(string: "https://personal-\(identifier).invalid/api/stats"))
        let authReference = try SourceAuthorizationReference(origin: sourceOrigin, method: .bearer)
        let source = OperationalSource(
            id: "personal-source",
            title: "Personal source",
            presentation: .statistics,
            endpoint: sourceEndpoint,
            fields: [.init(key: "count", label: "Count", kind: .count)],
            authorization: authReference
        )
        let deploymentConfiguration = try DeploymentConfiguration(sources: [source]).validated()
        let deploymentStore = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deploymentStore.apply(try deploymentConfiguration.encoded()))
        let savedDeployment = deploymentStore.configuration
        let savedDeploymentData = defaults.data(forKey: DeploymentStore.storageKey)

        let password = "synthetic-personal-password-\(identifier)"
        let token = "synthetic-personal-token-\(identifier)"
        let sourceSecret = "synthetic-personal-source-\(identifier)"
        let keychain = BoundaryKeychainFake()
        let sessionService = "boundary-personal-session-\(identifier)"
        let sourceService = "boundary-personal-source-\(identifier)"
        let sessionStore = KeychainSessionTokenStore(service: sessionService, access: keychain)
        let sourceStore = KeychainSourceCredentialStore(service: sourceService, access: keychain)
        let server = try ServerAddress("https://session-\(identifier).invalid")
        let requestLog = BoundaryRequestLog()

        BoundaryHTTPStub.set { request in
            requestLog.record(request)
            if (request.url?.path ?? "").hasSuffix("/auth-with-password") {
                return (200, #"{"token":"\#(token)","record":{"id":"account-personal"}}"#)
            }
            return (200, #"{"token":"\#(token)","record":{"id":"account-personal"}}"#)
        }

        let session = BeszelSessionCoordinator(
            store: sessionStore,
            clientFactory: { makeBoundaryClient(server: $0) }
        )
        await session.signIn(server: server, email: "fixture@example.invalid", password: password, remember: true)
        XCTAssertNil(session.error)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfigurationData)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollectionData)
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), savedDeploymentData)

        let restoredSession = BeszelSessionCoordinator(
            store: KeychainSessionTokenStore(service: sessionService, access: keychain),
            clientFactory: { makeBoundaryClient(server: $0) }
        )
        await restoredSession.restore()
        XCTAssertNil(restoredSession.error)
        XCTAssertNotNil(restoredSession.client)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfigurationData)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollectionData)
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), savedDeploymentData)

        await restoredSession.disconnect()
        XCTAssertNil(restoredSession.client)
        XCTAssertNil(try sessionStore.loadSelected())

        let connection = SourceConnectionCoordinator(store: sourceStore)
        let credential = try SourceCredential(method: .bearer, secret: sourceSecret)
        let savedCredential = await connection.save(credential, for: authReference, remember: true)
        XCTAssertTrue(savedCredential)
        let forgotCredential = await connection.forget(authReference)
        XCTAssertTrue(forgotCredential)
        XCTAssertNil(try sourceStore.load(authReference))

        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), savedConfigurationData)
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.collectionStorageKey), savedCollectionData)
        XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), savedDeploymentData)
        let relaunchedConfiguration = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        XCTAssertEqual(relaunchedConfiguration.configuration, personalBoard)
        XCTAssertEqual(relaunchedConfiguration.layouts, savedLayouts)
        XCTAssertEqual(relaunchedConfiguration.activeLayoutID, savedActiveLayoutID)
        let relaunchedDeployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertEqual(relaunchedDeployment.configuration, savedDeployment)
        XCTAssertEqual(defaults.string(forKey: "unrelated-boundary-setting"), "keep-me")

        let persisted = persistedText(defaults)
        for secret in [password, token, sourceSecret] {
            XCTAssertFalse(persisted.contains(secret), "UserDefaults must never contain credentials or tokens")
        }
    }

    @MainActor
    func testPersistedExportedAndSyncedConfigurationNeverContainsSecrets() throws {
        let identifier = UUID().uuidString
        let suite = "boundary-export-\(identifier)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let boardSecret = "synthetic-board-secret-\(identifier)"
        let sourceSecret = "synthetic-source-export-\(identifier)"
        let secrets = [boardSecret, sourceSecret]
        let boardOrigin = try XCTUnwrap(URL(string: "https://ops-\(identifier).invalid"))
        let sourceEndpoint = try XCTUnwrap(URL(string: "https://ops-\(identifier).invalid/api/status"))
        let boardAuthorization = try SourceAuthorizationReference(origin: boardOrigin, method: .bearer)
        let sourceAuthorization = try SourceAuthorizationReference(origin: boardOrigin, method: .basic)
        let boardURL = try XCTUnwrap(URL(string: "https://ops-\(identifier).invalid/board"))
        let source = OperationalSource(
            id: "status",
            title: "Ops Status",
            presentation: .statistics,
            endpoint: sourceEndpoint,
            fields: [.init(key: "pending", label: "Pending", kind: .count)],
            authorization: sourceAuthorization
        )
        let deployment = try DeploymentConfiguration(
            boardURL: boardURL,
            sources: [source],
            boardAuthorization: boardAuthorization
        ).validated()
        let deploymentStore = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deploymentStore.apply(try deployment.encoded()))

        let rawBoardObject: [[String: Any]] = [[
            "name": "Work",
            "services": [],
            "headers": ["Authorization": "Bearer \(boardSecret)"],
            "token": boardSecret,
            "href": "https://user:\(boardSecret)@ops-\(identifier).invalid/path?api_key=\(boardSecret)",
            "nested": ["password": boardSecret],
        ]]
        let rawBoard = try JSONSerialization.data(withJSONObject: rawBoardObject)
        let preview = try OperationalClient.decodeConfiguredBoardPreview(rawBoard, deployment: .empty)
        var personal = preview.configuration
        personal.title = "Personal export \(identifier)"
        personal.columns = 2
        XCTAssertEqual(
            try SourceFieldPath(components: [.index(0), .key("token")]).resolve(in: preview.document),
            .unavailable(.redacted)
        )
        XCTAssertEqual(
            try SourceFieldPath(components: [.index(0), .key("headers")]).resolve(in: preview.document),
            .unavailable(.redacted)
        )
        XCTAssertEqual(
            try SourceFieldPath(components: [.index(0), .key("nested"), .key("password")]).resolve(in: preview.document),
            .unavailable(.redacted)
        )
        let configurationStore = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        XCTAssertTrue(configurationStore.apply(try personal.encoded()))

        let syncPayload = try DashboardSyncPayload(
            originDeviceID: "device-\(identifier)",
            layouts: [NamedDashboardLayout(name: "Personal", configuration: personal)],
            deployment: deployment
        ).encoded()

        let exportedTexts = [
            String(decoding: try deployment.encoded(), as: UTF8.self),
            String(decoding: try personal.encoded(), as: UTF8.self),
            String(decoding: syncPayload, as: UTF8.self),
            persistedText(defaults),
            String(describing: preview.document),
            String(reflecting: preview.document),
            String(describing: preview.report),
            String(reflecting: preview.report),
            String(describing: preview.configuration.importEvidence as Any),
        ]
        for secret in secrets {
            for text in exportedTexts {
                XCTAssertFalse(text.contains(secret), "Persisted or exported configuration must not contain secret material")
            }
        }
        let deploymentText = String(decoding: try deployment.encoded(), as: UTF8.self)
        XCTAssertTrue(deploymentText.contains(boardAuthorization.id.uuidString))
        XCTAssertTrue(deploymentText.contains(sourceAuthorization.id.uuidString))
        XCTAssertFalse(deploymentText.contains(sourceSecret))
    }

    func testAuthorizationReferenceRejectsEmbeddedCredentialsAndEnforcesOriginIsolation() throws {
        XCTAssertThrowsError(try SourceAuthorizationReference(
            origin: URL(string: "https://user:secret@example.invalid")!,
            method: .bearer
        )) { error in
            XCTAssertEqual(error as? SourceAuthorizationError, .invalidOrigin)
        }

        let ref = try SourceAuthorizationReference(
            origin: URL(string: "https://alpha.example.invalid:443/ignored/path")!,
            method: .bearer
        )
        XCTAssertEqual(ref.origin.absoluteString, "https://alpha.example.invalid")
        XCTAssertNoThrow(try ref.validate(endpoint: URL(string: "https://alpha.example.invalid/api/services")!))

        for mismatched in [
            "https://beta.example.invalid/api/services",
            "http://alpha.example.invalid/api/services",
            "https://alpha.example.invalid:8443/api/services",
        ] {
            XCTAssertThrowsError(try ref.validate(endpoint: URL(string: mismatched)!)) { error in
                XCTAssertEqual(error as? SourceAuthorizationError, .originMismatch)
            }
        }
    }

    func testDeploymentPersistenceAndBoardRedactionNeverExposeSecrets() throws {
        let authRef = try SourceAuthorizationReference(
            origin: URL(string: "https://ops.example.invalid")!,
            method: .bearer
        )
        let source = OperationalSource(
            id: "ops-status",
            title: "Ops Status",
            presentation: .statistics,
            endpoint: URL(string: "https://ops.example.invalid/api/status")!,
            fields: [.init(key: "pending", label: "Pending", kind: .count)],
            authorization: authRef
        )
        let deployment = try DeploymentConfiguration(sources: [source]).validated()
        let encoded = String(decoding: try deployment.encoded(), as: UTF8.self)
        XCTAssertFalse(encoded.contains("secret"))
        XCTAssertTrue(encoded.contains(authRef.id.uuidString))

        let rawBoard = Data(#"{"token":"super-secret-token","href":"https://user:pass@ops.example.invalid/path?api_key=leak","safe":"ok"}"#.utf8)
        let redacted = SourceDocument(data: rawBoard).redactedForBoardInspection()
        XCTAssertEqual(try SourceFieldPath(components: [.key("token")]).resolve(in: redacted), .unavailable(.redacted))
        XCTAssertEqual(try SourceFieldPath(components: [.key("href")]).resolve(in: redacted), .unavailable(.redacted))
        XCTAssertEqual(try SourceFieldPath(components: [.key("safe")]).resolve(in: redacted), .value(.string("ok")))
    }

    #if DEBUG
    @MainActor
    func testLaunchArgumentsRejectOrDropCredentialValues() throws {
        let identifier = UUID().uuidString
        let secret = "synthetic-launch-secret-\(identifier)"

        XCTAssertEqual(
            ServerAddress.previewAddress(arguments: ["Miradita", "--private-beszel-origin", "http://127.0.0.1:8090"])?.url.absoluteString,
            "http://127.0.0.1:8090"
        )
        XCTAssertNil(ServerAddress.previewAddress(arguments: [
            "Miradita", "--private-beszel-origin", "http://user:\(secret)@127.0.0.1:8090",
        ]))
        XCTAssertNil(ServerAddress.previewAddress(arguments: [
            "Miradita", "--private-beszel-origin", "http://127.0.0.1:8090",
            "--private-beszel-origin", "http://127.0.0.1:8091",
        ]))

        let rejectedSuite = "boundary-launch-reject-\(identifier)"
        let rejectedDefaults = try XCTUnwrap(UserDefaults(suiteName: rejectedSuite))
        defer { rejectedDefaults.removePersistentDomain(forName: rejectedSuite) }
        let leakedEndpoint = try XCTUnwrap(URL(string: "https://user:\(secret)@launch-\(identifier).invalid/api"))
        let leakedSource = OperationalSource(
            id: "launch-leak",
            title: "Launch leak",
            presentation: .statistics,
            endpoint: leakedEndpoint,
            fields: [.init(key: "count", label: "Count", kind: .count)]
        )
        let invalidDeploymentJSON = String(
            decoding: try JSONEncoder().encode(DeploymentConfiguration(sources: [leakedSource])),
            as: UTF8.self
        )
        let rejectedStore = DeploymentStore(
            defaults: rejectedDefaults,
            arguments: ["Miradita", "--deployment-json", invalidDeploymentJSON]
        )
        XCTAssertTrue(rejectedStore.configuration.sources.isEmpty)
        XCTAssertNotNil(rejectedStore.error)
        XCTAssertFalse(rejectedStore.error?.contains(secret) ?? false)
        XCTAssertNil(rejectedDefaults.data(forKey: DeploymentStore.storageKey))

        let deploymentSuite = "boundary-launch-deployment-\(identifier)"
        let deploymentDefaults = try XCTUnwrap(UserDefaults(suiteName: deploymentSuite))
        defer { deploymentDefaults.removePersistentDomain(forName: deploymentSuite) }
        let launchDeploymentJSON = #"{"version":1,"sources":[],"password":"\#(secret)"}"#
        let acceptedDeployment = DeploymentStore(
            defaults: deploymentDefaults,
            arguments: ["Miradita", "--deployment-json", launchDeploymentJSON]
        )
        XCTAssertNil(acceptedDeployment.error)
        XCTAssertTrue(acceptedDeployment.configuration.sources.isEmpty)
        let persistedDeployment = try XCTUnwrap(deploymentDefaults.data(forKey: DeploymentStore.storageKey))
        XCTAssertFalse(String(decoding: persistedDeployment, as: UTF8.self).contains(secret))
        XCTAssertFalse(persistedText(deploymentDefaults).contains(secret))

        let dashboardSuite = "boundary-launch-dashboard-\(identifier)"
        let dashboardDefaults = try XCTUnwrap(UserDefaults(suiteName: dashboardSuite))
        defer { dashboardDefaults.removePersistentDomain(forName: dashboardSuite) }
        let title = "Launch board \(identifier)"
        let launchDashboardJSON = #"{"version":1,"title":"\#(title)","columns":2,"cards":[],"password":"\#(secret)"}"#
        let acceptedDashboard = ConfigurationStore(
            defaults: dashboardDefaults,
            arguments: ["Miradita", "--dashboard-json", launchDashboardJSON],
            policy: .release
        )
        XCTAssertNil(acceptedDashboard.error)
        XCTAssertEqual(acceptedDashboard.configuration.title, title)
        let persistedDashboard = try XCTUnwrap(dashboardDefaults.data(forKey: ConfigurationStore.storageKey))
        XCTAssertFalse(String(decoding: persistedDashboard, as: UTF8.self).contains(secret))
        XCTAssertFalse(persistedText(dashboardDefaults).contains(secret))
    }
    #endif
}
