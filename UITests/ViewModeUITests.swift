import XCTest

/// Run on a disposable simulator. This suite imports only synthetic board data,
/// never enters credentials and never operates on a physical Apple TV.
final class ViewModeUITests: XCTestCase {
    @MainActor func testContentOnlyViewSettingsAndDone() throws {
        let app = try launchFixture()
        assertCleanView(app)
        let card = app.buttons["widget-view-library"]
        try focus(card)
        let originalFrame = card.frame

        try openSettings(app)
        XCTAssertTrue(app.buttons["settings-refresh"].exists)
        XCTAssertTrue(app.buttons["settings-connection"].exists)
        XCTAssertFalse(app.buttons["settings-developer"].exists,
                       "The release capability preset must not expose developer tools")
        try select(app.buttons["settings-close"])
        XCTAssertTrue(app.buttons["dashboard-edit-done"].waitForExistence(timeout: 5))
        try select(app.buttons["dashboard-edit-done"])
        XCTAssertTrue(app.buttons["dashboard-edit-done"].wait(for: \.exists, toEqual: false, timeout: 5))
        assertCleanView(app)
        try focus(card)
        assertSameFrame(card.frame, originalFrame)
    }

    @MainActor func testNativeEditPersistsUntilExplicitExit() async throws {
        let app = try launchFixture()
        let card = app.buttons["widget-view-library"]
        try focus(card)
        let initialFrame = card.frame
        XCUIRemote.shared.press(.menu)
        let settings = app.buttons["dashboard-settings-open"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        try focus(settings)
        let disappeared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: settings)
        disappeared.isInverted = true
        let result = await XCTWaiter.fulfillment(of: [disappeared], timeout: 14)
        XCTAssertEqual(result, .completed)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(settings.wait(for: \.exists, toEqual: false, timeout: 5))
        assertCleanView(app)
        try focus(card)
        assertSameFrame(card.frame, initialFrame)
    }

    @MainActor func testNativeSourceFormClosesWithoutSaving() throws {
        let app = try launchFixture()
        try openSettings(app)
        try select(app.buttons["settings-sources"])
        XCTAssertTrue(app.textFields["deployment-board-url"].waitForExistence(timeout: 5))
        let close = app.buttons["deployment-close"]
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "synthetic-native-source-form"
        attachment.lifetime = .keepAlways
        add(attachment)
        for _ in 0..<20 {
            if isFocused(close) { break }
            XCUIRemote.shared.press(.down)
        }
        try select(close)
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        try select(app.buttons["settings-sources"])
        XCTAssertTrue(["", "Board endpoint URL"].contains(app.textFields["deployment-board-url"].value as? String ?? ""))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        try select(app.buttons["settings-close"])
        try select(app.buttons["dashboard-edit-done"])
        assertCleanView(app)
    }

    @MainActor func testRelaunchStartsInViewAndKeepsSavedBoard() throws {
        let app = try launchFixture()
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["dashboard-edit-done"].waitForExistence(timeout: 5))
        app.terminate()
        // Do not re-import the fixture. Its continued presence proves the normal
        // saved board survived; Edit mode must not survive process relaunch.
        app.launchArguments = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["widget-view-library"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["widget-view-media"].exists)
        assertCleanView(app)
    }

    @MainActor func testEmptyDashboardSetupRemainsDiscoverable() async throws {
        let app = try launchFixture(empty: true)
        let setup = app.buttons["dashboard-edit-open"]
        XCTAssertTrue(setup.waitForExistence(timeout: 5))
        XCTAssertEqual(setup.label, "Set up")
        let disappeared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: setup)
        disappeared.isInverted = true
        let result = await XCTWaiter.fulfillment(of: [disappeared], timeout: 14)
        XCTAssertEqual(result, .completed)
        try select(setup)
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5),
                      "Empty setup must reach Settings with a real remote Select")
    }

    @MainActor private func launchFixture(empty: Bool = false) throws -> XCUIApplication {
        #if !targetEnvironment(simulator) || !DEBUG
        throw XCTSkip("Requires a disposable DEBUG simulator; never imports configuration on hardware")
        #else
        continueAfterFailure = false
        let app = XCUIApplication()
        let board = empty
            ? #"{"version":1,"title":"View mode acceptance","columns":2,"cards":[]}"#
            : #"{"version":1,"title":"View mode acceptance","columns":2,"cards":[{"id":"view-library","type":"statistics","title":"Sample library","binding":{"source":"demo:audiobookshelf"}},{"id":"view-media","type":"statistics","title":"Sample media","binding":{"source":"demo:jellyfin"}}]}"#
        app.launchArguments = ["--release-capabilities", "--dashboard-json", board,
                               "--deployment-json", #"{"version":1,"sources":[]}"#,
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        if !empty { XCTAssertTrue(app.buttons["widget-view-library"].waitForExistence(timeout: 10)) }
        return app
        #endif
    }

    @MainActor private func assertCleanView(_ app: XCUIApplication,
                                          file: StaticString = #filePath, line: UInt = #line) {
        for id in ["dashboard-edit-open", "dashboard-edit-done", "dashboard-settings-open",
                   "settings-refresh", "connection", "configure-dashboard", "about-privacy", "widget-patterns"] {
            XCTAssertFalse(app.buttons[id].exists, "Unexpected viewing control: \(id)", file: file, line: line)
        }
        XCTAssertFalse(app.buttons["Refresh"].exists, file: file, line: line)
        XCTAssertFalse(app.buttons["Disconnect and forget"].exists, file: file, line: line)
        XCTAssertFalse(app.staticTexts["dashboard-source-summary"].exists, file: file, line: line)
        XCTAssertFalse(app.staticTexts["View mode acceptance"].exists,
                       "View must not reserve a dashboard-title header", file: file, line: line)
    }

    @MainActor private func openSettings(_ app: XCUIApplication) throws {
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5))
        try select(app.buttons["dashboard-settings-open"])
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
    }

    @MainActor private func select(_ target: XCUIElement) throws {
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        try focus(target)
        XCUIRemote.shared.press(.select)
    }

    /// Directional events only. No coordinate taps, keyboard-helper text or direct
    /// activation, and never send Select unless the target really has tvOS focus.
    @MainActor private func isFocused(_ target: XCUIElement) -> Bool {
        guard target.exists else { return false }
        if target.hasFocus { return true }
        let rows = XCUIApplication().cells.containing(.button, identifier: target.identifier)
        return rows.count == 1 && rows.firstMatch.hasFocus
    }

    @MainActor private func focus(_ target: XCUIElement) throws {
        if isFocused(target) { return }
        for direction in [XCUIRemote.Button.up, .right, .left, .down, .right, .up] {
            let steps = direction == .down ? 40 : 8
            for _ in 0..<steps {
                if isFocused(target) { return }
                XCUIRemote.shared.press(direction)
            }
        }
        guard isFocused(target) else {
            print("FOCUS_FAILURE target=\(target.identifier)")
            XCTFail("Remote could not reach requested control")
            throw NSError(domain: "ViewModeRemoteFocus", code: 1)
        }
    }

    private func assertSameFrame(_ actual: CGRect, _ expected: CGRect,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 1, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 1, file: file, line: line)
    }
}
