import XCTest
@testable import DashboardCore

final class SourceFieldCatalogTests: XCTestCase {
    private func document(_ text: String) -> SourceDocument { SourceDocument(data: Data(text.utf8)) }

    func testTypedPathsRoundTripAndDoNotConfuseKeysWithIndexes() throws {
        let key = try SourceFieldPath(components: [.key("a/b~c"), .key("0"), .key("")])
        let index = try SourceFieldPath(components: [.key("a/b~c"), .index(0), .key("")])
        XCTAssertNotEqual(key, index)
        XCTAssertEqual(try JSONDecoder().decode(SourceFieldPath.self, from: JSONEncoder().encode(key)), key)
        let source = document(#"{"a/b~c":{"0":{"":42}}}"#)
        XCTAssertEqual(key.resolve(in: source), .value(.number("42")))
        XCTAssertEqual(index.resolve(in: source), .unavailable(.typeMismatch))
    }

    func testCatalogRetainsHierarchyAndDistinctAvailabilityWithoutValues() throws {
        let source = document(#"{"items":[{"value":0},false,null],"password":"secret-value","empty":{},"text":"private-content"}"#)
        let catalog = SourceFieldCatalog(document: source)
        let root = try XCTUnwrap(catalog.root)
        XCTAssertEqual(root.children.map(\.name), ["items", "password", "empty", "text"])
        XCTAssertEqual(root.children[0].children.map(\.type), [.object, .boolean, .null])
        XCTAssertEqual(root.children[0].children[2].availability, .null)
        XCTAssertEqual(root.children[1].availability, .redacted)
        XCTAssertFalse(root.children[1].isSelectable)
        XCTAssertTrue(root.children[3].isSelectable)
        XCTAssertEqual(root.children[2].children, [])
        let leaf = root.children[0].children[0].children[0]
        XCTAssertEqual(leaf.path?.resolve(in: source), .value(.number("0")))
        XCTAssertNil(leaf.unit)
        XCTAssertFalse(String(reflecting: catalog).contains("private-content"))
        XCTAssertFalse(String(reflecting: catalog).contains("secret-value"))
        let secretPath = try SourceFieldPath(components: [.key("password")])
        XCTAssertEqual(secretPath.resolve(in: source), .unavailable(.redacted))
        XCTAssertTrue(leaf.path?.isPositional == true)
    }

    func testUnitsAreOnlyExplicitAndObjectOrderDoesNotChangeResolution() throws {
        let path = try SourceFieldPath(components: [.key("cpu_percent")])
        let first = document(#"{"cpu_percent":12,"other":5}"#)
        XCTAssertNil(SourceFieldCatalog(document: first).root?.children[0].unit)
        XCTAssertEqual(SourceFieldCatalog(document: first, units: [path: "%"]).root?.children[0].unit, "%")
        XCTAssertEqual(path.resolve(in: document(#"{"other":8,"cpu_percent":0}"#)), .value(.number("0")))
        XCTAssertEqual(path.resolve(in: document(#"{"other":8}"#)), .unavailable(.missing))
        XCTAssertEqual(path.resolve(in: document(#"{"cpu_percent":null}"#)), .value(.null))
    }

    func testDuplicateKeyBranchesRemainVisibleButCannotBeSelected() throws {
        let source = document(#"{"same":{"nested":1},"same":{"nested":2}}"#)
        let root = try XCTUnwrap(SourceFieldCatalog(document: source).root)
        XCTAssertEqual(root.children.count, 2)
        for child in root.children {
            XCTAssertNil(child.path)
            XCTAssertEqual(child.availability, .ambiguous)
            XCTAssertNil(child.children[0].path)
            XCTAssertFalse(child.children[0].isSelectable)
        }
        let path = try SourceFieldPath(components: [.key("same"), .key("nested")])
        XCTAssertEqual(path.resolve(in: source), .unavailable(.ambiguous))
    }

    func testInvalidPathsAndUnavailableDocumentAreExplicit() throws {
        XCTAssertThrowsError(try SourceFieldPath(components: [.index(-1)]))
        XCTAssertThrowsError(try SourceFieldPath(components: Array(repeating: .key("x"), count: 33)))
        XCTAssertThrowsError(try JSONDecoder().decode(SourceFieldPath.self, from: Data(#"{"components":[{"index":-1}]}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(SourceFieldPath.self, from: Data(#"{"components":[{"key":"x","index":0}]}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(SourceFieldPath.self, from: Data(#"{"components":[],"expression":"arbitrary"}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(SourceFieldPath.self, from: Data(#"{"components":[{"expression":"arbitrary"}]}"#.utf8)))
        XCTAssertThrowsError(try SourceFieldPath(components: [.key(String(repeating: "x", count: 262_145))]))
        let invalid = document("invalid")
        XCTAssertNil(SourceFieldCatalog(document: invalid).root)
        XCTAssertNotNil(SourceFieldCatalog(document: invalid).unavailableReason)
        XCTAssertEqual(try SourceFieldPath(components: []).resolve(in: invalid), .unavailable(.documentUnavailable))
    }
}
