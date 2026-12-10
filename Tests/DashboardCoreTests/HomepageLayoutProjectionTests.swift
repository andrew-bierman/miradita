import XCTest
@testable import DashboardCore

final class HomepageLayoutProjectionTests: XCTestCase {
    func testTopLevelNameAndNestedAncestryRemainDistinct() throws {
        let first = try HomepageLayoutProjection.group(names: ["Computers"], indices: [0])
        XCTAssertEqual(first.title, "Computers")
        XCTAssertNil(first.titleNotice)
        let nested = try HomepageLayoutProjection.group(names: ["Home", "Services"], indices: [0, 2])
        let other = try HomepageLayoutProjection.group(names: ["Work", "Services"], indices: [1, 2])
        XCTAssertEqual(nested.title, "Home / Services")
        XCTAssertNotEqual(nested.title, other.title)
        XCTAssertEqual(nested.sourcePath.components, [.index(0), .key("groups"), .index(2)])
        XCTAssertNotEqual(nested.sourcePath, other.sourcePath)
    }

    func testLongBreadcrumbKeepsLeafAndExactPathWithoutTruncatingIdentity() throws {
        let result = try HomepageLayoutProjection.group(names: [String(repeating: "🏠", count: 120), "Workers"], indices: [4, 0])
        XCTAssertEqual(result.title, "Workers")
        XCTAssertNotNil(result.titleNotice)
        XCTAssertEqual(result.sourcePath.components, [.index(4), .key("groups"), .index(0)])
        XCTAssertThrowsError(try HomepageLayoutProjection.group(names: [String(repeating: "x", count: 121)], indices: [0]))
        XCTAssertThrowsError(try HomepageLayoutProjection.group(names: ["A"], indices: [0, 1]))
        XCTAssertThrowsError(try HomepageLayoutProjection.group(names: ["A"], indices: [-1]))
    }

    func testNonRenderingAncestorNamesDoNotRejectValidChild() throws {
        for parent in ["", String(repeating: "a", count: 121)] {
            let data = try JSONSerialization.data(withJSONObject: [["name": parent, "services": [], "groups": [["name": "Valid", "services": [["name": "Link"]]]]]])
            let config = try OperationalClient.decodeConfiguredBoard(data, deployment: .empty)
            XCTAssertEqual(config.sections?.last?.title, "Valid")
            XCTAssertEqual(config.sections?.last?.sourcePath?.components, [.index(0), .key("groups"), .index(0)])
            XCTAssertNotNil(try HomepageLayoutProjection.group(names: [parent, "Valid"], indices: [0, 0]).titleNotice)
        }
    }

    func testImportPreservesDepthFirstOrderAndPersistsTypedAncestry() throws {
        let data = Data(#"[{"name":"Home","services":[{"name":"First"}],"groups":[{"name":"Services","services":[{"name":"Second"}]}]},{"name":"Work","services":[],"groups":[{"name":"Services","services":[{"name":"Third"}]}]}]"#.utf8)
        let config = try OperationalClient.decodeConfiguredBoard(data, deployment: .init(sources: []))
        XCTAssertEqual(config.cards.dropFirst().map(\.title), ["First", "Second", "Third"])
        XCTAssertEqual(config.sections?.map(\.title), ["Computers", "Home", "Home / Services", "Work / Services"])
        let restored = try DashboardConfiguration.decode(config.encoded())
        let section = try XCTUnwrap(restored.sections?.last)
        XCTAssertEqual(section.sourcePath?.components, [.index(1), .key("groups"), .index(0)])
        let resolution = try XCTUnwrap(section.sourcePath).resolve(in: SourceDocument(data: data))
        guard case .value(.object) = resolution else { return XCTFail("Ancestry must locate the imported group") }
        XCTAssertNil(restored.sections?.first?.sourcePath)
    }
}
