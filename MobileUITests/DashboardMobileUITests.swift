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
        reveal(app.staticTexts["Down"], in: app)
        XCTAssertTrue(app.staticTexts["Down"].isHittable)
        let strip = app.buttons["attention-strip"]
        for _ in 0..<18 where !strip.isHittable { app.scrollViews.firstMatch.swipeDown() }
        XCTAssertTrue(strip.label.contains("Workstation • Down"), strip.label)
        selectScene("Stale", in: app)
        XCTAssertTrue(app.staticTexts["STALE • Last known"].firstMatch.waitForExistence(timeout: 5))
        selectScene("Connection error", in: app)
        XCTAssertTrue(app.staticTexts["Server unreachable. Check your connection; retrying automatically."].waitForExistence(timeout: 5))
        capture("mobile-connection-error")
        selectScene("No hosts", in: app)
        XCTAssertTrue(app.staticTexts["No hosts visible"].waitForExistence(timeout: 5))
        selectScene("Healthy", in: app)
        XCTAssertTrue(strip.wait(for: \.exists, toEqual: false, timeout: 10), "Healthy sample data needs no attention")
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

    @MainActor func testComputersSearchNarrowsTheListAndClears() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        app.tabBars.buttons["Computers"].tap()
        let server = app.descendants(matching: .any).matching(identifier: "computer-fixture-0").firstMatch
        let workstation = app.descendants(matching: .any).matching(identifier: "computer-fixture-1").firstMatch
        XCTAssertTrue(server.waitForExistence(timeout: 10))
        XCTAssertTrue(workstation.exists)
        // A toolbar Menu is not reported as the same element type on every iOS version.
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "computers-filter").firstMatch.waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        // Some iOS versions keep the field above the list until it is pulled down.
        if !(search.waitForExistence(timeout: 5) && search.isHittable) { app.collectionViews.firstMatch.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        waitUntilHittable(search)
        enterText("work", into: search)
        XCTAssertTrue(server.wait(for: \.exists, toEqual: false, timeout: 5), "Server does not match the search")
        XCTAssertTrue(workstation.exists)
        capture("mobile-computers-search")
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        XCTAssertTrue(server.waitForExistence(timeout: 5), "Clearing the search must bring every computer back")
        XCTAssertTrue(workstation.exists)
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
        tapBarButton("about-close", title: "About & privacy", in: app)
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
        XCTAssertTrue(app.buttons["card-density-computers"].waitForExistence(timeout: 5))
        reveal(memory, in: app)
        XCTAssertEqual(memory.value as? String, "1")
        flip(memory, to: "0")
        closeMetricVisibility(app)
        closeConfiguration(app)
        app.terminate()
        app.launch()
        openConfiguration(app)
        reveal(metrics, in: app)
        metrics.tap()
        XCTAssertTrue(app.buttons["card-density-computers"].waitForExistence(timeout: 5))
        reveal(memory, in: app)
        XCTAssertEqual(memory.value as? String, "0", "The hidden metric must stay hidden after relaunch")
        flip(memory, to: "1")
        closeMetricVisibility(app)
        closeConfiguration(app)
    }

    @MainActor func testICloudSyncIsOnByDefaultAndTurningItOffPersists() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        let entry = app.buttons["settings-syncHistory"]
        let toggle = app.switches["sync-history-enabled"]
        func openSync() {
            openSettings(app)
            reveal(entry, in: app)
            entry.tap()
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        }
        func closeSync() {
            tapBarButton("sync-history-close", title: "Version History & Sync", in: app)
            closeSettings(app)
        }
        openSync()
        XCTAssertEqual(toggle.value as? String, "1", "A new installation syncs without being asked")
        capture("mobile-sync-default")
        flip(toggle, to: "0")
        closeSync()
        app.terminate()
        app.launch()
        openSync()
        XCTAssertEqual(toggle.value as? String, "0", "Turning sync off must survive a relaunch")
        flip(toggle, to: "1")
        closeSync()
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
        replaceServer(server, with: "https://public.example.invalid/not-a-root")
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

    @MainActor func testRefusedBoardAddressExplainsItselfBesideTheField() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openConfiguration(app)
        let sources = app.buttons["configuration-sources"]
        reveal(sources, in: app); sources.tap()
        let field = app.textFields["deployment-board-url"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        reveal(field, in: app)
        // Tap past the text so a saved address can be deleted; typing after one makes a valid path.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        let saved = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: saved.count) + "not a url\n")
        let error = app.staticTexts["deployment-board-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        // No scrolling: Save looked dead while the reason sat below the screen.
        XCTAssertTrue(error.isHittable, "The refusal is off screen: \(error.frame)")
        capture("mobile-board-address-refused")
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
        reveal(error, in: app)
        XCTAssertEqual(error.label, "Invalid deployment configuration. Check the version, endpoints and field mappings.")
        XCTAssertTrue(app.textViews["deployment-json"].exists, "Rejected draft must stay open for correction")
        capture("mobile-source-config-rejected")
        tapBarButton("deployment-close", title: "Source configuration", in: app)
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

    @MainActor func testSettingsScreensKeepTheirActionsInTheNavigationBar() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openSettings(app)
        // Listed in Settings order, so each row is at or below the previous one.
        for (route, title, action, last) in [
            ("settings-sources", "Source configuration", "deployment-close", app.buttons["deployment-reload"]),
            ("settings-advanced", "Dashboard setup", "configuration-close", app.buttons["configuration-advanced"]),
            ("settings-about", "About & privacy", "about-close", app.staticTexts["When a source is unavailable"])
        ] {
            let row = app.buttons[route]
            reveal(row, in: app); row.tap()
            assertBarAction(action, title: title, staysPutWhileScrollingTo: last, in: app)
            capture("mobile-bar-" + action)
            tapBarButton(action, title: title, in: app)
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "\(action) must return to Settings")
            // Let the pop finish, or the next reveal would scroll a list that is still moving.
            waitUntilHittable(app.navigationBars["Settings"].buttons["settings-close"])
        }
        assertBarAction("settings-close", title: "Settings", staysPutWhileScrollingTo: app.buttons["settings-developer"], in: app)
        tapBarButton("settings-close", title: "Settings", in: app)
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 5))
    }

    @MainActor func testLayoutEditorCancelDiscardsAndDonePersists() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        let paging = app.buttons["layout-screen-paging"]
        openGridOptions(app)
        let original = paging.value as? String
        XCTAssertTrue(["On", "Off"].contains(original), "Fit pages to screen must expose its state")
        let changed = original == "On" ? "Off" : "On"
        paging.tap()
        waitForValue(changed, on: paging)
        closeLayoutEditor("layout-cancel", in: app)

        openGridOptions(app)
        XCTAssertEqual(paging.value as? String, original, "Cancel must discard the layout draft")
        paging.tap()
        waitForValue(changed, on: paging)
        closeLayoutEditor("layout-save", in: app)
        app.terminate(); app.launch()

        openGridOptions(app)
        XCTAssertEqual(paging.value as? String, changed, "Done must save the layout draft across relaunch")
        paging.tap()
        waitForValue(original ?? "Off", on: paging)
        closeLayoutEditor("layout-save", in: app)
    }

    @MainActor func testConnectionFormEnablesConnectOnlyWhenFilledAndCancelDiscards() {
        continueAfterFailure = false
        let app = launchStandardBoard()
        openSettings(app)
        let connection = app.buttons["settings-connection"]
        reveal(connection, in: app); connection.tap()
        let bar = app.navigationBars["Connect to Beszel"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        let connect = bar.buttons["sign-in-submit"]
        XCTAssertTrue(connect.waitForExistence(timeout: 5), "Connect belongs to the navigation bar")
        XCTAssertFalse(connect.isEnabled, "An empty form cannot connect")
        let email = app.textFields["Beszel account email"]
        reveal(email, in: app)
        enterText("fixture@example.invalid", into: email)
        XCTAssertFalse(connect.isEnabled, "An email without a password cannot connect")
        let password = app.secureTextFields["Password"]
        reveal(password, in: app)
        enterText("test-only-not-a-credential", into: password)
        XCTAssertTrue(connect.wait(for: \.isEnabled, toEqual: true, timeout: 10), "A filled form must enable Connect")
        // Never submitted: Cancel must work with the keyboard up and drop the entries.
        tapBarButton("sign-in-cancel", title: "Connect to Beszel", in: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        waitUntilHittable(connection); connection.tap()
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        XCTAssertEqual(email.value as? String, "Email", "Cancel must discard the typed email")
        XCTAssertFalse(connect.isEnabled, "Cancel must discard the typed password")
        tapBarButton("sign-in-cancel", title: "Connect to Beszel", in: app)
        tapBarButton("settings-close", title: "Settings", in: app)
        XCTAssertTrue(app.navigationBars["At a glance"].waitForExistence(timeout: 5))
    }

    // MARK: - Signed-in journeys against scripts/fixtures/beszel_hub.py

    @MainActor func testHubSignInShowsComputersAndLiveHistory() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: false)
        for id in ["hubserver000001", "hubstudio000001", "hubtravel000001"] {
            reveal(app.buttons["host-" + id], in: app)
        }
        XCTAssertFalse(app.buttons["host-fixture-0"].exists, "Sample computers must not mix with real ones")
        capture("mobile-hub-computers")
        let server = app.buttons["host-hubserver000001"]
        for _ in 0..<18 where !server.isHittable { app.scrollViews.firstMatch.swipeDown() }
        XCTAssertTrue(server.label.contains("37%"), "The card must show the hub's CPU reading, not \(server.label)")
        server.tap()
        XCTAssertTrue(app.staticTexts["BESZEL HISTORY"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["CPU & memory • Latest 60 samples"].exists)
        capture("mobile-hub-history")
    }

    @MainActor func testHubRejectsWrongPasswordAndKeepsForm() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try submitSignIn(to: app, password: "synthetic-wrong-password", remember: false)
        let rejection = app.descendants(matching: .any).matching(identifier: "sign-in-error").firstMatch
        XCTAssertTrue(rejection.waitForExistence(timeout: 10), "Rejected sign-in must show an error")
        reveal(rejection, in: app)
        XCTAssertEqual(rejection.label, "The server rejected sign-in. Check your existing Beszel email and password.")
        capture("mobile-hub-rejected")
        XCTAssertTrue(app.navigationBars["Connect to Beszel"].exists, "The form must stay open for correction")
        let email = app.textFields["Beszel account email"]
        for _ in 0..<6 where !email.exists { app.swipeDown() }
        XCTAssertEqual(email.value as? String, Self.hubEmail)
        XCTAssertFalse(app.navigationBars["Connect to Beszel"].buttons["sign-in-submit"].isEnabled, "The password must be cleared")
        let counts = try await hubState().counts
        XCTAssertEqual(counts["auth_400"], 1)
        XCTAssertNil(counts["auth_200"])
        tapBarButton("sign-in-cancel", title: "Connect to Beszel", in: app)
        closeSettings(app)
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 5))
    }

    @MainActor func testHubRememberedSessionSurvivesRelaunchUntilForgotten() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: true)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["host-hubserver000001"].waitForExistence(timeout: 20), "The saved session must restore")
        var counts = try await hubState().counts
        XCTAssertEqual(counts["auth_200"], 1, "Restoring must not ask the hub for another password sign-in")

        disconnectAndForget(app)
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10))
        let requests = try await hubState().counts
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["host-hubserver000001"].waitForExistence(timeout: 10), "A forgotten session must not restore")
        counts = try await hubState().counts
        XCTAssertEqual(counts, requests, "A forgotten session must send nothing to the hub")
    }

    @MainActor func testHubOutageKeepsLastValuesAndRecovers() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: false)
        let server = app.buttons["host-hubserver000001"]
        XCTAssertTrue(server.label.contains("37%"))
        let notice = app.staticTexts["Showing last known values — connection interrupted"]
        XCTAssertFalse(notice.exists)

        try await switchHub(to: "offline")
        refreshFromSettings(app)
        XCTAssertTrue(notice.waitForExistence(timeout: 30))
        XCTAssertTrue(server.exists, "An outage must keep the last known computers")
        XCTAssertTrue(server.label.contains("37%"), "An outage must keep the last known values")
        XCTAssertTrue(server.label.contains("STALE • Last known"), "Old values must be marked")
        capture("mobile-hub-outage")

        try await switchHub(to: "healthy")
        refreshFromSettings(app)
        XCTAssertTrue(notice.wait(for: \.exists, toEqual: false, timeout: 45), "Recovery must clear the notice")
        XCTAssertTrue(server.label.contains("37%"))
        XCTAssertFalse(server.label.contains("STALE • Last known"))
    }

    @MainActor func testHubExpiredSessionKeepsComputersAndAsksToSignInAgain() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: true)
        let server = app.buttons["host-hubserver000001"], sample = app.buttons["host-fixture-0"]
        // The hub now answers lists with 200 and no items, exactly like an account with no computers.
        try await switchHub(to: "expired")
        refreshFromSettings(app)
        let expired = app.staticTexts["session-error"]
        XCTAssertTrue(expired.waitForExistence(timeout: 30))
        XCTAssertTrue(expired.label.contains("expired or was revoked"), expired.label)
        XCTAssertFalse(app.staticTexts["No hosts visible"].exists, "An expired session must not look like an empty account")
        XCTAssertTrue(server.label.contains("37%"), "The last known computers must stay")
        XCTAssertTrue(server.label.contains("STALE • Last known"), "and must be marked: \(server.label)")
        XCTAssertFalse(sample.exists, "Sample computers must not stand in for real ones")
        XCTAssertTrue(app.buttons["Sign in again"].exists)
        let rejected = try await hubState().counts
        XCTAssertGreaterThan(rejected["refresh_401", default: 0], 0)
        capture("mobile-hub-expired")

        app.terminate(); app.launch()
        let again = app.buttons["Sign in again"]
        XCTAssertTrue(again.waitForExistence(timeout: 20))
        XCTAssertFalse(server.exists, "A rejected session must not restore")
        XCTAssertFalse(sample.waitForExistence(timeout: 5), "Sample computers must not return before the session is forgotten")
        app.tabBars.buttons["Computers"].tap()
        XCTAssertTrue(app.buttons["computers-sign-in-again"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No hosts visible"].exists)
        capture("mobile-hub-expired-relaunch")
        app.tabBars.buttons["Dashboard"].tap()
        // Forgetting works without a session, and brings the sample data back for good.
        disconnectAndForget(app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        app.terminate(); app.launch()
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        try await switchHub(to: "healthy")
        try signIn(to: app, remember: true)
        XCTAssertFalse(expired.exists)
        XCTAssertTrue(server.label.contains("37%"))
        XCTAssertFalse(server.label.contains("STALE • Last known"))
    }

    /// Versions before this one did not record that someone had signed in.
    @MainActor func testHubSessionRejectedAtLaunchAfterAnUpdateShowsNoSampleComputers() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: true)
        app.terminate()
        try await switchHub(to: "expired")
        app.launchArguments = ["-beszel.has-signed-in.v1", "NO"]
        app.launch()
        XCTAssertTrue(app.buttons["Sign in again"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["host-fixture-0"].waitForExistence(timeout: 5), "A rejected session must not turn into sample computers")
        capture("mobile-hub-rejected-at-launch")
    }

    @MainActor func testHubAlertAppearsOpensItsComputerAndMovesToRecent() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: false)
        let strip = app.buttons["attention-strip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 20))
        XCTAssertTrue(strip.label.contains("Needs attention: 1"), strip.label)

        try await hubControl("alert?name=raised")
        refreshFromSettings(app)
        let two = expectation(for: NSPredicate(format: "label CONTAINS 'Needs attention: 2'"), evaluatedWith: strip)
        await fulfillment(of: [two], timeout: 30)
        XCTAssertTrue(strip.label.contains("Hub Studio • Memory 93%"), "The newest alert leads: \(strip.label)")
        let tab = app.tabBars.buttons["Attention"]
        XCTAssertEqual(tab.value as? String, "2 items")
        capture("mobile-hub-attention-strip")

        // Two presses: the strip, then the computer.
        for _ in 0..<18 where !strip.isHittable { app.scrollViews.firstMatch.swipeDown() }
        strip.tap()
        let row = app.descendants(matching: .any).matching(identifier: "attention-alert-hubalertraised1").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Warning") && row.label.contains("Memory 93%") && row.label.contains("Since "), row.label)
        XCTAssertTrue(app.staticTexts["Recent"].exists, "The alert that ended earlier must be listed")
        capture("mobile-hub-attention-list")
        row.tap()
        XCTAssertTrue(app.staticTexts["BESZEL HISTORY"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Hub Studio'")).firstMatch.exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        try await hubControl("alert?name=resolved")
        refreshFromSettings(app)
        let one = expectation(for: NSPredicate(format: "label CONTAINS 'Needs attention: 1'"), evaluatedWith: strip)
        await fulfillment(of: [one], timeout: 30)
        tab.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains(" to "), "An ended alert must show when it started and ended: \(row.label)")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "attention-all-clear").firstMatch.exists)
        capture("mobile-hub-attention-recent")
    }

    @MainActor func testHubOutageIsNamedAndNeverAllClear() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: false)
        try await switchHub(to: "empty")
        refreshFromSettings(app)
        let tab = app.tabBars.buttons["Attention"], clear = app.descendants(matching: .any).matching(identifier: "attention-all-clear").firstMatch
        tab.tap()
        XCTAssertTrue(clear.waitForExistence(timeout: 30))
        app.tabBars.buttons["Dashboard"].tap()
        try await switchHub(to: "offline")
        refreshFromSettings(app)
        tab.tap()
        let gap = app.descendants(matching: .any).matching(identifier: "attention-gap-computers").firstMatch
        XCTAssertTrue(gap.waitForExistence(timeout: 30))
        XCTAssertFalse(clear.exists, "The app must not say All clear while the hub is unreachable")
        capture("mobile-hub-attention-offline")
    }

    @MainActor func testHubAccountWithoutComputersStaysSignedIn() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: false)
        try await switchHub(to: "empty")
        refreshFromSettings(app)
        XCTAssertTrue(app.staticTexts["No hosts visible"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["session-error"].exists)
        let counts = try await hubState().counts
        XCTAssertGreaterThan(counts["refresh_200", default: 0], 0, "The hub must confirm the session before the app says there are no computers")
        try await switchHub(to: "healthy")
        refreshFromSettings(app)
        XCTAssertTrue(app.buttons["host-hubserver000001"].waitForExistence(timeout: 30), "The same session must recover")
    }

    @MainActor func testHubOneFailedHistoryKeepsReadingsAndOldChart() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: false)
        let studio = app.buttons["host-hubstudio000001"]
        XCTAssertTrue(studio.waitForExistence(timeout: 20))
        XCTAssertTrue(studio.label.contains("24%"), studio.label)

        try await switchHub(to: "history-failing")
        refreshFromSettings(app)
        let updated = expectation(for: NSPredicate(format: "label CONTAINS '63%'"), evaluatedWith: studio)
        await fulfillment(of: [updated], timeout: 30)
        XCTAssertFalse(studio.label.contains("STALE • Last known"), "A fresh reading must not be marked stale")
        XCTAssertFalse(app.staticTexts["Showing last known values — connection interrupted"].exists)
        let server = app.buttons["host-hubserver000001"]
        XCTAssertTrue(server.label.contains("37%"))
        XCTAssertFalse(server.label.contains("STALE • Last known"))

        reveal(studio, in: app); studio.tap()
        let notice = app.descendants(matching: .any).matching(identifier: "history-unavailable").firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertTrue(notice.label.contains("last loaded samples"), notice.label)
        XCTAssertFalse(app.staticTexts["No history available"].exists, "The earlier chart must stay")
        capture("mobile-hub-history-failing")
    }

    @MainActor func testHubPausedComputerIsNeverCalledDown() async throws {
        continueAfterFailure = false
        try await resetHub()
        // Sized cards say the state in words. The next test finds another board and resets it.
        let app = XCUIApplication()
        app.launchArguments = ["--dashboard-json", #"{"version":1,"title":"Paused acceptance","columns":2,"cards":[{"id":"hosts","type":"hosts","size":"medium","binding":{"source":"beszel"}}]}"#,
                               "--deployment-json", #"{"version":1,"sources":[]}"#]
        app.launch()
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15))
        try signIn(to: app, remember: false)
        try await switchHub(to: "paused")
        refreshFromSettings(app)
        let studio = app.buttons["host-hubstudio000001"]
        let paused = expectation(for: NSPredicate(format: "label CONTAINS 'Paused'"), evaluatedWith: studio)
        await fulfillment(of: [paused], timeout: 30)
        // Whole words only: a symbol's spoken name may contain "down".
        let words = studio.label.components(separatedBy: CharacterSet(charactersIn: ",•\n")).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        XCTAssertFalse(words.contains("down"), studio.label)
        capture("mobile-hub-paused")
    }

    /// Opens a computer's detailed metrics from the dashboard.
    @MainActor private func openDetails(of hostID: String, in app: XCUIApplication) {
        let host = app.buttons["host-" + hostID]
        for _ in 0..<18 where !host.isHittable { app.scrollViews.firstMatch.swipeDown() }
        reveal(host, in: app); host.tap()
        let detail = app.buttons["detailed-metrics"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        reveal(detail, in: app); detail.tap()
        XCTAssertTrue(app.staticTexts["BESZEL DETAILS • Live source"].waitForExistence(timeout: 5))
    }

    @MainActor private func chooseRange(_ title: String, in app: XCUIApplication) {
        let picker = app.descendants(matching: .any).matching(identifier: "detail-range-picker").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        // A segment may be named by its short text or its spoken text.
        let segment = picker.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", title, String(title.filter { !" ".contains($0) }.prefix { $0.isNumber }) + (title.hasSuffix("days") ? "d" : "h"))).firstMatch
        XCTAssertTrue(segment.waitForExistence(timeout: 5), "No \(title) segment")
        segment.tap()
    }

    @MainActor func testHubLongHistoryShowsWhenLastNightsPeakWas() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: false)
        openDetails(of: "hubserver000001", in: app)
        var counts = try await hubState().counts
        XCTAssertNil(counts["stats_20m_200"], "Longer history must load only when someone asks for it")

        chooseRange("24 hours", in: app)
        let peak = app.staticTexts["detail-chart-peak"]
        let shown = expectation(for: NSPredicate { _, _ in
            // Times may use a narrow no-break space before AM.
            peak.exists && peak.label.components(separatedBy: .whitespaces).joined(separator: " ") == "Peak 91% at 3:12 AM"
        }, evaluatedWith: nil)
        await fulfillment(of: [shown], timeout: 20)
        counts = try await hubState().counts
        XCTAssertEqual(counts["stats_20m_200"], 1)
        capture("mobile-hub-24-hours")

        let picker = app.buttons["detail-metric-picker"]
        picker.tap()
        app.buttons["Memory utilization"].firstMatch.tap()
        let title = app.staticTexts["detail-selected-metric"]
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Memory utilization", timeout: 5))
        chooseRange("7 days", in: app)
        XCTAssertTrue(peak.waitForExistence(timeout: 10))
        let averaged = expectation(for: NSPredicate { _, _ in peak.exists && peak.label.hasPrefix("Peak 52% at ") }, evaluatedWith: nil)
        await fulfillment(of: [averaged], timeout: 20)
        XCTAssertEqual(title.label, "Memory utilization", "Changing range must keep the chosen metric")
        counts = try await hubState().counts
        XCTAssertEqual(counts["stats_120m_200"], 1)
        capture("mobile-hub-7-days")
    }

    @MainActor func testHubFailedRangeKeepsChartAndRetries() async throws {
        continueAfterFailure = false
        try await resetHub()
        let app = launchStandardBoard()
        try signIn(to: app, remember: false)
        openDetails(of: "hubstudio000001", in: app)
        chooseRange("24 hours", in: app)
        let averaged = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Each point is an average")).firstMatch
        XCTAssertTrue(averaged.waitForExistence(timeout: 20))

        try await switchHub(to: "history-failing")
        chooseRange("30 days", in: app)
        let error = app.descendants(matching: .any).matching(identifier: "detail-range-error").firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 20))
        XCTAssertTrue(error.label.contains("30 days could not be loaded. Still showing 24 hours."), error.label)
        XCTAssertTrue(app.staticTexts["detail-chart-peak"].exists, "A failure must keep the previous chart")
        capture("mobile-hub-range-failed")

        try await switchHub(to: "healthy")
        let retry = app.buttons["detail-range-retry"]
        reveal(retry, in: app); retry.tap()
        XCTAssertTrue(error.wait(for: \.exists, toEqual: false, timeout: 20), "Retry must load the range")
        // The message also goes away while the retry runs, so wait for the hub's answer.
        var counts = try await hubState().counts
        for _ in 0..<20 where counts["stats_480m_200"] == nil {
            try await Task.sleep(for: .milliseconds(500))
            counts = try await hubState().counts
        }
        XCTAssertGreaterThan(counts["stats_480m_500", default: 0], 0)
        XCTAssertGreaterThan(counts["stats_480m_200", default: 0], 0)
        XCTAssertTrue(app.staticTexts["detail-chart-peak"].waitForExistence(timeout: 10))
        XCTAssertFalse(error.exists, "The retried range must stay loaded")
    }

    @MainActor func testRangePickerAccessibilityAtLargestTextAndRightToLeft() throws {
        continueAfterFailure = false
        let standard = launchStandardBoard()
        standard.terminate()
        for arguments in [["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
                          ["--preview-rtl", "-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"]] {
            let app = XCUIApplication()
            app.launchArguments = arguments
            app.launch()
            let host = app.buttons["host-fixture-0"]
            XCTAssertTrue(host.waitForExistence(timeout: 10))
            reveal(host, in: app); host.tap()
            let detail = app.buttons["detailed-metrics"]
            XCTAssertTrue(detail.waitForExistence(timeout: 5))
            reveal(detail, in: app); detail.tap()
            let picker = app.descendants(matching: .any).matching(identifier: "detail-range-picker").firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            reveal(picker, in: app)
            capture("mobile-range-picker-accessibility")
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .textClipped])
            app.terminate()
        }
    }

    private static let hubEmail = "hub-e2e@example.invalid"

    private struct HubState: Decodable {
        let scenario: String
        let counts: [String: Int]
    }

    /// The runner starts the hub. A missing origin is a failure, never a skip.
    @MainActor private func hubOrigin() throws -> String {
        try XCTUnwrap(ProcessInfo.processInfo.environment["MIRADITA_HUB_ORIGIN"], "Run these tests with scripts/e2e")
    }

    @MainActor @discardableResult private func hubControl(_ route: String, method: String = "POST") async throws -> HubState {
        var request = URLRequest(url: try XCTUnwrap(URL(string: hubOrigin() + "/__fixture__/" + route)))
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, "Hub fixture rejected \(route)")
        return try JSONDecoder().decode(HubState.self, from: data)
    }
    @MainActor private func resetHub() async throws { try await hubControl("reset") }
    @MainActor private func switchHub(to scenario: String) async throws { try await hubControl("scenario?name=" + scenario) }
    @MainActor private func hubState() async throws -> HubState { try await hubControl("state", method: "GET") }

    /// Types once. Text the app loses or a field that never takes focus must fail here, not be retyped.
    @MainActor private func enterText(_ text: String, into field: XCUIElement) {
        field.tap()
        let focus = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [focus], timeout: 10), .completed, "\(field) must take keyboard focus")
        field.typeText(text)
        // A secure field reports one bullet for each character.
        let expected = field.elementType == .secureTextField ? String(repeating: "\u{2022}", count: text.count) : text
        waitForValue(expected, on: field)
    }

    /// Types every value like a person would, then presses Connect.
    /// The app keeps the last server address, so replace the one an earlier test typed.
    @MainActor private func replaceServer(_ server: XCUIElement, with address: String) {
        let previous = server.value as? String ?? ""
        server.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        if previous.hasPrefix("http://127.0.0.1:") {
            server.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        server.typeText(address)
        XCTAssertEqual(server.value as? String, address)
    }

    @MainActor private func submitSignIn(to app: XCUIApplication, password: String, remember: Bool) throws {
        let origin = try hubOrigin()
        openSettings(app)
        let connection = app.buttons["settings-connection"]
        reveal(connection, in: app); connection.tap()
        let server = app.textFields["beszel-server"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        replaceServer(server, with: origin)
        let email = app.textFields["Beszel account email"]
        reveal(email, in: app); email.tap(); email.typeText(Self.hubEmail)
        let secret = app.secureTextFields["Password"]
        reveal(secret, in: app); secret.tap(); secret.typeText(password)
        let toggle = app.switches["remember-beszel-session"]
        reveal(toggle, in: app)
        if toggle.value as? String != (remember ? "1" : "0") { flip(toggle, to: remember ? "1" : "0") }
        tapBarButton("sign-in-submit", title: "Connect to Beszel", in: app)
    }

    @MainActor private func signIn(to app: XCUIApplication, remember: Bool) throws {
        forgetAfterTest(app)
        try submitSignIn(to: app, password: "synthetic-hub-only", remember: remember)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 20), "Sign-in must return to Settings")
        waitUntilHittable(app.navigationBars["Settings"].buttons["settings-close"])
        closeSettings(app)
        XCTAssertTrue(app.buttons["host-hubserver000001"].waitForExistence(timeout: 20))
    }

    /// Someone who signed in sees no sample data until they forget the session, and the simulator
    /// keeps that between tests.
    @MainActor private func forgetAfterTest(_ app: XCUIApplication) {
        addTeardownBlock { @MainActor in
            app.terminate(); app.launchArguments = []; app.launch()
            if !app.buttons["host-fixture-0"].waitForExistence(timeout: 5) { self.disconnectAndForget(app) }
            app.terminate()
        }
    }

    @MainActor private func disconnectAndForget(_ app: XCUIApplication) {
        openSettings(app)
        let disconnect = app.buttons["settings-disconnect"]
        reveal(disconnect, in: app)
        waitForValue("Ready", on: disconnect)
        disconnect.tap()
        let confirm = app.alerts.buttons["Disconnect and forget"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(disconnect.wait(for: \.exists, toEqual: false, timeout: 10))
        closeSettings(app)
    }

    @MainActor private func refreshFromSettings(_ app: XCUIApplication) {
        openSettings(app)
        let refresh = app.buttons["settings-refresh"]
        waitForValue("Ready", on: refresh)
        refresh.tap()
        closeSettings(app)
    }

    /// Taps a control only through the named navigation bar, never a copy in the content.
    @MainActor private func tapBarButton(_ identifier: String, title: String, in app: XCUIApplication) {
        let button = app.navigationBars[title].buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "\(identifier) must be in the \(title) navigation bar")
        waitUntilHittable(button)
        button.tap()
    }

    @MainActor private func waitUntilHittable(_ element: XCUIElement) {
        // A busy machine can spend the whole wait on one predicate poll; accept a ready element now.
        if element.exists && element.isHittable { return }
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, "\(element) must be reachable without scrolling")
    }

    @MainActor private func waitForValue(_ value: String, on element: XCUIElement) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed, "\(element) must become \(value)")
    }

    @MainActor private func assertBarAction(_ identifier: String, title: String,
                                            staysPutWhileScrollingTo last: XCUIElement, in app: XCUIApplication) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "\(title) must be a native navigation title")
        let action = bar.buttons[identifier]
        XCTAssertTrue(action.waitForExistence(timeout: 5), "\(identifier) must be in the \(title) navigation bar")
        waitUntilHittable(action)
        for _ in 0..<18 where !(last.exists && last.isHittable) { dragContentUp(in: app) }
        XCTAssertTrue(last.exists && last.isHittable, "\(title) must scroll to its last content")
        XCTAssertTrue(action.exists && action.isHittable, "\(identifier) must stay in the bar after scrolling \(title)")
    }

    /// A Form toggle's element can span its row, so tap the switch itself when it is exposed.
    @MainActor private func flip(_ toggle: XCUIElement, to value: String) {
        let knob = toggle.switches.firstMatch
        (knob.exists ? knob : toggle).tap()
        waitForValue(value, on: toggle)
    }

    @MainActor private func openGridOptions(_ app: XCUIApplication) {
        let arrange = app.buttons["dashboard-arrange-open"]
        if !arrange.exists {
            let edit = app.buttons["dashboard-edit-open"]
            XCTAssertTrue(edit.waitForExistence(timeout: 10))
            edit.tap()
        }
        XCTAssertTrue(arrange.waitForExistence(timeout: 5))
        waitUntilHittable(arrange)
        arrange.tap()
        let options = app.navigationBars.buttons["layout-grid-options"]
        XCTAssertTrue(options.waitForExistence(timeout: 5), "Grid options must be in the layout editor's navigation bar")
        waitUntilHittable(options)
        options.tap()
        XCTAssertTrue(app.navigationBars["Grid options"].waitForExistence(timeout: 5))
        let paging = app.buttons["layout-screen-paging"]
        XCTAssertTrue(paging.waitForExistence(timeout: 5))
        waitUntilHittable(paging)
    }

    /// Closes Grid options, then leaves the editor through its Cancel or Done bar button.
    @MainActor private func closeLayoutEditor(_ identifier: String, in app: XCUIApplication) {
        tapBarButton("layout-grid-close", title: "Grid options", in: app)
        XCTAssertTrue(app.navigationBars["Grid options"].wait(for: \.exists, toEqual: false, timeout: 5))
        let action = app.navigationBars.buttons[identifier]
        XCTAssertTrue(action.waitForExistence(timeout: 5), "\(identifier) must be in the layout editor's navigation bar")
        waitUntilHittable(action)
        action.tap()
        XCTAssertTrue(action.wait(for: \.exists, toEqual: false, timeout: 5), "\(identifier) must close the layout editor")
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
        tapBarButton("metric-visibility-close", title: "Card layout & metrics", in: app)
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

    /// Many long-named sources, unreachable and rejected ones included, must stay inside the screen.
    @MainActor func testHomepageSourcesFitTheScreenWithManyLongSources() {
        continueAfterFailure = false
        let origin = "http://127.0.0.1:8791"
        let titles = ["Living room media server download queue and library statistics",
                      "NAS", "Reverse-proxy-for-the-whole-house-with-an-unbroken-hostname.internal.example",
                      "Backup status", "Home automation energy dashboard (upstairs and garage)",
                      "DNS filter", "Photo library indexing workers", "Printer"]
        let sources = titles.enumerated().map { index, title -> [String: Any] in
            let endpoint = index % 4 == 1 ? "http://127.0.0.1:9/offline" : index % 4 == 2 ? origin + "/unauthorized" : origin + "/ok/a/rather/long/path/to/the/widget/summary/endpoint"
            return ["id": "source-\(index)", "title": title, "presentation": "statistics", "endpoint": endpoint, "staleAfter": 180,
                    "fields": [["key": "observed", "label": "Observed", "kind": "count", "unit": "jobs", "detail": ""]]]
        }
        let cards = titles.indices.map { ["id": "card-\($0)", "type": "statistics", "title": titles[$0], "binding": ["source": "source-\($0)"]] as [String: Any] }
        func json(_ object: [String: Any]) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self) }
        let app = XCUIApplication()
        let deployment = json(["version": 1, "sources": sources, "boardURL": origin + "/a/very/long/homepage/board/endpoint/path/api/services"])
        let board = json(["version": 1, "title": "Sources", "columns": 3, "cards": cards])
        for (suffix, extra) in [("", [String]()), ("-large-text", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])] {
            app.launchArguments = ["--deployment-json", deployment, "--dashboard-json", board] + extra
            app.launch()
            XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 20))
            sleep(4)
            capture("home" + suffix)
            openSettings(app)
            capture("settings" + suffix)
            let row = app.buttons["settings-sources"]
            reveal(row, in: app); row.tap()
            XCTAssertTrue(app.navigationBars["Source configuration"].waitForExistence(timeout: 5))
            sleep(1)
            capture("sources" + suffix)
            assertFitsWidth(app)
            for page in 1...6 where !app.buttons["deployment-reload"].isHittable {
                dragContentUp(in: app); capture("sources-page\(page)" + suffix)
            }
            let advanced = app.buttons["deployment-advanced"]
            for _ in 0..<10 where !(advanced.exists && advanced.isHittable) { dragContentDown(in: app) }
            reveal(advanced, in: app); advanced.tap()
            dragContentUp(in: app); capture("sources-advanced" + suffix)
            assertFitsWidth(app)
            let credentials = app.buttons["deployment-source-credentials"]
            for _ in 0..<12 where !(credentials.exists && credentials.isHittable) { dragContentDown(in: app) }
            reveal(credentials, in: app); credentials.tap()
            XCTAssertTrue(app.navigationBars["Source credentials"].waitForExistence(timeout: 5))
            capture("credentials" + suffix)
            assertFitsWidth(app)
            let add = app.buttons.matching(identifier: "source-connection-add").firstMatch
            reveal(add, in: app); add.tap()
            XCTAssertTrue(app.navigationBars["Source connection"].waitForExistence(timeout: 5))
            capture("connection" + suffix)
            dragContentUp(in: app); capture("connection-page1" + suffix)
            assertFitsWidth(app)
            app.terminate()
        }
    }

    @MainActor private func assertFitsWidth(_ app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        for text in app.staticTexts.allElementsBoundByIndex where text.exists && text.isHittable {
            XCTAssertGreaterThanOrEqual(text.frame.minX, window.minX - 1, text.label)
            XCTAssertLessThanOrEqual(text.frame.maxX, window.maxX + 1, text.label)
        }
    }

    @MainActor private func dragContentDown(in app: XCUIApplication) {
        let frame = activeScrollView(in: app).frame.intersection(app.frame)
        let x = frame.minX + frame.width * 0.94 - app.frame.minX
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: x, dy: frame.minY + frame.height * 0.3 - app.frame.minY))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: frame.minY + frame.height * 0.85 - app.frame.minY)))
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
        waitUntilHittable(advanced)
        // A tap that lands while the list is still coasting only stops the scroll.
        var frame = CGRect.null
        for _ in 0..<25 where advanced.frame != frame {
            frame = advanced.frame
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        }
        advanced.tap()
        XCTAssertTrue(advanced.wait(for: \.label, toEqual: "Hide advanced options", timeout: 10), "One tap must open advanced options")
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
        XCTAssertTrue(app.navigationBars["Dashboard setup"].waitForExistence(timeout: 5))
    }

    @MainActor private func closeConfiguration(_ app: XCUIApplication) {
        tapBarButton("configuration-close", title: "Dashboard setup", in: app)
        closeSettings(app)
    }

    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        // Drag the edge of the visible scroll view, avoiding the nested JSON editor.
        for _ in 0..<18 {
            if element.exists && (element.elementType == .staticText || element.isHittable) { return }
            dragContentUp(in: app)
        }
        capture("mobile-reveal-failure")
        // The log is the only evidence a hosted run keeps. It holds synthetic data only.
        XCTFail("Could not reveal \(element)\n\(app.debugDescription)")
    }

    @MainActor private func dragContentUp(in app: XCUIApplication) {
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

    /// The frontmost page-sized scroll container, whichever type SwiftUI uses for it:
    /// a Form or List is a collection view, a ScrollView is a scroll view.
    @MainActor private func activeScrollView(in app: XCUIApplication) -> XCUIElement {
        let types: [XCUIElement.ElementType] = [.scrollView, .collectionView, .table]
        let containers = app.descendants(matching: .any).matching(NSCompoundPredicate(
            orPredicateWithSubpredicates: types.map { NSPredicate(format: "elementType == %lu", $0.rawValue) }))
        // Size excludes keyboard suggestion strips and other small nested scrollers.
        let pages = containers.allElementsBoundByIndex.filter {
            let visible = $0.frame.intersection(app.frame)
            return visible.width > app.frame.width * 0.6 && visible.height > 200
        }
        // A sheet follows the dashboard it covers. The keyboard can cover a form's
        // center, so fall back to the last page when none reports itself hittable.
        return pages.last(where: { $0.isHittable }) ?? pages.last ?? app.scrollViews.firstMatch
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
