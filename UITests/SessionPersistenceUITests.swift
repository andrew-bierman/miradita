import XCTest

/// Opt-in integration against tools/test-beszel-session-server.py, never a real hub.
final class SessionPersistenceUITests: XCTestCase {
    @MainActor
    func testRememberRelaunchAndForgetWithLoopbackFixture() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["BESZELTV_SESSION_FIXTURE"] == "1",
              let origin = environment["BESZELTV_SESSION_FIXTURE_ORIGIN"],
              let components = URLComponents(string: origin),
              components.scheme == "http", components.host == "127.0.0.1",
              let port = components.port, (1...65535).contains(port),
              components.path.isEmpty, components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else {
            throw XCTSkip("Requires explicitly enabled127.0.0.1 synthetic fixture server")
        }
        let before = try await counters(origin)
        XCTAssertEqual(before["auth_200", default: 0], 0, "Use a fresh fixture server for this test")
        continueAfterFailure = false
        let app = XCUIApplication()
        let fixtureArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                "-dashboard.configuration.v1", "fixture-only",
                                "-dashboard.deployment.v1", "fixture-only"]
        app.launchArguments = fixtureArguments
        app.launch()
        // Recover only this fixture after an interrupted prior test; never touch another account.
        if app.buttons["host-sessionfixture1"].waitForExistence(timeout: 5) {
            try Self.forgetFixtureIfPresent(app)
            app.terminate()
            app.launch()
        }
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15), "Dedicated simulator must start in demo with no saved real session")
        try Self.assertConnectionSummary(app, connected: false)
        // Cleanup runs even after a failed assertion; only our unmistakable fixture
        // host may authorize forgetting. Never clear an unrelated saved account.
        addTeardownBlock { @MainActor in
            try Self.forgetFixtureIfPresent(app)
            app.terminate()
        }
        try Self.openSettings(app)
        try Self.select(app.buttons["settings-connection"])
        guard app.textFields["beszel-server"].waitForExistence(timeout: 5) else { throw NSError(domain: "SessionUITest", code: 4) }
        // Use normal user entry, replacing only a previous loopback fixture URL.
        let previous = app.textFields["beszel-server"].value as? String ?? ""
        let existingFixture = previous.hasPrefix("http://127.0.0.1:")
        guard existingFixture || previous.isEmpty || previous == "Beszel server URL" else {
            throw XCTSkip("Isolated simulator contains an unrelated server selection")
        }
        let erase = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existingFixture ? previous.count : 0)
        try enter(erase + origin + "/", into: app.textFields["beszel-server"], app: app)
        XCTAssertEqual(app.textFields["beszel-server"].value as? String, origin + "/")
        try enter("session-e2e@example.invalid", into: app.textFields["Beszel account email"], app: app)
        try enter("synthetic-test-only", into: app.secureTextFields["Password"], app: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "remember-beszel-session").firstMatch.exists)
        let submit = app.buttons["sign-in-submit"]
        guard submit.isEnabled else {
            print("SYNTHETIC_FORM emailLength=\((app.textFields["Beszel account email"].value as? String ?? "").count) passwordDisplayLength=\((app.secureTextFields["Password"].value as? String ?? "").count) keyboardVisible=\(app.keyboards.firstMatch.exists)")
            XCTFail("Filled synthetic sign-in form must enable Connect")
            throw NSError(domain: "SessionUITestDisabledSubmit", code: 1)
        }
        focus(submit, in: app)
        guard Self.isFocused(submit) else { throw NSError(domain: "SessionUITestSubmitFocus", code: 1) }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 20))
        try Self.assertConnectionSummary(app, connected: true)
        XCTAssertTrue(app.buttons["host-sessionfixture1"].waitForExistence(timeout: 20))
        let signedIn = try await counters(origin)
        XCTAssertEqual(signedIn["auth_200"], 1)
        let firstSystems = signedIn["systems_200", default: 0]
        XCTAssertGreaterThan(firstSystems, 0)

        if environment["BESZELTV_REFRESH_LAYOUT_CHECK"] == "1" {
            try Self.checkSettingsRefresh(app, host: app.buttons["host-sessionfixture1"], count: 1)
        }

        app.terminate()
        app.launchArguments = fixtureArguments // No origin, login or token injected.
        app.launch()
        XCTAssertTrue(app.buttons["host-sessionfixture1"].waitForExistence(timeout: 20), "Keychain session must restore the fixture host")
        try Self.assertConnectionSummary(app, connected: true)
        let restored = try await counters(origin)
        XCTAssertEqual(restored["auth_200"], 1, "Restoration must reuse the session without another password login")
        XCTAssertGreaterThan(restored["systems_200", default: 0], firstSystems)
        try Self.forgetFixtureIfPresent(app)
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["host-sessionfixture1"].exists)
        try Self.assertConnectionSummary(app, connected: false)
        let afterForget = try await counters(origin)
        XCTAssertEqual(afterForget["auth_200"], 1)
    }

    /// Opt-in paired-device acceptance. Credentials enter inside the app, never XCTest.
    /// The runner must keep screenshots/attachments disabled (keepNever).
    @MainActor func testCaptureInstalledViewEditSettings() throws {
        guard ProcessInfo.processInfo.environment["BESZELTV_SAFE_UI_CAPTURE"] == "1" else {
            throw XCTSkip("Requires explicit safe installed-state capture authorization")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let hosts = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'host-' AND NOT identifier BEGINSWITH 'host-fixture-'"))
        XCTAssertTrue(hosts.firstMatch.waitForExistence(timeout: 30))
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        // Only the overview and administrative menu, never endpoints, sign-in,
        // configuration text or credentials. This test never changes saved data.
        capture("physical-view")
        try Self.select(hosts.firstMatch)
        XCTAssertTrue(app.staticTexts["BESZEL HISTORY"].waitForExistence(timeout: 10))
        capture("physical-host-detail")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(hosts.firstMatch.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5))
        capture("physical-edit")
        try Self.select(app.buttons["dashboard-settings-open"])
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        capture("physical-settings")
        try Self.closeSettingsAndView(app)
    }

    @MainActor func testRealAccountRemoteSubmitHistoryAndRestoration() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["BESZELTV_REAL_ACCEPTANCE"] == "1" else {
            throw XCTSkip("Requires explicit paired-device acceptance setup and disabled attachments")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch() // Preserve all personal preferences and source configuration.
        let restoreOnly = environment["BESZELTV_REAL_RESTORE_ONLY"] == "1"
        let hosts = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'host-' AND NOT identifier BEGINSWITH 'host-fixture-'"))
        if restoreOnly {
            // Never open sign-in or submit a password in restore-only acceptance.
            guard hosts.firstMatch.waitForExistence(timeout: 30) else {
                throw NSError(domain: "RealAcceptance", code: 8)
            }
        } else {
            try Self.openSettings(app)
            let summary = app.buttons["settings-connection"]
            guard summary.label.contains("Not connected") else { throw NSError(domain: "RealAcceptance", code: 9) }
            try Self.select(summary)
            let submit = app.buttons["sign-in-submit"]
            guard submit.waitForExistence(timeout: 10), submit.wait(for: \.isEnabled, toEqual: true, timeout: 10) else {
                // No AX dump or user/server response logging, even on failure.
                throw NSError(domain: "RealAcceptance", code: 3)
            }
            try Self.select(submit)
            guard app.buttons["settings-refresh"].waitForExistence(timeout: 30) else {
                throw NSError(domain: "RealAcceptance", code: 5)
            }
            try Self.closeSettingsAndView(app)
        }
        guard hosts.firstMatch.waitForExistence(timeout: 30) else { throw NSError(domain: "RealAcceptance", code: 5) }
        XCTAssertEqual(hosts.count, 2, "Expected two real computer cards")
        try Self.assertConnectionSummary(app, connected: true)
        if environment["BESZELTV_SETTINGS_ROUTES_CHECK"] == "1" {
            try Self.openSettings(app)
            for (route, destination, close) in [
                ("settings-sources", "deployment-board-url", "deployment-close"),
                ("settings-layout", "metric-visibility-close", "metric-visibility-close"),
                ("settings-advanced", "configuration-close", "configuration-close")
            ] {
                try Self.select(app.buttons[route])
                XCTAssertTrue(app.descendants(matching: .any).matching(identifier: destination).firstMatch.waitForExistence(timeout: 10))
                if route == "settings-sources" {
                    // Cross a real polling interval with no remote input. A
                    // disappearing destination here distinguishes refresh from focus traversal.
                    for _ in 0..<35 {
                        Thread.sleep(forTimeInterval: 1)
                        guard app.descendants(matching: .any).matching(identifier: destination).firstMatch.exists else {
                            throw NSError(domain: "SettingsRoutePolling", code: 1)
                        }
                    }
                    print("PHYSICAL_SETTINGS sourceRouteSurvivedPollingSeconds=35")
                }
                let closeControl = app.buttons[close]
                // These editors are vertical forms. Traverse their actual controls
                // downwards instead of sweeping into native navigation chrome.
                for _ in 0..<30 {
                    guard closeControl.exists else { throw NSError(domain: "SettingsRouteDismissed", code: 1) }
                    if Self.isFocused(closeControl) { break }
                    XCUIRemote.shared.press(.down)
                }
                try Self.select(closeControl)
                XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 10))
            }
            try Self.closeSettingsAndView(app)
            print("PHYSICAL_SETTINGS readOnlyRoutes=3 savedSettingsUnmodified=true")
        }
        if environment["BESZELTV_REAL_REFRESH_CHECK"] == "1" {
            let host = hosts.firstMatch
            try Self.checkSettingsRefresh(app, host: host, count: 3)
            focus(host, in: app)
            guard host.hasFocus else { throw NSError(domain: "RealAcceptance", code: 6) }
            let baseline = host.frame
            var largestShift: CGFloat = 0
            // Observe across the production 30-second polling interval, on content,
            // not the Settings sheet. No network interruption or injected metrics.
            for _ in 0..<35 {
                Thread.sleep(forTimeInterval: 1)
                largestShift = max(largestShift, abs(host.frame.minY - baseline.minY))
                XCTAssertTrue(host.hasFocus, "Polling must preserve the focused host")
                XCTAssertFalse(app.staticTexts["dashboard-source-summary"].exists)
                XCTAssertFalse(app.buttons["Refresh"].exists)
            }
            print("PHYSICAL_REFRESH maxCardShift=\(largestShift) manualRefreshes=3 observationSeconds=35")
            XCTAssertLessThanOrEqual(largestShift, 1)
        }
        for index in 0..<2 {
            let host = hosts.element(boundBy: index)
            focus(host, in: app)
            guard host.hasFocus else { throw NSError(domain: "RealAcceptance", code: 6) }
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.staticTexts["BESZEL HISTORY"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts["CPU & memory • Latest 60 samples"].exists)
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(host.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        }
        XCUIRemote.shared.press(.home)
        app.activate()
        XCTAssertTrue(hosts.firstMatch.waitForExistence(timeout: 15))
        app.terminate(); app.launch()
        XCTAssertTrue(hosts.firstMatch.waitForExistence(timeout: 30), "Real app Keychain must restore without another credential entry")
        XCTAssertEqual(hosts.count, 2)
        try Self.assertConnectionSummary(app, connected: true)
        if environment["BESZELTV_REAL_FORGET"] == "1" {
            try Self.openSettings(app)
            try Self.confirmForget(app)
            try Self.closeSettingsAndView(app)
            XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15))
            app.terminate(); app.launch()
            XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15))
            try Self.assertConnectionSummary(app, connected: false)
            XCTAssertFalse(hosts.firstMatch.exists)
        }
        // Leave the app visible in View. No screenshots, text injection or private AX dumps.
    }

    @MainActor
    private func counters(_ origin: String) async throws -> [String: Int] {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 5
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(from: URL(string: origin + "/__fixture__/counts")!)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        struct Report: Decodable { let fixture: String; let counts: [String: Int] }
        let report = try JSONDecoder().decode(Report.self, from: data)
        XCTAssertEqual(report.fixture, "beszel-session-e2e-v1")
        return report.counts
    }

    @MainActor
    private func enter(_ text: String, into field: XCUIElement, app: XCUIApplication) throws {
        // Choosing a remembered username can advance directly to the password keyboard.
        if text == "synthetic-test-only", app.keyboards.firstMatch.exists,
           app.secureTextFields.firstMatch.exists {
            app.typeText(text)
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.keyboards.firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
            return
        }
        focus(field, in: app)
        XCUIRemote.shared.press(.select)
        let keyboard = app.keyboards.firstMatch
        // tvOS remembers synthetic email entries in its native account picker.
        // Select only this test's exact address, never another saved entry.
        if text == "session-e2e@example.invalid", app.cells[text].waitForExistence(timeout: 2) {
            let savedFixture = app.cells[text]
            guard savedFixture.hasFocus else { throw NSError(domain: "SessionUITest", code: 2) }
            XCUIRemote.shared.press(.select)
            XCTAssertEqual(field.value as? String, text)
            return
        }
        guard keyboard.waitForExistence(timeout: 15) else {
            XCTFail("Native text-entry keyboard did not appear")
            throw NSError(domain: "SessionUITest", code: 1)
        }
        app.typeText(text)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(keyboard.wait(for: \.exists, toEqual: false, timeout: 5))
    }

    @MainActor
    private func focus(_ target: XCUIElement, in app: XCUIApplication) {
        Self.focusControl(target)
    }

    @MainActor
    private static func isFocused(_ target: XCUIElement) -> Bool {
        if target.hasFocus { return true }
        guard !target.identifier.isEmpty, target.elementType == .button else { return false }
        let rows = XCUIApplication().cells.containing(.button, identifier: target.identifier)
        return rows.count == 1 && rows.firstMatch.hasFocus
    }

    @MainActor
    private static func focusControl(_ target: XCUIElement) {
        if isFocused(target) { return }
        for direction in [XCUIRemote.Button.up, .right, .up, .left, .down, .right, .left, .up] {
            let steps = direction == .down ? 40 : 8
            for _ in 0..<steps {
                if target.exists && isFocused(target) { return }
                XCUIRemote.shared.press(direction)
            }
        }
        XCTAssertTrue(isFocused(target), "Must focus actual remote control or its unique native List row before Select")
    }

    @MainActor
    private static func openSettings(_ app: XCUIApplication) throws {
        if app.buttons["settings-refresh"].exists { return }
        if !app.buttons["dashboard-settings-open"].exists {
            XCUIRemote.shared.press(.menu)
            guard app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5) else {
                throw NSError(domain: "SettingsRemote", code: 2)
            }
        }
        try select(app.buttons["dashboard-settings-open"])
        guard app.buttons["settings-refresh"].waitForExistence(timeout: 10) else {
            throw NSError(domain: "SettingsRemote", code: 1)
        }
    }

    @MainActor
    private static func closeSettingsAndView(_ app: XCUIApplication) throws {
        try select(app.buttons["settings-close"])
        try select(app.buttons["dashboard-edit-done"])
        XCTAssertTrue(app.buttons["dashboard-edit-done"].wait(for: \.exists, toEqual: false, timeout: 5))
    }

    @MainActor
    private static func assertConnectionSummary(_ app: XCUIApplication, connected: Bool) throws {
        try openSettings(app)
        let summary = app.buttons["settings-connection"]
        let expected = connected ? "Connected" : "Not connected"
        let predicate = NSPredicate(format: "label CONTAINS %@", expected)
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: summary)], timeout: 10), .completed)
        try closeSettingsAndView(app)
    }

    @MainActor
    private static func select(_ target: XCUIElement) throws {
        // List rows may be virtualized until remote navigation brings them onscreen.
        _ = target.waitForExistence(timeout: 2)
        focusControl(target)
        guard isFocused(target) else { throw NSError(domain: "SettingsRemote", code: 3) }
        XCUIRemote.shared.press(.select)
    }

    @MainActor
    private static func confirmForget(_ app: XCUIApplication) throws {
        try select(app.buttons["settings-disconnect"])
        let confirm = app.alerts.buttons.matching(identifier: "Disconnect and forget").firstMatch
        try select(confirm)
        XCTAssertTrue(confirm.wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertTrue(app.buttons["settings-disconnect"].wait(for: \.exists, toEqual: false, timeout: 10))
    }

    @MainActor
    private static func checkSettingsRefresh(_ app: XCUIApplication, host: XCUIElement, count: Int) throws {
        focusControl(host)
        guard host.hasFocus else { throw NSError(domain: "SettingsRemote", code: 4) }
        let baseline = host.frame
        try openSettings(app)
        let refresh = app.buttons["settings-refresh"]
        focusControl(refresh)
        guard isFocused(refresh) else { throw NSError(domain: "SettingsRemote", code: 5) }
        for _ in 0..<count {
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Ready"), object: refresh)], timeout: 20), .completed)
            let completed = app.staticTexts["settings-host-refresh-completed"]
            XCTAssertTrue(completed.exists)
            let previous = completed.value as? String ?? ""
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(isFocused(refresh), "Refreshing must retain Settings button focus")
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value != %@", previous), object: completed)], timeout: 20), .completed,
                "A manual refresh must complete a new successful production-client fetch")
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Ready"), object: refresh)], timeout: 20), .completed)
            XCTAssertTrue(isFocused(refresh))
        }
        try closeSettingsAndView(app)
        focusControl(host)
        guard host.hasFocus else { throw NSError(domain: "SettingsRemote", code: 6) }
        XCTAssertEqual(host.frame.minY, baseline.minY, accuracy: 1, "Returning from refresh must preserve root card position")
        XCTAssertEqual(host.frame.minX, baseline.minX, accuracy: 1)
        XCTAssertEqual(host.frame.width, baseline.width, accuracy: 1)
        XCTAssertEqual(host.frame.height, baseline.height, accuracy: 1)
    }

    @MainActor
    private static func forgetFixtureIfPresent(_ app: XCUIApplication) throws {
        guard app.buttons["host-sessionfixture1"].exists else { return }
        try openSettings(app)
        try confirmForget(app)
        try closeSettingsAndView(app)
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10), "Synthetic Keychain session cleanup must complete")
    }
}
