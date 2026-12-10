#if os(macOS) && DEBUG
import Foundation
import XCTest
@testable import DashboardCore

/// Real HTTP redirects exercise the production sessions' delegates. URLProtocol
/// status stubs cannot establish whether URLSession follows a redirect.
final class ProductionRedirectTests: XCTestCase, @unchecked Sendable {
    func testProtectedOperationalRedirectsNeverForwardBasicOrBearer() async throws {
        for method in SourceAuthorizationReference.Method.allCases {
            for mode in ["operational", "operational-same"] {
                let server = try RedirectServer(mode: mode)
                defer { server.stop() }
                await fulfillment(of: [server.ready], timeout: 5)
                let origin = try XCTUnwrap(server.origin)
                let reference = try SourceAuthorizationReference(origin: origin, method: method)
                let authorization = SourceAuthorizationService()
                try await authorization.save(SourceCredential(method: method, username: "fixture", secret: "synthetic-token"), for: reference, remember: false)
                let source = OperationalSource(id: "fixture", title: "Fixture", presentation: .statistics, endpoint: origin.appendingPathComponent("summary"), fields: [.init(key: "count", label: "Count")], authorization: reference)
                do { _ = try await OperationalClient(authorization: authorization).fetch(source: source); XCTFail("Protected redirect must fail") }
                catch { XCTAssertEqual(error as? DashboardError, .http(307)) }
                let audit = try await server.audit()
                XCTAssertTrue(audit.sourceHasSyntheticAuth)
                XCTAssertEqual(audit.sourceRequests, 1)
                XCTAssertEqual(audit.targetRequests, 0)
                let unrestricted = URLSession(configuration: .ephemeral)
                _ = try await unrestricted.data(from: origin.appendingPathComponent("summary"))
                unrestricted.invalidateAndCancel()
                let control = try await server.audit()
                XCTAssertEqual(control.targetRequests, 1, "The redirect target is genuinely reachable")
            }
        }
    }
    func testAuthenticationRedirectDoesNotForwardPasswordBody() async throws {
        let server = try RedirectServer(mode: "auth")
        defer { server.stop() }
        await fulfillment(of: [server.ready], timeout: 5)
        let origin = try XCTUnwrap(server.origin)
        let client = try BeszelClient(server: ServerAddress(privateNetwork: origin.absoluteString))
        do {
            try await client.signIn(email: "fixture@example.invalid", password: "synthetic-password")
            XCTFail("Authentication redirect must fail")
        } catch { XCTAssertEqual(error as? DashboardError, .http(307)) }
        let audit = try await server.audit()
        XCTAssertEqual(audit.sourceRequests, 1)
        XCTAssertTrue(audit.sourceBodyMatches)
        XCTAssertEqual(audit.targetRequests, 0, "Neither body nor credentials may reach redirect target")
        await client.signOut()
    }

    func testAuthenticatedRecordsRedirectDoesNotForwardBearerToken() async throws {
        let server = try RedirectServer(mode: "records")
        defer { server.stop() }
        await fulfillment(of: [server.ready], timeout: 5)
        let origin = try XCTUnwrap(server.origin)
        let client = try BeszelClient(server: ServerAddress(privateNetwork: origin.absoluteString))
        try await client.signIn(email: "fixture@example.invalid", password: "synthetic-password")
        do { _ = try await client.fetch(); XCTFail("Records redirect must fail") }
        catch { XCTAssertEqual(error as? DashboardError, .http(302)) }
        let audit = try await server.audit()
        XCTAssertEqual(audit.sourceRequests, 2)
        XCTAssertTrue(audit.sourceHasSyntheticAuth)
        XCTAssertEqual(audit.targetRequests, 0)
        await client.signOut()
    }

    func testOperationalRedirectNeverRequestsDestination() async throws {
        let server = try RedirectServer(mode: "operational")
        defer { server.stop() }
        await fulfillment(of: [server.ready], timeout: 5)
        let origin = try XCTUnwrap(server.origin)
        let source = OperationalSource(id: "fixture", title: "Fixture", presentation: .statistics,
            endpoint: origin.appendingPathComponent("summary"), fields: [.init(key: "count", label: "Count")])
        do { _ = try await OperationalClient().fetch(source: source); XCTFail("Operational redirect must fail") }
        catch { XCTAssertEqual(error as? DashboardError, .http(307)) }
        let audit = try await server.audit()
        XCTAssertEqual(audit.sourceRequests, 1)
        XCTAssertFalse(audit.sourceHasSyntheticAuth)
        XCTAssertEqual(audit.targetRequests, 0)
    }

    func testHarnessActuallyRedirectsAnUnrestrictedSession() async throws {
        let server = try RedirectServer(mode: "operational")
        defer { server.stop() }
        await fulfillment(of: [server.ready], timeout: 5)
        let origin = try XCTUnwrap(server.origin)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (_, response) = try await session.data(from: origin.appendingPathComponent("summary"))
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let audit = try await server.audit()
        XCTAssertEqual(audit.targetRequests, 1, "Control proves destination is reachable and redirect is real")
    }
}

private final class RedirectServer: @unchecked Sendable {
    struct Audit: Decodable {
        let sourceRequests: Int
        let targetRequests: Int
        let sourceBodyMatches: Bool
        let sourceHasSyntheticAuth: Bool
    }
    let ready = XCTestExpectation(description: "loopback redirect server ready")
    private let process = Process()
    private let output = Pipe()
    private let exited = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var bytes = Data()
    private var savedOrigin: URL?
    var origin: URL? { lock.lock(); defer { lock.unlock() }; return savedOrigin }

    init(mode: String) throws {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-u", "-c", Self.script, mode]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            guard let self else { return }
            let data = handle.availableData
            lock.lock()
            bytes.append(data)
            let line = bytes.contains(10) ? String(data: bytes, encoding: .utf8)?.split(separator: "\n").first : nil
            let port = line.flatMap { Int($0) }
            let first = savedOrigin == nil && port != nil
            if let port { savedOrigin = URL(string: "http://127.0.0.1:\(port)") }
            lock.unlock()
            if first { ready.fulfill(); handle.readabilityHandler = nil }
        }
        process.terminationHandler = { [exited] _ in exited.signal() }
        try process.run()
    }
    func audit() async throws -> Audit {
        let base = try XCTUnwrap(origin)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, _) = try await session.data(from: base.appendingPathComponent("audit"))
        return try JSONDecoder().decode(Audit.self, from: data)
    }
    func stop() {
        output.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }
        // waitUntilExit can stall its run loop inside async XCTest teardown even
        // after the child exits. Observe termination directly, with a hard bound.
        XCTAssertEqual(exited.wait(timeout: .now() + 5), .success,
            "Loopback redirect fixture did not terminate within five seconds")
        try? output.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
    }
    private static let script = #"""
import http.server, json, sys, threading
mode = sys.argv[1]
audit = dict(sourceRequests=0, targetRequests=0, sourceBodyMatches=False, sourceHasSyntheticAuth=False)
lock = threading.Lock()
class Base(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def send(self, code, value, location=None):
        body = json.dumps(value).encode()
        self.send_response(code)
        if location: self.send_header('Location', location)
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(body)
class Target(Base):
    def do_GET(self):
        with lock: audit['targetRequests'] += 1
        self.send(200, {'token':'synthetic-token','items':[], 'totalPages':0})
    def do_POST(self):
        self.rfile.read(int(self.headers.get('Content-Length', '0')))
        self.do_GET()
target = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Target)
threading.Thread(target=target.serve_forever, daemon=True).start()
location = 'http://127.0.0.1:%s/capture' % target.server_port
class Source(Base):
    def do_GET(self):
        if self.path == '/capture':
            with lock: audit['targetRequests'] += 1
            self.send(200, {'count':1})
            return
        if self.path == '/audit':
            with lock: report = dict(audit)
            self.send(200, report)
            return
        with lock:
            audit['sourceRequests'] += 1
            audit['sourceHasSyntheticAuth'] = self.headers.get('Authorization') in ['synthetic-token', 'Bearer synthetic-token', 'Basic Zml4dHVyZTpzeW50aGV0aWMtdG9rZW4=']
        self.send(302 if mode == 'records' else 307, {}, location)
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get('Content-Length', '0')))
        with lock:
            audit['sourceRequests'] += 1
            audit['sourceBodyMatches'] = json.loads(body) == {'identity':'fixture@example.invalid', 'password':'synthetic-password'}
        if mode == 'auth': self.send(307, {}, location)
        else: self.send(200, {'token':'synthetic-token'})
source = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Source)
if mode == 'operational-same': location = 'http://127.0.0.1:%s/capture' % source.server_port
print(source.server_port, flush=True)
source.serve_forever()
"""#
}
#endif
