import XCTest

/// Opt-in verification of an externally configured board. No credentials or live values are baked in.
final class KitchenSinkUITests: XCTestCase {
    private struct Expectations: Decodable {
        struct Card: Decodable {
            let accessibilityID: String
            let expectedText: String
            let detailID: String?
            let detailText: String?
            let expectedState: String?
            let minimumSeriesSamples: Int?
            let absentText: [String]?
        }
        let title: String
        let provenance: String?
        let cards: [Card]
    }
    @MainActor func testEveryConfiguredCardOpensAndReturnsWithRemoteFocus() throws {
        guard let json = ProcessInfo.processInfo.environment["PERCH_KITCHEN_SINK_EXPECTATIONS"] else {
            throw XCTSkip("Provide externally verified kitchen-sink card expectations to run this board navigation test.")
        }
        let expected = try JSONDecoder().decode(Expectations.self, from: Data(json.utf8))
        XCTAssertFalse(expected.title.isEmpty)
        XCTAssertFalse(expected.cards.isEmpty)
        XCTAssertLessThanOrEqual(expected.cards.count, 64)
        XCTAssertEqual(Set(expected.cards.map(\.accessibilityID)).count, expected.cards.count)
        continueAfterFailure = false
        let app = XCUIApplication()
        ScreenshotLaunchConfiguration.apply(to: app)
        app.launch()
        XCTAssertTrue(app.staticTexts[expected.title].waitForExistence(timeout: 20), "Install the desired layout before running; this test preserves its configuration")
        for (index, spec) in expected.cards.enumerated() {
            XCTAssertFalse(spec.accessibilityID.isEmpty)
            XCTAssertFalse(spec.expectedText.isEmpty)
            XCTAssertTrue(spec.detailID != nil || spec.detailText != nil)
            let card = app.descendants(matching: .any).matching(identifier: spec.accessibilityID).firstMatch
            focus(card, in: app)
            let content = card.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", spec.expectedText)).firstMatch
            XCTAssertTrue(card.label.contains(spec.expectedText) || content.waitForExistence(timeout: 10), "Expected state for \(spec.accessibilityID)")
            for text in spec.absentText ?? [] { assertAbsent(text, in: card) }
            if let state = spec.expectedState { assertContains(state, in: card) }
            if let provenance = expected.provenance { assertFixtureProvenance(provenance, in: card) }
            if let minimum = spec.minimumSeriesSamples {
                XCTAssertGreaterThanOrEqual(minimum, 2)
                let enough = NSPredicate(format: "value.intValue >= %d", minimum)
                let observations = XCTNSPredicateExpectation(predicate: enough, object: card)
                XCTAssertEqual(XCTWaiter.wait(for: [observations], timeout: 40), .completed, "Wait on the updating dashboard for actual polled observations before opening its snapshot")
            }
            capture("kitchen-card-\(index)")
            XCUIRemote.shared.press(.select)
            if let id = spec.detailID {
                XCTAssertTrue(app.descendants(matching: .any).matching(identifier: id).firstMatch.waitForExistence(timeout: 5))
            }
            if let text = spec.detailText { XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5)) }
            if let provenance = expected.provenance {
                let detail = spec.detailID.map { app.descendants(matching: .any).matching(identifier: $0).firstMatch } ?? app
                assertFixtureProvenance(provenance, in: detail)
                for text in spec.absentText ?? [] { assertAbsent(text, in: detail) }
            }
            if let minimum = spec.minimumSeriesSamples {
                let series = app.descendants(matching: .any).matching(identifier: "time-series-sample").firstMatch
                XCTAssertTrue(series.waitForExistence(timeout: 5))
                XCTAssertGreaterThanOrEqual(Int(series.value as? String ?? "") ?? 0, minimum)
            }
            capture("kitchen-detail-\(index)")
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertTrue(card.wait(for: \.hasFocus, toEqual: true, timeout: 5), "Returning restores focus to the opened card")
        }
        XCUIRemote.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.staticTexts[expected.title].waitForExistence(timeout: 10))
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts[expected.title].waitForExistence(timeout: 15), "Board survives relaunch without a test import")
        let first = app.descendants(matching: .any).matching(identifier: expected.cards[0].accessibilityID).firstMatch
        focus(first, in: app)
        capture("kitchen-relaunched")
    }
    @MainActor private func assertAbsent(_ text: String, in element: XCUIElement) {
        XCTAssertFalse(element.label.contains(text), "Unexpected state: \(text)")
        XCTAssertFalse(element.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists, "Unexpected state: \(text)")
    }
    @MainActor private func assertContains(_ text: String, in element: XCUIElement) {
        let match = element.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(element.label.contains(text) || match.waitForExistence(timeout: 5), "Expected visible text: \(text)")
    }
    @MainActor private func assertFixtureProvenance(_ label: String, in element: XCUIElement) {
        XCTAssertTrue(["DEMO DATA", "TEST FIXTURE"].contains(label), "Fixture expectations must name a fixture marker")
        assertContains(label, in: element)
        XCTAssertFalse(element.label.contains("LIVE SOURCE"))
        XCTAssertFalse(element.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "LIVE SOURCE")).firstMatch.exists)
    }
    @MainActor private func focus(_ target: XCUIElement, in app: XCUIApplication) {
        if target.exists && target.hasFocus { return }
        for _ in 0..<24 { XCUIRemote.shared.press(.up) }
        for _ in 0..<4 { XCUIRemote.shared.press(.left) }
        for _ in 0..<36 {
            for _ in 0..<4 { XCUIRemote.shared.press(.left) }
            for column in 0..<4 {
                if target.exists && target.hasFocus { return }
                if column < 3 { XCUIRemote.shared.press(.right) }
            }
            for _ in 0..<4 { XCUIRemote.shared.press(.left) }
            XCUIRemote.shared.press(.down)
        }
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "kitchen-focus-failure"; tree.lifetime = .keepAlways; add(tree)
        XCTFail("Configured card must be reachable with the remote: \(target.identifier)")
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
