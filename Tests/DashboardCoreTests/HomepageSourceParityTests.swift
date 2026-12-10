import XCTest
@testable import DashboardCore

/// Synthetic values matching the observed 24-field customapi schema. No private
/// response values, identities or addresses are copied into this fixture.
final class HomepageSourceParityTests: XCTestCase {
    private let fixture = Data(#"{"state":"Fresh","age":"0s","gateway":"Running","heartbeat":"Fresh","active_agents":2,"pending":"Unavailable","claimed":"Unavailable","blocked":"Unavailable","completed":"Unavailable","disk_total_mb":1000,"disk_free_mb":600,"disk_used_percent":40,"memory_total_mb":8000,"memory_available_mb":3000,"gateway_rss_mb":120,"swap_used_mb":0,"memory_sampled_at":"2026-01-01T00:00:00Z","checked_at":"2026-01-01T00:00:00Z","component_gateway":"healthy","component_dashboard":"healthy","component_storage":"healthy","component_platforms":"healthy","overall":"healthy","version":"sample"}"#.utf8)

    func testUnselectedResourceFieldsRemainDiscoverableAndExplicitSelectionProjectsThem() throws {
        var source = OperationalSource.sampleStats
        source.fields = [.init(key: "active_agents", label: "Active", kind: .count)]
        let initial = OperationalSnapshots.decode(fixture, source: source, now: Date(timeIntervalSince1970: 1000))
        let document = try XCTUnwrap(initial.sourceDocument)
        guard case .object(let retained) = document.root else { return XCTFail("Missing retained source") }
        XCTAssertEqual(retained.count, 24)
        XCTAssertEqual(Set(retained.map(\.name)).count, 24)
        guard case .statistics(let selected) = initial.value else { return XCTFail("Expected statistics") }
        XCTAssertEqual(selected.map(\.id), ["active_agents"])
        XCTAssertEqual(selected.first?.value, .number(2))
        let disk = try SourceFieldPath(components: [.key("disk_free_mb")])
        let memory = try SourceFieldPath(components: [.key("memory_available_mb")])
        XCTAssertEqual(disk.resolve(in: document), .value(.number("600")))
        XCTAssertEqual(memory.resolve(in: document), .value(.number("3000")))
        source.fields += [.init(key: "disk", label: "Disk free", kind: .number, unit: "MB", path: disk),
                          .init(key: "memory", label: "Memory available", kind: .number, unit: "MB", path: memory)]
        let expanded = OperationalSnapshots.decode(fixture, source: source, now: Date(timeIntervalSince1970: 1000))
        guard case .statistics(let values) = expanded.value else { return XCTFail("Expected statistics") }
        XCTAssertEqual(values.map(\.value), [.number(2), .number(600), .number(3000)])
        XCTAssertEqual(expanded.sourceDocument, document)
    }

    func testUpstreamNullAndAuthFailureNeverBecomeNumericZero() throws {
        var source = OperationalSource.sampleStats
        source.fields = [.init(key: "memory", label: "Memory", kind: .number,
                               path: try SourceFieldPath(components: [.key("memory_available_mb")]))]
        let nullable = String(decoding: fixture, as: UTF8.self).replacingOccurrences(of: "\"memory_available_mb\":3000", with: "\"memory_available_mb\":null")
        let missing = OperationalSnapshots.decode(Data(nullable.utf8), source: source, now: Date())
        guard case .statistics(let missingValues) = missing.value else { return XCTFail("Expected statistics") }
        XCTAssertEqual(missingValues.first?.value, .missing)
        XCTAssertNotNil(missing.fieldNotices["memory"])
        let denied = String(decoding: fixture, as: UTF8.self).replacingOccurrences(of: "\"state\":\"Fresh\"", with: "\"state\":\"Credential required\"")
        let failure = OperationalSnapshots.decode(Data(denied.utf8), source: source, now: Date())
        XCTAssertEqual(failure.issue, .authentication)
        guard case .statistics(let deniedValues) = failure.value else { return XCTFail("Expected statistics") }
        XCTAssertEqual(deniedValues.first?.value, .missing)
        XCTAssertNotNil(failure.sourceDocument)
        XCTAssertNil(failure.sampledAt)
    }
    func testFlatFieldsRejectPrecisionLossAndAmbiguousKeys() throws {
        var source = OperationalSource.sampleStats
        source.freshness = nil
        source.fields = [.init(key: "pending", label: "Pending", kind: .count)]
        for raw in [#"{"pending":9007199254740993}"#, #"{"pending":1,"pending":2}"#] {
            let snapshot = OperationalSnapshots.decode(Data(raw.utf8), source: source, now: Date())
            guard case .statistics(let values) = snapshot.value else { return XCTFail("Expected statistics") }
            XCTAssertEqual(values.first?.value, .missing)
            XCTAssertNotNil(snapshot.fieldNotices["pending"])
            XCTAssertNotNil(snapshot.sourceDocument?.root)
        }
    }

    func testAmbiguousFreshnessCannotAuthorizeMeasurements() {
        var source = OperationalSource.sampleStats
        source.freshness = .init()
        let snapshot = OperationalSnapshots.decode(Data(#"{"state":"Fresh","state":"Credential required","age":"0s","pending":3}"#.utf8), source: source, now: Date())
        XCTAssertEqual(snapshot.issue, .unavailable)
        XCTAssertNil(snapshot.sampledAt)
    }

}
