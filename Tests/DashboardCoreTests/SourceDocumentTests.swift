import XCTest
@testable import DashboardCore

final class SourceDocumentTests: XCTestCase {
    func testUnknownNestedValuesAndExactNumbersAreRetained() throws {
        let document = SourceDocument(data: Data(#"{"zero":0,"flag":false,"nothing":null,"unknown":{"rows":[1,"two",{"large":9007199254740993,"precise":1.234567890123456789}]}}"#.utf8))
        XCTAssertNil(document.unavailableReason)
        guard case .object(let fields) = document.root else { return XCTFail("Expected object") }
        XCTAssertEqual(fields.map(\.name), ["zero", "flag", "nothing", "unknown"])
        XCTAssertEqual(fields[0].value, .number("0"))
        XCTAssertEqual(fields[1].value, .boolean(false))
        XCTAssertEqual(fields[2].value, .null)
        guard case .object(let nested) = fields[3].value, case .array(let rows) = nested[0].value,
              case .object(let numbers) = rows[2] else { return XCTFail("Expected nested array") }
        XCTAssertEqual(numbers.map(\.value), [.number("9007199254740993"), .number("1.234567890123456789")])
    }

    func testCredentialFieldsAreRedactedAtEveryDepth() {
        let document = SourceDocument(data: Data(#"{"api_key":"secret","nested":[{"Authorization":"Bearer secret","password":{"value":"secret"}}],"token_count":4}"#.utf8))
        guard case .object(let fields) = document.root else { return XCTFail("Expected object") }
        XCTAssertEqual(fields[0].value, .redacted)
        guard case .array(let children) = fields[1].value, case .object(let child) = children[0] else { return XCTFail("Expected nested fields") }
        XCTAssertEqual(child.map(\.value), [.redacted, .redacted])
        XCTAssertEqual(fields[2].value, .number("4"))
    }

    func testInvalidAndExceededBoundsHaveExplicitReason() {
        for data in [Data("invalid".utf8), Data(repeating: 32, count: 262_145),
                     Data((String(repeating: "[", count: 34) + "0" + String(repeating: "]", count: 34)).utf8),
                     Data(("[" + Array(repeating: "0", count: 10_001).joined(separator: ",") + "]").utf8)] {
            let document = SourceDocument(data: data)
            XCTAssertNil(document.root)
            XCTAssertNotNil(document.unavailableReason)
        }
    }

    func testEscapedStringsAndUTF8BOM() {
        let bytes = Data([239, 187, 191]) + Data(#"{"label":"a\"b\\c","empty":[],"object":{}}"#.utf8)
        let document = SourceDocument(data: bytes)
        guard case .object(let fields) = document.root else { return XCTFail("Expected object") }
        XCTAssertEqual(fields[0].value, .string("a\"b\\c"))
        XCTAssertEqual(fields[1].value, .array([]))
        XCTAssertEqual(fields[2].value, .object([]))
        let utf16 = SourceDocument(data: "{\"value\":1}".data(using: .utf16)!)
        XCTAssertNil(utf16.root)
        XCTAssertNotNil(utf16.unavailableReason)
    }

    func testCredentialNamesCannotBeProjectedIntoSummary() {
        var source = OperationalSource.sampleStats
        source.fields = [.init(key: "api_key", label: "Key", kind: .text)]
        let data = Data(#"{"state":"Fresh","age":"0s","api_key":"synthetic-secret"}"#.utf8)
        let snapshot = OperationalSnapshots.decode(data, source: source, now: Date())
        guard case .statistics(let fields) = snapshot.value else { return XCTFail("Expected statistics") }
        XCTAssertEqual(fields.first?.value, .missing)
    }

    func testCustomAPIPreservesUnselectedDataThroughSeriesAndFailure() {
        let data = Data(#"{"state":"Fresh","age":"0s","pending":0,"disk_free_mb":1200,"unknown":{"rows":[false,null,9007199254740993]},"api_key":"synthetic-secret"}"#.utf8)
        var source = OperationalSource.sampleStats
        source.presentation = .timeSeries
        let now = Date(timeIntervalSince1970: 10000)
        let decoded = OperationalSnapshots.decode(data, source: source, now: now)
        XCTAssertEqual(decoded.sourceDocument, SourceDocument(data: data))
        guard case .object(let fields) = decoded.sourceDocument?.root else { return XCTFail("Missing source fields") }
        XCTAssertEqual(fields.map(\.name), ["state", "age", "pending", "disk_free_mb", "unknown", "api_key"])
        XCTAssertEqual(fields.last?.value, .redacted)
        var history = ObservedTimeSeries(source: source)
        let observed = history.ingest(decoded, now: now)
        XCTAssertEqual(observed.sourceDocument, decoded.sourceDocument)
        XCTAssertEqual(observed.failing(.unavailable).sourceDocument, decoded.sourceDocument)
    }

    func testFailurePreservesDocumentButNewValueDoesNotReuseIt() {
        let document = SourceDocument(data: Data(#"{"value":0}"#.utf8))
        let snapshot = WidgetSnapshot(config: .init(id: "x", title: "X", family: .statistics, source: "Synthetic"), value: .statistics([]), sampledAt: Date(), sourceDocument: document)
        XCTAssertEqual(snapshot.failing(.unavailable).sourceDocument, document)
        XCTAssertNil(snapshot.refreshed(value: .statistics([]), sampledAt: Date()).sourceDocument)
    }
}
