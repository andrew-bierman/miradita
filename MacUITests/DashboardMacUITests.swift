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
        let settings = app.buttons["dashboard-settings-open"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()
        let about = app.buttons["settings-about"]
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        reveal(about, in: app)
        about.click()
        XCTAssertTrue(app.staticTexts["Credentials and connections"].waitForExistence(timeout: 5))
        let homepageNotice = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "It does not stop Homepage requests.", "It does not stop Homepage requests.")).firstMatch
        XCTAssertTrue(homepageNotice.exists)
        let closeAbout = app.buttons["about-close"]
        reveal(closeAbout, in: app)
        closeAbout.click()
        XCTAssertFalse(app.staticTexts["Credentials and connections"].waitForExistence(timeout: 2))

        let configure = app.buttons["settings-advanced"]
        XCTAssertTrue(configure.waitForExistence(timeout: 5))
        reveal(configure, in: app)
        configure.click()
        XCTAssertTrue(app.staticTexts["Dashboard setup"].waitForExistence(timeout: 5))
        let savedTitle = app.staticTexts["configuration-saved-title"]
        XCTAssertTrue(((savedTitle.value as? String) ?? savedTitle.label).contains("At a glance"))
        let metrics = app.buttons["configure-host-metrics"]
        reveal(metrics, in: app)
        metrics.click()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "metric-visibility-computers-memory").firstMatch.waitForExistence(timeout: 5))
        let closeMetrics = app.buttons["metric-visibility-close"]
        reveal(closeMetrics, in: app)
        closeMetrics.click()
        XCTAssertTrue(app.staticTexts["Dashboard setup"].waitForExistence(timeout: 5))
        capture("mac-configuration")
        let closeConfiguration = app.buttons["configuration-close"]
        reveal(closeConfiguration, in: app)
        closeConfiguration.click()
        let closeSettings = app.buttons["settings-close"]
        XCTAssertTrue(closeSettings.waitForExistence(timeout: 5))
        closeSettings.click()
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testKeyboardReachesTheComputerThatNeedsAttentionAndReturns() {
        let app = launchFixtures(extra: ["--demo-scene", "Host down"])
        let sidebar = app.descendants(matching: .any).matching(identifier: "sidebar-attention").firstMatch
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5))
        // Give the sidebar focus once, then use only the keyboard.
        app.outlines.firstMatch.staticTexts["At a glance"].firstMatch.click()
        app.typeKey(.downArrow, modifierFlags: [])
        let row = app.descendants(matching: .any).matching(identifier: "attention-host-fixture-1").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Down must select Attention in the sidebar")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Critical", "Workstation")).firstMatch.exists)
        capture("mac-attention")
        app.typeKey(.tab, modifierFlags: [])
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5), "Return must open the selected computer")
        app.typeKey("[", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSettingsAndAboutActionsStayReachableWhileScrolling() {
        let app = launchFixtures()
        openSettings(app)
        let done = app.buttons["settings-close"]
        waitUntilHittable(done, "Done must be reachable when Settings opens")
        let about = app.buttons["settings-about"]
        reveal(about, in: app)
        XCTAssertTrue(done.isHittable, "Done must stay reachable after scrolling Settings")
        about.click()
        let close = app.buttons["about-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        waitUntilHittable(close, "Close must be reachable when About opens")
        let last = app.staticTexts["about-last-section"]
        reveal(last, in: app)
        XCTAssertTrue(close.isHittable, "Close must stay reachable after scrolling About")
        close.click()
        XCTAssertTrue(close.wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertTrue(done.waitForExistence(timeout: 5), "Close must return to Settings")
        done.click()
        XCTAssertTrue(done.wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertTrue(app.buttons["host-fixture-0"].exists)
    }

    @MainActor
    func testLayoutEditorToolbarOpensOptionsAndCancelDiscardsDraft() {
        let app = launchFixtures()
        openSettings(app)
        let paging = app.buttons["layout-screen-paging"]
        openGridOptions(app)
        let original = paging.value as? String
        XCTAssertTrue(["On", "Off"].contains(original), "Fit pages to screen must expose its state")
        paging.click()
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", original == "On" ? "Off" : "On"), object: paging)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed, "The draft must take the change")
        cancelLayoutEditor(app)
        openGridOptions(app)
        XCTAssertEqual(paging.value as? String, original, "Cancel must discard the layout draft")
        cancelLayoutEditor(app)
        app.buttons["settings-close"].click()
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 5))
    }

    /// Waits out sheet and push transitions without ever scrolling to the control.
    @MainActor
    private func waitUntilHittable(_ element: XCUIElement, _ message: String) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed, message)
    }

    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        let settings = app.buttons["dashboard-settings-open"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings-close"].waitForExistence(timeout: 5))
    }

    /// Opens the editor from Settings; the draft is only ever canceled, so nothing is saved.
    @MainActor
    private func openGridOptions(_ app: XCUIApplication) {
        let layout = app.buttons["settings-layout"]
        XCTAssertTrue(layout.waitForExistence(timeout: 5))
        reveal(layout, in: app)
        layout.click()
        let options = app.buttons["layout-grid-options"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        for identifier in ["layout-cancel", "layout-save", "layout-grid-options"] {
            waitUntilHittable(app.buttons[identifier], "\(identifier) must be reachable without scrolling")
        }
        options.click()
        XCTAssertTrue(app.buttons["layout-screen-paging"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func cancelLayoutEditor(_ app: XCUIApplication) {
        let close = app.buttons["layout-grid-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        waitUntilHittable(close, "Grid options Done must be reachable without scrolling")
        close.click()
        XCTAssertTrue(close.wait(for: \.exists, toEqual: false, timeout: 5))
        let cancel = app.buttons["layout-cancel"]
        waitUntilHittable(cancel, "Cancel must be reachable after Grid options closes")
        cancel.click()
        XCTAssertTrue(cancel.wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertTrue(app.buttons["settings-close"].waitForExistence(timeout: 5), "Cancel must return to Settings")
    }

    /// A screen that asks for more width than the Settings sheet has is clipped on both sides.
    @MainActor
    func testSettingsScreensFitTheSheet() {
        let app = launchFixtures()
        let settings = app.buttons["dashboard-settings-open"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()
        let sheet = app.sheets.firstMatch
        for route in ["settings-sources", "settings-metrics", "settings-advanced", "settings-about"] {
            let row = app.buttons[route]
            XCTAssertTrue(row.waitForExistence(timeout: 5), route)
            reveal(row, in: app)
            row.click()
            XCTAssertTrue(row.wait(for: \.exists, toEqual: false, timeout: 5), route)
            for text in sheet.staticTexts.allElementsBoundByIndex where text.exists && text.frame.width > 0 {
                XCTAssertGreaterThanOrEqual(text.frame.minX, sheet.frame.minX, "\(route): \(text.value ?? text.label)")
                XCTAssertLessThanOrEqual(text.frame.maxX, sheet.frame.maxX, "\(route): \(text.value ?? text.label)")
            }
            capture("mac-" + route)
            goBack(app)
        }
    }

    @MainActor
    private func launchFixtures(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // NSArgumentDomain overrides saved Data values for this process only.
        // No test saves configuration or imports any network source.
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-dashboard.configuration.v1", "fixture-only",
                               "-dashboard.deployment.v1", "fixture-only"] + extra
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let container = app.sheets.firstMatch.exists ? app.sheets.firstMatch : app.windows.firstMatch
        for attempt in 0..<12 where !element.isHittable {
            if attempt == 0 && element.waitForExistence(timeout: 1) && element.isHittable { break }
            let scrolls = container.scrollViews.allElementsBoundByIndex
                .filter { $0.exists && $0.frame.height > 20 && $0.frame.width > 20 }
            guard let scroll = scrolls.last(where: { $0.isHittable }) ?? scrolls.last else { break }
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
