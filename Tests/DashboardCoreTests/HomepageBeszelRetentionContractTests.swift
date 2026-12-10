import XCTest
@testable import DashboardCore

final class HomepageBeszelRetentionContractTests: XCTestCase {
    private func source(_ selection: String? = nil) throws -> OperationalSource {
        let binding = HomepageBeszelBinding(systemID: selection)
        let homepage = OperationalSource.HomepageBinding(group: "DEMO", service: "Computers")
        return try OperationalSource(id: "homepage-retention", title: "DEMO Homepage", presentation: .statistics,
            endpoint: HomepageBeszelBinding.endpoint(origin: URL(string: "https://example.invalid")!, homepage: homepage),
            fields: binding.fields, homepage: homepage, provenance: .fixture, homepageBeszel: binding).validated()
    }
    private func field(_ name: String, in value: SourceValue?) -> SourceValue? {
        guard case .object(let fields) = value else { return nil }
        return fields.first { $0.name == name }?.value
    }
    func testUnknownNestedValuesRemainInspectableOutsideSelectedProjection() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "homepage-beszel-retention", withExtension: "json", subdirectory: "Fixtures"))
        let snapshot = OperationalSnapshots.decode(try Data(contentsOf: url), source: try source("synthetic-alpha"), now: Date())
        guard case .statistics(let statistics) = snapshot.value else { return XCTFail("Expected projection") }
        XCTAssertEqual(statistics.map(\.id), ["name", "status", "updated", "cpu", "memory", "disk", "network"])
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: statistics.map { ($0.id, $0.value) }), [
            "name": .text("DEMO Server"), "status": .text("up"), "updated": .text("2026-10-16 12:00:00.000Z"),
            "cpu": .number(0), "memory": .number(42), "disk": .number(25), "network": .number(2048)
        ])
        guard case .array(let items) = field("items", in: snapshot.sourceDocument?.root) else { return XCTFail("Expected retained systems") }
        XCTAssertEqual(items.count, 2)
        let info = field("info", in: items[0])
        XCTAssertEqual(field("la", in: info), .array([.number("0.5"), .number("0.25"), .number("0.1")]))
        XCTAssertEqual(field("futureMetric", in: info), .null)
        let extras = field("extensions", in: items[0])
        XCTAssertEqual(field("counter", in: extras), .number("9007199254740993"))
        XCTAssertEqual(field("enabled", in: extras), .boolean(true))
        XCTAssertEqual(field("token", in: extras), .redacted)
        guard case .array(let disks) = field("disks", in: extras) else { return XCTFail("Expected retained disks") }
        XCTAssertEqual(field("used", in: disks.first), .number("128"))
        XCTAssertEqual(field("name", in: items[1]), .string("DEMO Workstation"))
        XCTAssertEqual(field("cpu", in: field("info", in: items[1])), .null)
        XCTAssertNil(field("temperature", in: field("info", in: items[1])))
        let second = OperationalSnapshots.decode(try Data(contentsOf: url), source: try source("synthetic-beta"), now: Date())
        guard case .statistics(let secondFields) = second.value else { return XCTFail("Expected second projection") }
        XCTAssertEqual(secondFields.first { $0.id == "cpu" }?.value, .missing)
        XCTAssertEqual(secondFields.first { $0.id == "network" }?.value, .number(0))
        XCTAssertEqual(secondFields.first { $0.id == "status" }?.value, .text("down"))
    }
    func testNullFieldSelectionImportsModeDefaultsWithoutDroppingWidget() throws {
        for selection: String? in [nil, "synthetic-alpha"] {
            var widget: [String: Any] = ["type": "beszel", "fields": NSNull(), "service_group": "DEMO", "service_name": "Computers", "index": 0]
            if let selection { widget["systemId"] = selection }
            let data = try JSONSerialization.data(withJSONObject: [["name": "DEMO", "services": [["name": "Computers", "widgets": [widget]]]]])
            let board = try OperationalClient.decodeConfiguredBoard(data, deployment: .init(sources: [try source(selection)]))
            let card = try XCTUnwrap(board.cards.first { $0.id == "homepage-retention" })
            XCTAssertEqual(card.type, "statistics")
            XCTAssertEqual(card.binding.fieldKeys, selection == nil ? ["systems", "up"] : ["name", "status", "cpu", "memory"])
        }
    }
    func testDuplicateProjectionKeysAreUnsupportedWhileDocumentIsRetained() throws {
        let data = Data(#"{"page":1,"perPage":500,"totalPages":1,"totalItems":1,"items":[{"id":"synthetic-alpha","info":{"cpu":10,"cpu":90}}]}"#.utf8)
        let snapshot = OperationalSnapshots.decode(data, source: try source("synthetic-alpha"), now: Date())
        XCTAssertEqual(snapshot.issue, .unsupported)
        XCTAssertEqual(snapshot.sourceDocument, SourceDocument(data: data))
        guard case .unsupported(let reason) = snapshot.value else { return XCTFail("Expected ambiguity explanation") }
        XCTAssertTrue(reason.contains("duplicate"))
    }
    func testInspectionLimitCannotBypassDuplicateProjectionValidation() throws {
        let extensionValue = String(repeating: "[", count: 40) + "0" + String(repeating: "]", count: 40)
        let body = #"{"page":1,"perPage":500,"totalPages":1,"totalItems":1,"items":[{"id":"synthetic-alpha","info":{"cpu":10,"cpu":90}}],"extension":"# + extensionValue + "}"
        let data = Data(body.utf8)
        XCTAssertLessThan(data.count, 262_144)
        let snapshot = OperationalSnapshots.decode(data, source: try source("synthetic-alpha"), now: Date())
        XCTAssertEqual(snapshot.issue, .unsupported)
        XCTAssertNil(snapshot.sourceDocument?.root)
        let unavailable = try XCTUnwrap(snapshot.sourceDocument?.unavailableReason)
        XCTAssertTrue(unavailable.contains("32 nested containers or 10,000 values"))
        guard case .unsupported(let reason) = snapshot.value else { return XCTFail("Expected bounded inspection failure") }
        XCTAssertTrue(reason.contains(unavailable))
        XCTAssertNil(snapshot.sampledAt)
    }

}
