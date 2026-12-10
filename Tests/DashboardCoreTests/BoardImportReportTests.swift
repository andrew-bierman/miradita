import XCTest
@testable import DashboardCore

final class BoardImportReportTests: XCTestCase {
    private var deployment: DeploymentConfiguration {
        .init(sources: [.init(id: "queue", title: "Queue", presentation: .statistics,
            endpoint: URL(string: "https://example.test/summary")!,
            fields: [.init(key: "pending", label: "Pending", kind: .count)], freshness: .init(),
            homepage: .init(group: "Work", service: "Queue"))])
    }
    private let board = #"[{"name":"Work","columns":4,"services":[{"name":"Queue","href":"https://example.test/?token=sensitive","widgets":[{"type":"customapi","service_group":"Work","service_name":"Queue","index":0,"headers":{"X-Custom":"sensitive"},"mappings":[{"field":"pending","label":"Waiting","format":{"round":2}},{"field":"age"},{"field":{"nested":[0,null]}},{"field":"unknown","custom":true}],"unknown":{"exact":123456789012345678901,"items":[null,false,0]}}]}],"groups":[{"name":"Empty","services":[]}]}]"#
    func testPreviewPreservesCandidateAndAccountsForEachMapping() throws {
        let data = Data(board.utf8)
        let preview = try OperationalClient.decodeConfiguredBoardPreview(data, deployment: deployment)
        var layoutOnly = preview.configuration
        layoutOnly.importEvidence = nil
        XCTAssertEqual(layoutOnly, try OperationalClient.decodeConfiguredBoard(data, deployment: deployment))
        let mappings = preview.report.entries.filter { $0.path.components.count == 7 }
        XCTAssertEqual(mappings.map(\.outcome), [.applied, .translated, .unsupported, .unsupported])
        XCTAssertTrue(preview.report.entries.contains { $0.reason.contains("Unknown mapping property") })
        XCTAssertTrue(preview.report.entries.contains { $0.path.components == [.index(0), .key("groups"), .index(0)] })
        XCTAssertNil(preview.report.unavailableReason)
    }
    func testRedactionRetainsUnknownTreeAndOriginalNumericToken() throws {
        let preview = try OperationalClient.decodeConfiguredBoardPreview(Data(board.utf8), deployment: deployment)
        let widget: [SourceFieldPath.Component] = [.index(0), .key("services"), .index(0), .key("widgets"), .index(0)]
        func resolved(_ suffix: [SourceFieldPath.Component]) throws -> SourceFieldResolution {
            try SourceFieldPath(components: widget + suffix).resolve(in: preview.document)
        }
        XCTAssertEqual(try resolved([.key("unknown"), .key("exact")]), .value(.number("123456789012345678901")))
        XCTAssertEqual(try resolved([.key("unknown"), .key("items"), .index(0)]), .value(.null))
        XCTAssertEqual(try resolved([.key("headers")]), .unavailable(.redacted))
        let href = try SourceFieldPath(components: [.index(0), .key("services"), .index(0), .key("href")])
        XCTAssertEqual(href.resolve(in: preview.document), .unavailable(.redacted))
        XCTAssertFalse(String(decoding: try preview.configuration.encoded(), as: UTF8.self).contains("sensitive"))
    }
    func testMismatchedMetadataNeverClaimsMappingApplied() throws {
        let data = Data(board.replacingOccurrences(of: #""service_name":"Queue""#, with: #""service_name":"Wrong""#).utf8)
        let preview = try OperationalClient.decodeConfiguredBoardPreview(data, deployment: deployment)
        let mappings = preview.report.entries.filter { $0.path.components.count == 7 }
        XCTAssertEqual(mappings.map(\.outcome), Array(repeating: .unsupported, count: 4))
        XCTAssertEqual(preview.configuration.cards.last?.type, "unsupported")
    }
    func testInspectionBoundsRejectImportWithExplicitReason() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(board.utf8)) as? [[String: Any]])
        object[0]["extra"] = Array(repeating: 0, count: 10_001)
        let data = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoardPreview(data, deployment: deployment)) { error in
            guard case BoardImportPreviewError.inspectionUnavailable = error else {
                return XCTFail("Expected explicit inspection-limit failure")
            }
        }
    }
    func testURLValuesAreHiddenUnderUnknownKeysAndArrays() throws {
        let raw = #"{"siteMonitor":"private-host","unknown":"https://user:pass@example.test/path?token=secret","items":["prefix https://example.test/?key=secret",{"other":"//user:pass@example.test/path"}],"safe":"Queue ready"}"#
        let document = SourceDocument(data: Data(raw.utf8)).redactedForBoardInspection()
        for components in [
            [SourceFieldPath.Component.key("siteMonitor")], [.key("unknown")], [.key("items"), .index(0)],
            [.key("items"), .index(1), .key("other")]
        ] {
            XCTAssertEqual(try SourceFieldPath(components: components).resolve(in: document), .unavailable(.redacted))
        }
        XCTAssertEqual(try SourceFieldPath(components: [.key("safe")]).resolve(in: document), .value(.string("Queue ready")))
    }
    func testDuplicateMappingKeysRejectPreviewWithoutChangingLegacyCandidateAPI() throws {
        let data = Data(board.replacingOccurrences(of: #""field":"pending""#,
            with: #""field":"unknown","field":"pending""#).utf8)
        XCTAssertNoThrow(try OperationalClient.decodeConfiguredBoard(data, deployment: deployment))
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoardPreview(data, deployment: deployment)) { error in
            guard case BoardImportPreviewError.ambiguousObjectKeys = error else {
                return XCTFail("Expected explicit ambiguous-object-key error")
            }
        }
    }

    func testBooleanIndexUsesLegacyNSNumberBindingSemantics() throws {
        let data = Data(board.replacingOccurrences(of: #""index":0"#, with: #""index":false"#).utf8)
        let preview = try OperationalClient.decodeConfiguredBoardPreview(data, deployment: deployment)
        XCTAssertEqual(preview.configuration.cards.last?.binding.fieldKeys, ["pending"])
        let mappings = preview.report.entries.filter { $0.path.components.count == 7 }
        XCTAssertEqual(mappings.first?.outcome, .applied)
    }

    func testUninspectableExtensionCannotBypassDuplicateKeyGuard() throws {
        let extensionValue = String(repeating: "[", count: 40) + "0" + String(repeating: "]", count: 40)
        let raw = "[{\"name\":\"First\",\"name\":\"Second\",\"services\":[],\"extra\":" + extensionValue + "}]"
        XCTAssertThrowsError(try OperationalClient.decodeConfiguredBoardPreview(Data(raw.utf8), deployment: deployment))
    }

}
