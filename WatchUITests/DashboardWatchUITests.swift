import XCTest

/// Fixture-only acceptance attempts. Requires a supported watchOS UI-test runner;
/// presence of this source alone is not execution or coverage evidence.
final class DashboardWatchUITests: XCTestCase {
    @MainActor
    func testFixtureDetailAndBack() {
        let app = launchFixtures()
        let host = app.buttons["watch-host-fixture-0"]
        reveal(host, in: app)
        host.tap()
        let hierarchy = XCTAttachment(string: app.debugDescription)
        hierarchy.name = "watch-detail-accessibility"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        // watchOS exposes LabeledContent as an accessible metric cell.
        let cpu = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "CPU,")).firstMatch
        reveal(cpu, in: app)
        XCTAssertEqual(cpu.label, "CPU, 23%")
        let memory = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "Memory,")).firstMatch
        reveal(memory, in: app)
        XCTAssertEqual(memory.label, "Memory, 42%")
        let history = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "CPU history,")).firstMatch
        reveal(history, in: app)
        XCTAssertTrue(history.label.contains("reported samples"))
        capture("watch-fixture-history")
        back(app)
        reveal(host, in: app)
        XCTAssertTrue(host.isHittable)
    }

    @MainActor
    func testEmptyAndConnectionErrorRecoverToHealthy() {
        let app = launchFixtures()
        selectScene("No hosts", in: app)
        XCTAssertTrue(app.staticTexts["No hosts in this demo scene"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["watch-host-fixture-0"].exists)
        selectScene("Connection error", in: app)
        reveal(app.staticTexts["Simulated connection error"], in: app)
        XCTAssertTrue(app.staticTexts["Simulated connection error"].exists)
        selectScene("Healthy", in: app)
        let host = app.buttons["watch-host-fixture-0"]
        reveal(host, in: app)
        XCTAssertTrue(host.isHittable)
        XCTAssertFalse(app.staticTexts["Simulated connection error"].exists)
        XCTAssertFalse(app.staticTexts["No hosts in this demo scene"].exists)
        capture("watch-fixture-recovery")
    }

    @MainActor
    private func launchFixtures() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Sample data only"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func selectScene(_ name: String, in app: XCUIApplication) {
        let scenes = app.buttons["Demo scenes"]
        reveal(scenes, in: app)
        scenes.tap()
        let choice = app.buttons[name]
        reveal(choice, in: app)
        choice.tap()
        XCTAssertTrue(app.navigationBars["Miradita"].waitForExistence(timeout: 5))
        // Return to list top to inspect the selected scene's result.
        for _ in 0..<5 { app.swipeDown() }
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        let lower = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let upper = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        // Short held drags avoid flinging past intermediate Watch metric rows.
        for _ in 0..<24 where !element.isHittable {
            lower.press(forDuration: 0.15, thenDragTo: upper)
        }
        if !element.isHittable {
            for _ in 0..<24 where !element.isHittable {
                upper.press(forDuration: 0.15, thenDragTo: lower)
            }
        }
        if !element.isHittable {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "watch-reveal-failure-accessibility"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }
        XCTAssertTrue(element.isHittable, "Expected visible Watch control: \(element.identifier)")
    }

    @MainActor
    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
