import XCTest
@testable import DashboardCore

final class HomarrBoardTests: XCTestCase {
    private let board = #"{"id":"home","name":"home","pageTitle":"Living room","layouts":[{"id":"base","role":"base","columnCount":6}],"items":[{"id":"stats","kind":"stats","advancedOptions":{"title":"Library","customCssClasses":["secret"]},"layouts":[{"layoutId":"base","sectionId":"root","xOffset":0,"yOffset":0}],"options":{"entries":[{"id":"count","integrationId":"books","metric":"totalAudiobooks","label":"Books","hidden":false,"compact":true},{"id":"hidden","integrationId":"books","metric":"activeSessions","label":"Hide","hidden":true,"compact":false}]}},{"id":"custom","kind":"custom","advancedOptions":{"title":"Custom"},"layouts":[{"layoutId":"base","sectionId":"root","xOffset":1,"yOffset":0}],"options":{"script":"secret-script","token":"secret-token"}}]}"#
    func testMalformedBoardBoundsAndPlacementsAreRejected() throws {
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(board.utf8)) as? [String: Any])
        let items = try XCTUnwrap(original["items"] as? [[String: Any]])
        let layouts = try XCTUnwrap(original["layouts"] as? [[String: Any]])
        var cases: [[String: Any]] = []
        var candidate = original; candidate["layouts"] = layouts + layouts; cases.append(candidate)
        candidate = original; candidate["layouts"] = []; cases.append(candidate)
        candidate = original; candidate["items"] = Array(repeating: items[0], count: 33); cases.append(candidate)
        for key in ["xOffset", "yOffset"] {
            var item = items[0]
            var placement = try XCTUnwrap(item["layouts"] as? [[String: Any]])
            placement[0][key] = -1; item["layouts"] = placement
            candidate = original; candidate["items"] = [item]; cases.append(candidate)
        }
        var missingPlacement = items[0]; missingPlacement["layouts"] = []
        candidate = original; candidate["items"] = [missingPlacement]; cases.append(candidate)
        for input in cases {
            XCTAssertThrowsError(try HomarrBoardImporter.decode(JSONSerialization.data(withJSONObject: input)))
        }
        XCTAssertThrowsError(try HomarrBoardImporter.decode(Data(repeating: 32, count: DashboardConfiguration.maximumBytes + 1)))
    }
    func testBlankTitleAndLabelFallbackPreserveBinding() throws {
        let input = board.replacingOccurrences(of: "Living room", with: "").replacingOccurrences(of: "Books", with: "")
        let config = try HomarrBoardImporter.decode(Data(input.utf8))
        XCTAssertEqual(config.title, "home")
        XCTAssertNil(config.cards[0].binding.fieldLabels)
        XCTAssertEqual(config.cards[0].binding.fieldKeys, ["totalAudiobooks"])
    }
    func testInvalidVisibleStatisticIdentityIsRejected() {
        for (key, value) in [("integrationId", "books"), ("metric", "totalAudiobooks"), ("id", "count")] {
            let input = board.replacingOccurrences(of: "\"\(key)\":\"\(value)\"", with: "\"\(key)\":\"\"")
            XCTAssertThrowsError(try HomarrBoardImporter.decode(Data(input.utf8)))
        }
        let duplicate = board.replacingOccurrences(of: "\"id\":\"hidden\"", with: "\"id\":\"count\"")
        XCTAssertThrowsError(try HomarrBoardImporter.decode(Data(duplicate.utf8)))
    }
    func testImportPreservesSupportedBindingsAndDropsExecutableOrSecretFields() throws {
        let config = try HomarrBoardImporter.decode(Data(board.utf8))
        XCTAssertEqual(config.title, "Living room")
        XCTAssertEqual(config.cards.count, 2)
        XCTAssertEqual(config.cards[0].binding.source, "homarr:books")
        XCTAssertEqual(config.cards[0].binding.fieldKeys, ["totalAudiobooks"])
        XCTAssertEqual(config.cards[0].binding.fieldLabels, ["totalAudiobooks":"Books"])
        XCTAssertEqual(config.cards[0].compact, true)
        XCTAssertEqual(config.cards[1].type, "homarr:custom")
        let encoded = String(decoding: try config.encoded(), as: UTF8.self)
        XCTAssertFalse(encoded.contains("secret"))
    }
    @MainActor func testInvalidImportedBoardKeepsLastGoodConfiguration() throws {
        let defaults = UserDefaults(suiteName: "board-test-\(UUID().uuidString)")!
        let store = ConfigurationStore(defaults: defaults, policy: .development)
        XCTAssertTrue(store.apply(Data(board.utf8)))
        let good = store.configuration
        XCTAssertFalse(store.apply(Data(board.replacingOccurrences(of: "\"layoutId\":\"base\"", with: "\"layoutId\":\"missing\"").utf8)))
        XCTAssertEqual(store.configuration, good)
        XCTAssertEqual(ConfigurationStore(defaults: defaults).configuration, good)
    }
    func testDuplicateItemAndUnknownVersionAreRejected() {
        XCTAssertThrowsError(try HomarrBoardImporter.decode(Data(board.replacingOccurrences(of: "\"id\":\"custom\"", with: "\"id\":\"stats\"").utf8)))
        XCTAssertThrowsError(try HomarrBoardImporter.decode(Data(#"{"version":99,"items":[],"layouts":[],"name":"bad"}"#.utf8)))
    }
    func testOutOfRangeColumnCountsAreRejected() {
        for count in [0, -1, 65, Int.max] {
            let input = board.replacingOccurrences(of: "\"columnCount\":6", with: "\"columnCount\":\(count)")
            XCTAssertThrowsError(try HomarrBoardImporter.decode(Data(input.utf8)))
        }
    }
    func testUnknownWidgetOptionsDoNotUseStatisticsSchema() throws {
        let input = board.replacingOccurrences(of: "\"script\":\"secret-script\"", with: "\"entries\":{\"unrelated\":true}")
        let config = try HomarrBoardImporter.decode(Data(input.utf8))
        XCTAssertEqual(config.cards.count, 2)
        XCTAssertEqual(config.cards[1].type, "homarr:custom")
        XCTAssertEqual(config.cards[1].binding.source, "homarr:unresolved")
        XCTAssertFalse(String(decoding: try config.encoded(), as: UTF8.self).contains("unrelated"))
    }

    func testMalformedStatisticsOptionsStillRejectBoard() {
        let input = board.replacingOccurrences(of: "\"entries\":[", with: "\"entries\":{},\"ignored\":[")
        XCTAssertThrowsError(try HomarrBoardImporter.decode(Data(input.utf8)))
    }

}
