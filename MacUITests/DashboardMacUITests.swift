import XCTest

final class DashboardMacUITests: XCTestCase {
    @MainActor
    func testFixtureHistoryDetailsAndBackNavigation() {
        let app = launchFixtures()
        let host = app.buttons["host-fixture-0"]
        reveal(host, in: app)
        host.click()
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["CPU & memory • Latest 30 samples"].exists)
        let details = app.buttons["detailed-metrics"]
        reveal(details, in: app)
        details.click()
        XCTAssertTrue(app.staticTexts["DEMO DETAILS • Sample data"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "detail-metric-picker").firstMatch.exists)
        capture("mac-fixture-details")
        goBack(app)
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        goBack(app)
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["DEMO HISTORY"].exists)
    }

    @MainActor
    func testPrivacyAndConfigurationNavigation() {
        let app = launchFixtures()
        let about = app.buttons["about-privacy"]
        reveal(about, in: app)
        about.click()
        XCTAssertTrue(app.staticTexts["Credentials and connections"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "It does not stop Homepage requests.")).firstMatch.exists)
        let closeAbout = app.buttons["about-close"]
        reveal(closeAbout, in: app)
        closeAbout.click()
        XCTAssertFalse(app.staticTexts["Credentials and connections"].waitForExistence(timeout: 1))

        let configure = app.buttons["configure-dashboard"]
        reveal(configure, in: app)
        configure.click()
        XCTAssertTrue(app.staticTexts["Dashboard configuration"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["configuration-saved-title"].label.contains("At a glance"))
        let metrics = app.buttons["configure-host-metrics"]
        reveal(metrics, in: app)
        metrics.click()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "metric-visibility-computers-memory").firstMatch.waitForExistence(timeout: 5))
        let closeMetrics = app.buttons["metric-visibility-close"]
        reveal(closeMetrics, in: app)
        closeMetrics.click()
        XCTAssertTrue(app.staticTexts["Dashboard configuration"].waitForExistence(timeout: 5))
        capture("mac-configuration")
        let closeConfiguration = app.buttons["configuration-close"]
        reveal(closeConfiguration, in: app)
        closeConfiguration.click()
        XCTAssertTrue(app.buttons["configure-dashboard"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Dashboard configuration"].exists)
    }

    @MainActor
    private func launchFixtures() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // NSArgumentDomain overrides saved Data values for this process only.
        // Neither test writes configuration or imports any network source.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-dashboard.configuration.v1", "fixture-only",
                               "-dashboard.deployment.v1", "fixture-only"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let scroll = app.sheets.firstMatch.exists
            ? app.sheets.firstMatch.scrollViews.firstMatch
            : app.windows.firstMatch.scrollViews.firstMatch
        for _ in 0..<12 where !element.isHittable {
            guard scroll.exists else { break }
            scroll.scroll(byDeltaX: 0, deltaY: -250)
        }
        XCTAssertTrue(element.isHittable, "Expected visible control: \(element.identifier)")
    }

    @MainActor
    private func goBack(_ app: XCUIApplication) {
        // Native NavigationStack toolbar uses the system Back action on macOS.
        let back = app.buttons.matching(NSPredicate(format: "label == 'Back' OR label BEGINSWITH 'Back to'")).firstMatch
        if back.exists && back.isHittable { back.click() }
        else { app.typeKey("[", modifierFlags: .command) }
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
