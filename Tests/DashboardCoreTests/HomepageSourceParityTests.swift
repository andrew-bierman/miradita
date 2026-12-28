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

    func testNestedObjectArrayCredentialRedactionAndUnknownRetention() throws {
        let payload = Data(#"{"state":"Fresh","age":"0s","api_token":"secret-value","nested":{"queue":{"depth":0,"paused":false,"note":null},"items":[{"name":"alpha","healthy":true},{"name":"beta","healthy":false}]},"extra_banner":"retain-me"}"#.utf8)
        let depthPath = try SourceFieldPath(components: [.key("nested"), .key("queue"), .key("depth")])
        let pausedPath = try SourceFieldPath(components: [.key("nested"), .key("queue"), .key("paused")])
        let notePath = try SourceFieldPath(components: [.key("nested"), .key("queue"), .key("note")])
        let itemPath = try SourceFieldPath(components: [.key("nested"), .key("items"), .index(1), .key("name")])
        let secretPath = try SourceFieldPath(components: [.key("api_token")])
        let source = OperationalSource(
            id: "nested-customapi", title: "Nested", presentation: .statistics,
            endpoint: URL(string: "https://example.invalid/api/services/proxy")!,
            fields: [
                .init(key: "depth", label: "Depth", kind: .count, path: depthPath),
                .init(key: "paused", label: "Paused", kind: .boolean, path: pausedPath),
                .init(key: "note", label: "Note", kind: .text, path: notePath),
                .init(key: "second", label: "Second", kind: .text, path: itemPath),
                .init(key: "api_token", label: "Token", kind: .text, path: secretPath),
            ],
            freshness: .init())
        let snapshot = OperationalSnapshots.decode(payload, source: source, now: Date(timeIntervalSince1970: 1000))
        let doc = try XCTUnwrap(snapshot.sourceDocument)
        XCTAssertEqual(secretPath.resolve(in: doc), .unavailable(.redacted))
        XCTAssertEqual(try SourceFieldPath(components: [.key("extra_banner")]).resolve(in: doc), .value(.string("retain-me")))
        guard case .statistics(let stats) = snapshot.value else { return XCTFail("Expected statistics") }
        let byID = Dictionary(uniqueKeysWithValues: stats.map { ($0.id, $0.value) })
        XCTAssertEqual(byID["depth"], .number(0))
        XCTAssertEqual(byID["paused"], .boolean(false))
        XCTAssertEqual(byID["note"], .missing)
        XCTAssertEqual(byID["second"], .text("beta"))
        XCTAssertEqual(byID["api_token"], .missing)
        XCTAssertNotNil(snapshot.fieldNotices["note"])
        XCTAssertNotNil(snapshot.fieldNotices["api_token"])
    }

    func testHomepageBoardInventoryAccountsForAllGroupsServicesWidgetsAndMetadata() throws {
        let boardURL = URL(string: "https://example.invalid/api/services")!
        let customSource = OperationalSource(
            id: "svc-stats", title: "Queue", presentation: .statistics,
            endpoint: URL(string: "https://example.invalid/api/services/proxy?group=Ops&service=Queue&index=0")!,
            fields: [.init(key: "pending", label: "Pending", kind: .count)],
            freshness: .init(),
            homepage: .init(group: "Ops", service: "Queue", index: 0))
        let beszelProvider = HomepageBeszelBinding()
        let beszelSource = try OperationalSource(
            id: "svc-beszel", title: "Nodes", presentation: .statistics,
            endpoint: HomepageBeszelBinding.endpoint(origin: URL(string: "https://example.invalid")!, homepage: .init(group: "Infra", service: "Nodes", index: 0)),
            fields: beszelProvider.fields,
            homepage: .init(group: "Infra", service: "Nodes", index: 0),
            homepageBeszel: beszelProvider).validated()
        let board: [[String: Any]] = [
            [
                "name": "Ops",
                "services": [
                    [
                        "name": "Queue",
                        "href": "https://queue.example.invalid",
                        "widgets": [[
                            "type": "customapi", "index": 0, "service_group": "Ops", "service_name": "Queue",
                            "mappings": [
                                ["field": "pending", "label": "In Queue"],
                                ["field": "state"],
                                ["field": "unmapped_extra"],
                            ],
                        ]],
                    ],
                    ["name": "DocsLink", "href": "https://docs.example.invalid"],
                ],
                "groups": [[
                    "name": "Infra",
                    "services": [
                        [
                            "name": "Nodes",
                            "widgets": [[
                                "type": "beszel", "index": 0, "service_group": "Infra", "service_name": "Nodes", "version": 2,
                            ]],
                        ],
                        [
                            "name": "Sonarr",
                            "widgets": [["type": "sonarr", "index": 0, "service_group": "Infra", "service_name": "Sonarr"]],
                        ],
                    ],
                ]],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: board)
        let inventory = try HomepageLayoutInventory.decode(data, deployment: .init(boardURL: boardURL, sources: [customSource, beszelSource]))
        XCTAssertEqual(inventory.sections.map(\.title), ["Ops", "Ops / Infra"])
        XCTAssertEqual(inventory.cards.map(\.type), ["statistics", "unsupported", "statistics", "unsupported"])
        XCTAssertEqual(inventory.cards[0].binding.fieldLabels?["pending"], "In Queue")
        XCTAssertTrue(inventory.cards[0].notice?.contains("1 freshness translations, 1 unsupported") == true)
        XCTAssertEqual(inventory.cards[2].binding.fieldKeys, ["systems", "up"])
        XCTAssertTrue(inventory.report.entries.contains { $0.outcome == .applied && $0.path.components.last == .index(0) })
        XCTAssertTrue(inventory.report.entries.contains { $0.outcome == .translated && $0.path.components.last == .index(1) })
        XCTAssertTrue(inventory.report.entries.contains { $0.outcome == .unsupported && $0.path.components.last == .index(2) })
        XCTAssertNotNil(inventory.document.root)
    }

}
