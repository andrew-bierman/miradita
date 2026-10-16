import XCTest
import Foundation
@testable import DashboardCore

final class DensityConfigurationTests: XCTestCase {
    func testLegacyCompactMigratesOnCanonicalSave() throws {
        let input = Data(#"{"version":1,"title":"Old board","columns":2,"cards":[{"id":"hosts","type":"hosts","compact":true,"binding":{"source":"beszel"}}]}"#.utf8)
        let board = try DashboardConfiguration.decode(input)
        XCTAssertEqual(board.cards[0].presentationDensity, .compact)
        let saved = try board.encoded()
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        let card = try XCTUnwrap((object["cards"] as? [[String: Any]])?.first)
        XCTAssertNil(card["compact"])
        XCTAssertEqual(card["density"] as? String, "compact")
        XCTAssertEqual(try DashboardConfiguration.decode(saved).cards[0].presentationDensity, .compact)
    }
    func testTypedDensityOverridesLegacyAndPreservesUnknownProvider() throws {
        let card = DashboardConfiguration.Card(id: "new", type: "future", binding: .init(source: "future:source"), compact: true, density: .detailed)
        let board = DashboardConfiguration(title: "New board", cards: [card])
        let decoded = try DashboardConfiguration.decode(board.encoded())
        XCTAssertEqual(decoded, board)
        XCTAssertEqual(decoded.cards[0].presentationDensity, .detailed)
        XCTAssertEqual(decoded.cards[0].binding.source, "future:source")
        XCTAssertEqual(DashboardConfiguration.standard.cards[0].presentationDensity, .standard)
    }
    func testExampleBoardUsesOnlyGenericOfflineBindings() {
        XCTAssertEqual(DashboardConfiguration.showcase.cards.map(\.binding.source), ["beszel", "demo:audiobookshelf", "demo:jellyfin", "demo:services"])
    }
    func testUnknownDensityFailsValidation() {
        let input = Data(#"{"version":1,"title":"Bad","columns":2,"cards":[{"id":"hosts","type":"hosts","density":"huge","binding":{"source":"beszel"}}]}"#.utf8)
        XCTAssertThrowsError(try DashboardConfiguration.decode(input))
    }
}
