import XCTest
import Foundation
@testable import DashboardCore

final class ServerAddressTests: XCTestCase {
    func testHTTPSRootAndExplicitPortAreAccepted() throws {
        XCTAssertEqual(try ServerAddress("https://metrics.example.invalid/").url.absoluteString, "https://metrics.example.invalid")
        XCTAssertEqual(try ServerAddress("https://metrics.example.invalid:8443").url.port, 8443)

    }
    func testUserEnteredHTTPDNSAndIPNormalizeInAllBuilds() throws {
        for origin in ["http://hub.example.ts.net:8090", "http://100.64.0.10:8090", "http://nas.local:8090", "http://localhost:8090", "http://[::1]:8090"] {
            let server = try ServerAddress(origin)
            XCTAssertEqual(try ServerAddress("  " + origin + "/\n"), server)
            XCTAssertNoThrow(try BeszelClient(baseURL: server.url))
            XCTAssertEqual(server.url.absoluteString, origin)
        }
        for (text, normalized) in [
            ("HTTP://NAS.LOCAL:80/", "http://nas.local"),
            ("http://192.168.1.20:80/", "http://192.168.1.20"),
            ("HTTPS://Metrics.Example.Invalid:443/", "https://metrics.example.invalid"),
            ("https://[2001:db8::1]:8443/", "https://[2001:db8::1]:8443")
        ] {
            let server = try ServerAddress(text)
            XCTAssertEqual(server.url.absoluteString, normalized, text)
            XCTAssertNoThrow(try BeszelClient(server: server))
            XCTAssertNoThrow(try BeszelClient(baseURL: server.url))
        }
    }
    func testProductionClientsAcceptValidatedHTTPSOrigins() throws {
        let address = try ServerAddress("https://metrics.example.invalid")
        XCTAssertNoThrow(try BeszelClient(server: address))
        XCTAssertNoThrow(try BeszelClient(baseURL: address.url))
    }
    func testUnsafeOrNonRootAddressesAreRejected() {
        for value in ["ftp://example.com", "https://", "example.com", "https://user:password@example.com", "https://user@example.com", "https://example.com?", "https://example.com?token=secret", "https://example.com#", "https://example.com/#fragment", "https://example.com/beszel", "https://example.com/%2F", "https://example.com:0", "https://example.com:65536", "https://exam ple.com", "http://nas.local/beszel", "http://nas.local//", "http://user:password@nas.local", "http://nas.local?token=secret", "http://nas.local#fragment", "http://100.64.0.10:0", "http://100.64.0.10:65536"] {
            XCTAssertThrowsError(try ServerAddress(value), value)
        }
    }
    #if DEBUG
    func testPreviewArgumentRequiresSingleExplicitPrivateOrigin() throws {
        let arguments = ["Miradita", "--unrelated", "fixture", "--private-beszel-origin", "http://100.64.1.2:8090"]
        let server = try XCTUnwrap(ServerAddress.previewAddress(arguments: arguments))
        XCTAssertEqual(server.url.absoluteString, "http://100.64.1.2:8090")
        XCTAssertEqual(server, try ServerAddress(privateNetwork: "http://100.64.1.2:8090"))
        XCTAssertEqual(try ServerAddress(server.url.absoluteString), server)
    }
    func testInvalidPreviewArgumentsNeverSelectAServer() {
        for arguments in [
            [], ["Miradita"], ["--private-beszel-origin"],
            ["--private-beszel-origin", ""],
            ["--private-beszel-origin", "--other"],
            ["--private-beszel-origin", "http://8.8.8.8"],
            ["--private-beszel-origin", "https://metrics.example.invalid"],
            ["--private-beszel-origin", "http://user:password@100.64.1.2:8090"],
            ["--private-beszel-origin", "http://100.64.1.2:8090/path"],
            ["--private-beszel-origin", "http://100.64.1.2:8090", "--private-beszel-origin", "http://10.0.0.1"],
            ["--private-beszel-origin=http://100.64.1.2:8090"]
        ] {
            XCTAssertNil(ServerAddress.previewAddress(arguments: arguments), "Unexpected preview server for \(arguments)")
        }
    }
    func testLegacyPrivateOriginValidatorMatchesExplicitConnections() throws {
        for text in ["http://10.0.0.1:8090/", "http://172.16.0.1", "http://172.31.255.254", "http://192.168.1.1", "http://127.0.0.1", "http://100.64.0.1", "http://100.127.255.254"] {
            let server = try ServerAddress(privateNetwork: text)
            XCTAssertEqual(server.url.scheme, "http")
            XCTAssertNoThrow(try BeszelClient(server: server))
            XCTAssertNoThrow(try ServerAddress(text))
            XCTAssertNoThrow(try BeszelClient(baseURL: server.url))
        }
    }
    func testPrivatePreviewRejectsPublicAmbiguousAndCredentialOrigins() {
        for text in ["http://8.8.8.8", "http://172.15.0.1", "http://172.32.0.1", "http://100.63.0.1", "http://100.128.0.1", "http://192.169.0.1", "http://localhost", "http://private.example.invalid", "http://127.1", "http://0177.0.0.1", "http://10.0.0.256", "http://10.0.0.1.evil.invalid", "http://user@10.0.0.1", "http://10.0.0.1/path", "http://10.0.0.1?token=x", "https://10.0.0.1"] {
            XCTAssertThrowsError(try ServerAddress(privateNetwork: text), text)
        }
    }
    #endif
}
