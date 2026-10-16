import XCTest
@testable import DashboardCore

final class DeploymentConfigurationTests: XCTestCase {
    func testRoundTripKeepsProjectionAndFindsOnlyConfiguredSources() throws {
        let original = DeploymentConfiguration.sample
        let restored = try DeploymentConfiguration.decode(original.encoded())
        XCTAssertEqual(restored.sources, original.sources)
        XCTAssertEqual(restored.boardURL, original.boardURL)
        XCTAssertEqual(restored.source(id: OperationalSource.sampleStats.id), .sampleStats)
        XCTAssertNil(restored.source(id: "not-configured"))
        XCTAssertTrue(try DeploymentConfiguration.empty.validated().sources.isEmpty)
    }

    func testHTTPSAndPrivateHTTPPolicy() throws {
        let allowed = ["https://public.example.invalid/path", "https://public.example.invalid:8443/path?group=Work&service=Queue&index=0",
                       "http://10.0.0.1", "http://127.0.0.1", "http://192.168.0.1", "http://172.16.0.1", "http://172.31.255.255",
                       "http://100.64.0.1", "http://100.127.255.255", "http://localhost:8080", "http://[::1]:8080", "http://host.local", "http://fixture.tail000000.ts.net"]
        for address in allowed {
            XCTAssertNoThrow(try DeploymentConfiguration.validateEndpoint(XCTUnwrap(URL(string: address))), address)
        }
        let rejected = ["http://example.invalid", "http://172.15.0.1", "http://172.32.0.1", "http://100.63.0.1", "http://100.128.0.1",
                        "http://0172.16.1.1", "http://010.0.0.1", "http://192.168.000.1", "http://10.0.0.256", "http://127.1",
                        "http://fixture.tail000000.ts.net.evil.invalid", "http://host.local.evil.invalid", "https://user:password@example.invalid",
                        "https://example.invalid?token=secret", "https://example.invalid?group=Work&password=secret", "https://example.invalid/#fragment",
                        "https://example.invalid:0", "https://example.invalid:65536", "file:///tmp/config.json", "ftp://localhost/config", "/relative/summary"]
        for address in rejected {
            XCTAssertThrowsError(try DeploymentConfiguration.validateEndpoint(XCTUnwrap(URL(string: address))), address)
        }
    }

    func testDuplicateSourcesBindingsVersionsAndPayloadBoundsReject() throws {
        var duplicateBinding = OperationalSource.sampleStats; duplicateBinding.id = "another-id"
        var version = DeploymentConfiguration.sample; version.version = 2
        for config in [version, DeploymentConfiguration(sources: [.sampleStats, .sampleStats]),
                       DeploymentConfiguration(sources: [.sampleStats, duplicateBinding]),
                       DeploymentConfiguration(sources: Array(repeating: .sampleStats, count: 33)),
                       DeploymentConfiguration(boardURL: URL(string: "http://public.example.invalid"), sources: [])] {
            XCTAssertThrowsError(try config.validated())
            XCTAssertThrowsError(try config.encoded())
        }
        XCTAssertThrowsError(try DeploymentConfiguration.decode(Data(repeating: 32, count: 262_145)))
        XCTAssertThrowsError(try DeploymentConfiguration.decode(Data("not JSON".utf8)))
        XCTAssertThrowsError(try DeploymentConfiguration.decode(Data(#"{"version":2,"sources":[]}"#.utf8)))
    }

    func testCanonicalEncodingRejectsConfigurationTooLargeToRestore() throws {
        let sources = (0..<32).map { sourceIndex in
            OperationalSource(id: "source-\(sourceIndex)", title: "Fixture", presentation: .statistics,
                endpoint: URL(string: "https://fixture.invalid")!, fields: (0..<32).map { fieldIndex in
                    OperationalField(key: "field-\(fieldIndex)", label: String(repeating: "l", count: 120),
                                     unit: String(repeating: "u", count: 80), detail: String(repeating: "d", count: 240))
                })
        }
        let configuration = DeploymentConfiguration(sources: sources)
        XCTAssertNoThrow(try configuration.validated(), "Individual schema limits are valid")
        XCTAssertGreaterThan(try JSONEncoder().encode(configuration).count, 262_144)
        XCTAssertThrowsError(try configuration.encoded(), "Never persist a document the decoder cannot restore")
    }
    func testInvalidProjectionBoundsRejectWithoutDiscardingValidZeroThreshold() throws {
        var cases: [OperationalSource] = []
        var source = OperationalSource.sampleStats; source.id = ""; cases.append(source)
        source = .sampleStats; source.title = String(repeating: "x", count: 121); cases.append(source)
        source = .sampleStats; source.fields = []; cases.append(source)
        source = .sampleStats; source.fields = [source.fields[0], source.fields[0]]; cases.append(source)
        source = .sampleStats; source.fields[0].key = ""; cases.append(source)
        source = .sampleStats; source.fields[0].detail = String(repeating: "x", count: 241); cases.append(source)
        for threshold in [-1.0, 86401, .infinity, .nan] {
            source = .sampleStats; source.staleAfter = threshold; cases.append(source)
        }
        for index in [-1, 32] {
            source = .sampleStats; source.homepage?.index = index; cases.append(source)
        }
        source = .sampleStats; source.homepage?.group = ""; cases.append(source)
        source = .sampleStats; source.freshness?.ageKey = ""; cases.append(source)
        source = .sampleStats; source.freshness?.authenticationValue = String(repeating: "x", count: 121); cases.append(source)
        for invalid in cases { XCTAssertThrowsError(try invalid.validated()) }
        source = .sampleStats; source.staleAfter = 0
        XCTAssertEqual(try source.validated().staleAfter, 0)
        source.staleAfter = 86400
        XCTAssertEqual(try source.validated().staleAfter, 86400)
        source.freshness = nil; source.homepage = nil
        XCTAssertNoThrow(try source.validated())
    }
}
