import XCTest

final class DashboardMobileUITests: XCTestCase {
    @MainActor func testHostHistoryAndBackNavigation() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        let host = app.buttons["host-fixture-0"]
        reveal(host, in: app)
        host.tap()
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["CPU & memory • Latest 30 samples"].exists)
        capture("mobile-history")
        let detail = app.buttons["detailed-metrics"]
        reveal(detail, in: app)
        detail.tap()
        XCTAssertTrue(app.staticTexts["DEMO DETAILS • Sample data"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["detail-metric-picker"].exists)
        capture("mobile-detailed-metrics")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["host-fixture-0"].exists)
    }

    @MainActor func testDemoFailureStatesAndRecovery() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        selectScene("Host down", in: app)
        reveal(app.staticTexts["DOWN"], in: app)
        XCTAssertTrue(app.staticTexts["DOWN"].isHittable)
        selectScene("Stale", in: app)
        XCTAssertTrue(app.staticTexts["STALE • Last known"].firstMatch.waitForExistence(timeout: 5))
        selectScene("Connection error", in: app)
        XCTAssertTrue(app.staticTexts["Server unreachable. Check your connection; retrying automatically."].waitForExistence(timeout: 5))
        capture("mobile-connection-error")
        selectScene("No hosts", in: app)
        XCTAssertTrue(app.staticTexts["No hosts visible"].waitForExistence(timeout: 5))
        selectScene("Healthy", in: app)
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No hosts visible"].exists)
        XCTAssertFalse(app.staticTexts["Server unreachable. Check your connection; retrying automatically."].exists)
    }

    @MainActor func testEmptyBoardRecoversToInteractiveHistory() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        let host = app.buttons["host-fixture-0"]
        selectScene("No hosts", in: app)
        XCTAssertTrue(app.staticTexts["No hosts visible"].waitForExistence(timeout: 5))
        XCTAssertFalse(host.exists)
        backgroundAndActivate(app)
        XCTAssertTrue(app.staticTexts["No hosts visible"].waitForExistence(timeout: 5))
        selectScene("Healthy", in: app)
        reveal(host, in: app)
        host.tap()
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["CPU & memory • Latest 30 samples"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No hosts visible"].exists)
    }

    @MainActor func testExampleConfigurationPersistsAndResetPersists() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openConfiguration(app)
        replaceLayout("configuration-example", in: app)
        closeConfiguration(app)
        XCTAssertTrue(app.navigationBars["Home overview"].waitForExistence(timeout: 5))
        let books = app.staticTexts["Audiobooks"].firstMatch
        scrollDashboardToTop(app)
        reveal(books, in: app)
        XCTAssertTrue(books.exists)
        capture("mobile-example-board")
        backgroundAndActivate(app)
        XCTAssertTrue(app.navigationBars["Home overview"].waitForExistence(timeout: 5))
        XCTAssertTrue(books.exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Home overview"].waitForExistence(timeout: 10))
        reveal(books, in: app)
        XCTAssertTrue(books.exists)
        resetBoard(app)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Audiobooks"].firstMatch.exists)
    }

    @MainActor func testPrivacyHelpExplainsIndependentConnections() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openSettings(app)
        let about = app.buttons["settings-about"]
        reveal(about, in: app)
        about.tap()
        XCTAssertTrue(app.staticTexts["Credentials and connections"].waitForExistence(timeout: 5))
        let explanation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "It does not stop Homepage requests.")).firstMatch
        XCTAssertTrue(explanation.exists)
        let close = app.buttons["about-close"]
        reveal(close, in: app)
        close.tap()
        closeSettings(app)
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 5))
    }

    @MainActor func testDemoStateAndNavigationAfterBackground() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        selectScene("Stale", in: app)
        XCTAssertTrue(app.staticTexts["STALE • Last known"].firstMatch.waitForExistence(timeout: 5))
        backgroundAndActivate(app)
        XCTAssertTrue(app.staticTexts["STALE • Last known"].firstMatch.waitForExistence(timeout: 5))
        let host = app.buttons["host-fixture-0"]
        reveal(host, in: app)
        host.tap()
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 5))
        capture("mobile-foreground-return")
    }

    @MainActor func testDashboardAccessibilityDescriptionsAndTraits() throws {
        let app = launchStandardBoard()
        // Automated audit of the currently visible screen; not a VoiceOver session.
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
    }

    @MainActor func testMetricVisibilityPersists() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openConfiguration(app)
        let metrics = app.buttons["configure-host-metrics"]
        reveal(metrics, in: app)
        metrics.tap()
        let memory = app.switches["metric-visibility-computers-memory"]
        XCTAssertTrue(memory.waitForExistence(timeout: 5))
        XCTAssertEqual(memory.value as? String, "1")
        memory.tap()
        XCTAssertEqual(memory.value as? String, "0")
        closeMetricVisibility(app)
        closeConfiguration(app)
        app.terminate()
        app.launch()
        openConfiguration(app)
        reveal(metrics, in: app)
        metrics.tap()
        XCTAssertTrue(memory.waitForExistence(timeout: 5))
        XCTAssertEqual(memory.value as? String, "0")
        memory.tap()
        XCTAssertEqual(memory.value as? String, "1")
        closeMetricVisibility(app)
        closeConfiguration(app)
    }

    @MainActor func testDetailedDensityChangesDashboardAndPersists() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openConfiguration(app)
        let metrics = app.buttons["configure-host-metrics"]
        reveal(metrics, in: app); metrics.tap()
        let density = app.buttons["card-density-computers"]
        XCTAssertTrue(density.waitForExistence(timeout: 5))
        choose("Detailed", from: density, in: app)
        closeMetricVisibility(app); closeConfiguration(app)
        let uptime = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Uptime:")).firstMatch
        scrollDashboardToTop(app)
        reveal(uptime, in: app)
        XCTAssertTrue(uptime.isHittable, "Detailed density must render additional host information")
        capture("mobile-detailed-density")
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10))
        reveal(uptime, in: app)
        XCTAssertTrue(uptime.isHittable, "Detailed rendering must survive relaunch")
        openConfiguration(app)
        reveal(metrics, in: app); metrics.tap()
        XCTAssertTrue(density.waitForExistence(timeout: 5))
        choose("Standard", from: density, in: app)
        closeMetricVisibility(app); closeConfiguration(app)
        XCTAssertFalse(uptime.exists, "Standard density must remove the additional summary")
    }

    @MainActor func testGalleryDistinguishesUnavailableUnsupportedAndUnauthorizedCards() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openSettings(app)
        let gallery = app.buttons["settings-developer"]
        reveal(gallery, in: app); gallery.tap()
        XCTAssertTrue(app.navigationBars["Widget patterns"].waitForExistence(timeout: 5))
        let unsupported = app.otherElements["widget-unknown"]
        reveal(unsupported, in: app)
        XCTAssertTrue(unsupported.isHittable)
        XCTAssertTrue(unsupported.staticTexts["This widget has no native view yet."].exists)
        let outage = app.otherElements["widget-outage"]
        reveal(outage, in: app)
        XCTAssertTrue(outage.isHittable)
        XCTAssertTrue(outage.staticTexts["Source unavailable — use Refresh to retry"].exists)
        XCTAssertTrue(outage.staticTexts["Stale sample"].exists)
        let unauthorized = app.otherElements["widget-revoked"]
        reveal(unauthorized, in: app)
        XCTAssertTrue(unauthorized.isHittable)
        XCTAssertTrue(unauthorized.staticTexts["Source authorization required"].exists)
        XCTAssertTrue(unauthorized.staticTexts["Sample time unavailable"].exists)
        XCTAssertTrue(unauthorized.staticTexts["Authorize this integration at its source, then refresh. Beszel sign-in does not authorize other services."].exists)
        capture("mobile-gallery-source-failures")
        app.navigationBars["Widget patterns"].buttons.element(boundBy: 0).tap()
        closeSettings(app)
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 5))
        scrollDashboardToTop(app)
        XCTAssertTrue(app.buttons["host-fixture-0"].exists)
    }

    @MainActor func testConnectionSheetShowsTitleToolbarAndDismisses() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--present-connection-sheet"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Connect to Beszel"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.textFields["beszel-server"].exists)
        let cancel = app.buttons["sign-in-cancel"]
        let connect = app.buttons["sign-in-submit"]
        XCTAssertTrue(cancel.exists)
        XCTAssertTrue(connect.exists)
        XCTAssertFalse(connect.isEnabled)
        cancel.tap()
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Connect to Beszel"].exists)
    }

    @MainActor func testUnsafeServerIsRejectedWithoutSavingCredentials() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openSettings(app)
        app.buttons["settings-connection"].tap()
        let server = app.textFields["beszel-server"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap(); server.typeText("https://public.example.invalid/not-a-root")
        let email = app.textFields["Beszel account email"]
        email.tap(); email.typeText("fixture@example.invalid")
        let password = app.secureTextFields["Password"]
        password.tap(); password.typeText("test-only-not-a-credential")
        let submit = app.buttons["sign-in-submit"]
        reveal(submit, in: app); submit.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Use an HTTP or HTTPS server root")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["LIVE • Beszel"].exists)
        app.buttons["sign-in-cancel"].tap()
        closeSettings(app)
        app.terminate(); app.launch()
        openSettings(app)
        app.buttons["settings-connection"].tap()
        XCTAssertTrue(app.textFields["beszel-server"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Beszel account email"].value as? String, "Email")
        XCTAssertEqual(app.secureTextFields["Password"].value as? String, "Password")
        reveal(submit, in: app)
        XCTAssertFalse(submit.isEnabled)
        app.buttons["sign-in-cancel"].tap()
        closeSettings(app)
    }

    @MainActor func testInvalidSourceConfigurationPreservesSavedConfiguration() throws {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openConfiguration(app)
        func openSources() {
            let sources = app.buttons["configuration-sources"]
            reveal(sources, in: app); sources.tap()
            let advanced = app.buttons["deployment-advanced"]
            XCTAssertTrue(advanced.waitForExistence(timeout: 5))
            reveal(advanced, in: app)
            advanced.tap()
            reveal(app.textViews["deployment-json"], in: app)
        }
        func replaceJSON(_ text: String) {
            let editor = app.textViews["deployment-json"]
            reveal(editor, in: app); editor.tap()
            let existing = editor.value as? String ?? ""
            if !existing.isEmpty {
                editor.press(forDuration: 1.2)
                let selectAll = app.menuItems["Select All"]
                if selectAll.waitForExistence(timeout: 2) { selectAll.tap() }
                else {
                    let button = app.buttons["Select All"]
                    XCTAssertTrue(button.waitForExistence(timeout: 2))
                    button.tap()
                }
            }
            editor.typeText(text)
        }
        func assertSavedConfiguration() throws {
            let value = try XCTUnwrap(app.textViews["deployment-json"].value as? String)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(value.utf8)) as? [String: Any])
            XCTAssertEqual(json["version"] as? Int, 1)
            XCTAssertEqual(json["boardURL"] as? String, "https://example.invalid/saved-board")
            XCTAssertEqual((json["sources"] as? [Any])?.count, 0)
        }
        openSources()
        // Board URL is stored metadata only: no sources or import action means no requests.
        replaceJSON(#"{"version":1,"boardURL":"https://example.invalid/saved-board","sources":[]}"#)
        let save = app.buttons["deployment-apply"]
        reveal(save, in: app); save.tap()
        XCTAssertTrue(app.buttons["configuration-sources"].waitForExistence(timeout: 5))
        openSources()
        try assertSavedConfiguration()
        replaceJSON(#"{"version":2,"boardURL":"https://example.invalid/rejected-board","sources":[]}"#)
        reveal(save, in: app); save.tap()
        let error = app.staticTexts["deployment-save-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertEqual(error.label, "Sources could not be replaced. Their saved definitions are unchanged.")
        XCTAssertTrue(app.textViews["deployment-json"].exists, "Rejected draft must stay open for correction")
        capture("mobile-source-config-rejected")
        let close = app.buttons["deployment-close"]
        reveal(close, in: app); close.tap()
        closeConfiguration(app)
        app.terminate(); app.launch()
        openConfiguration(app); openSources()
        try assertSavedConfiguration()
        let remove = app.buttons["deployment-remove"]
        reveal(remove, in: app); remove.tap()
        let confirm = app.alerts.buttons["Remove sources"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["configuration-sources"].waitForExistence(timeout: 5))
        closeConfiguration(app)
    }

    @MainActor func testRightToLeftAndLongStringsRemainNavigable() {
        continueAfterFailure = false
        let standard = launchStandardBoard()
        standard.terminate()
        let app = XCUIApplication()
        app.launchArguments = ["--preview-rtl", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES", "-NSDoubleLocalizedStrings", "YES", "-AppleLocale", "ar_SA"]
        app.launch()
        let host = app.buttons["host-fixture-0"]
        XCTAssertTrue(host.waitForExistence(timeout: 10))
        reveal(host, in: app); host.tap()
        let detail = app.buttons["detailed-metrics"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        reveal(detail, in: app); detail.tap()
        XCTAssertTrue(app.buttons["detail-metric-picker"].waitForExistence(timeout: 5))
        capture("mobile-rtl-double-length-fixtures")
        let back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(back.isHittable)
        XCTAssertGreaterThan(back.frame.midX, app.frame.midX, "Back control must actually mirror in RTL preview")
        back.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 5))
        app.terminate()
    }

    @MainActor private func choose(_ option: String, from picker: XCUIElement, in app: XCUIApplication) {
        // A menu item tap can be dropped (menu closes or stays open with no selection);
        // confirm through the picker's label, which reads the saved value, and retry.
        let item = app.buttons[option]
        let selected = NSPredicate(format: "label ENDSWITH %@ OR value ==[c] %@", option, option)
        for _ in 0..<3 {
            if !item.exists {
                reveal(picker, in: app); picker.tap()
                XCTAssertTrue(item.waitForExistence(timeout: 5))
            }
            item.tap()
            let saved = XCTNSPredicateExpectation(predicate: selected, object: picker)
            if XCTWaiter.wait(for: [saved], timeout: 3) == .completed { return }
        }
        XCTFail("\(picker) did not select \(option); label is \(picker.label)")
    }

    @MainActor private func closeMetricVisibility(_ app: XCUIApplication) {
        let close = app.buttons["metric-visibility-close"]
        reveal(close, in: app)
        close.tap()
    }

    @MainActor private func waitForBackground(_ app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let state = app.state
            if state == .runningBackground || state == .runningBackgroundSuspended {
                return true
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        }
        let state = app.state
        return state == .runningBackground || state == .runningBackgroundSuspended
    }

    @MainActor private func backgroundAndActivate(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        if !waitForBackground(app, timeout: 15) {
            // CI simulators sometimes ignore Home; bringing Settings forward backgrounds the app too.
            if app.state == .runningForeground {
                XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
            }
            XCTAssertTrue(
                waitForBackground(app, timeout: 15),
                "App did not enter background after Home and the Settings fallback (state=\(app.state.rawValue))"
            )
        }
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
    }

    @MainActor private func launchStandardBoard() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        if !app.navigationBars["At a glance"].exists {
            resetBoard(app)
            app.terminate()
            app.launch()
        }
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor private func replaceLayout(_ identifier: String, in app: XCUIApplication) {
        let advanced = app.buttons["configuration-advanced"]
        reveal(advanced, in: app)
        advanced.tap()
        let action = app.buttons[identifier]
        reveal(action, in: app)
        action.tap()
        let confirm = app.alerts.buttons["Replace layout"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
    }

    @MainActor private func resetBoard(_ app: XCUIApplication) {
        openConfiguration(app)
        replaceLayout("configuration-reset", in: app)
        closeConfiguration(app)
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 5))
    }

    @MainActor private func openSettings(_ app: XCUIApplication) {
        let button = app.buttons["dashboard-settings-open"]
        let refresh = app.buttons["settings-refresh"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        if !refresh.waitForExistence(timeout: 10) && button.exists && button.isHittable {
            button.tap()
            XCTAssertTrue(refresh.waitForExistence(timeout: 10))
        } else {
            XCTAssertTrue(refresh.exists)
        }
    }

    @MainActor private func closeSettings(_ app: XCUIApplication) {
        let close = app.buttons["settings-close"]
        if close.waitForExistence(timeout: 3) { close.tap() }
    }

    @MainActor private func openConfiguration(_ app: XCUIApplication) {
        openSettings(app)
        let button = app.buttons["settings-advanced"]
        reveal(button, in: app)
        button.tap()
        XCTAssertTrue(app.staticTexts["Dashboard setup"].waitForExistence(timeout: 5))
    }

    @MainActor private func closeConfiguration(_ app: XCUIApplication) {
        let close = app.buttons["configuration-close"]
        reveal(close, in: app)
        close.tap()
        closeSettings(app)
    }

    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        // Drag the edge of the visible scroll view, avoiding the nested JSON editor.
        for _ in 0..<18 {
            if element.exists && (element.elementType == .staticText || element.isHittable) { return }
            let scroll = activeScrollView(in: app)
            // A sheet's AX frame can extend behind the software keyboard. Start
            // inside its visible region so this gesture scrolls content, not keys.
            let frame = scroll.frame.intersection(app.frame)
            let keyboard = app.keyboards.firstMatch
            let visibleBottom = keyboard.exists ? min(frame.maxY, keyboard.frame.minY) : frame.maxY
            let visibleHeight = max(0, visibleBottom - frame.minY)
            XCTAssertGreaterThan(visibleHeight, 60, "Scroll area must remain usable above the keyboard")
            let x = frame.minX + frame.width * 0.94
            let start = app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: x - app.frame.minX, dy: frame.minY + visibleHeight * 0.85 - app.frame.minY))
            let end = app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: x - app.frame.minX, dy: frame.minY + visibleHeight * 0.25 - app.frame.minY))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        capture("mobile-reveal-failure")
        XCTFail("Could not reveal \(element)")
    }

    @MainActor private func activeScrollView(in app: XCUIApplication) -> XCUIElement {
        // Scope gestures to the presented configuration sheet, not its dashboard
        // underneath or the separately scrollable JSON text editor.
        // SwiftUI Forms use collection views on current iOS. Ignore the
        // background dashboard and any horizontal keyboard suggestion strip.
        if app.navigationBars["Widget patterns"].exists { return app.scrollViews.firstMatch }
        for identifier in ["sign-in-submit", "deployment-advanced", "settings-refresh", "configuration-sources", "configuration-advanced"] {
            if app.buttons[identifier].exists {
                let form = app.collectionViews.containing(.button, identifier: identifier).firstMatch
                if form.exists { return form }
            }
        }
        let sources = app.scrollViews.containing(.textView, identifier: "deployment-json")
        if sources.firstMatch.exists { return sources.firstMatch }
        let metrics = app.scrollViews.containing(.button, identifier: "metric-visibility-close")
        if metrics.firstMatch.exists { return metrics.firstMatch }
        let configuration = app.scrollViews.containing(.button, identifier: "configuration-close")
        if configuration.firstMatch.exists { return configuration.firstMatch }
        let about = app.scrollViews.containing(.button, identifier: "about-close")
        if about.firstMatch.exists { return about.firstMatch }
        return app.scrollViews.firstMatch
    }

    @MainActor private func scrollDashboardToTop(_ app: XCUIApplication) {
        let header = app.buttons["host-fixture-0"]
        for _ in 0..<18 where !header.isHittable {
            app.scrollViews.firstMatch.swipeDown()
        }
        XCTAssertTrue(header.isHittable, "Dashboard top should be reachable")
    }

    @MainActor private func selectScene(_ name: String, in app: XCUIApplication) {
        openSettings(app)
        let menu = app.buttons["settings-demo-scene"]
        reveal(menu, in: app)
        menu.tap()
        let scene = app.buttons[name]
        // CI simulators occasionally drop the tap on the Demo scene link; tap it once more.
        if !scene.waitForExistence(timeout: 5) && menu.exists && menu.isHittable { menu.tap() }
        XCTAssertTrue(scene.waitForExistence(timeout: 5))
        scene.tap()
        XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5))
    }

    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
