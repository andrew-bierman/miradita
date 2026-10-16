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
            Self.forgetFixtureIfPresent(app)
            app.terminate()
            app.launch()
        }
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15), "Dedicated simulator must start in demo with no saved real session")
        XCTAssertEqual(app.buttons["connection"].label, "Connect")
        // Cleanup runs even after a failed assertion; only our unmistakable fixture
        // host may authorize forgetting. Never clear an unrelated saved account.
        addTeardownBlock { @MainActor in
            Self.forgetFixtureIfPresent(app)
            app.terminate()
        }
        XCTAssertTrue(app.buttons["connection"].isEnabled)
        focus(app.buttons["connection"], in: app)
        guard app.buttons["connection"].hasFocus else { throw NSError(domain: "SessionUITest", code: 3) }
        XCUIRemote.shared.press(.select)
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
        focus(app.buttons["sign-in-submit"], in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["host-sessionfixture1"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.buttons["connection"].label, "Disconnect and forget")
        let signedIn = try await counters(origin)
        XCTAssertEqual(signedIn["auth_200"], 1)
        let firstSystems = signedIn["systems_200", default: 0]
        XCTAssertGreaterThan(firstSystems, 0)

        if environment["BESZELTV_REFRESH_LAYOUT_CHECK"] == "1" {
            let refresh = app.buttons["Refresh"]
            focus(refresh, in: app)
            XCTAssertTrue(refresh.hasFocus)
            let host = app.buttons["host-sessionfixture1"]
            let restingFrame = host.frame
            XCUIRemote.shared.press(.select)
            let refreshingFrame = host.frame
            print("REFRESH_GEOMETRY beforeY=\(restingFrame.minY) duringY=\(refreshingFrame.minY)")
            XCTAssertEqual(refreshingFrame.minY, restingFrame.minY, accuracy: 1, "Refreshing must not move existing computer cards")
            XCTAssertTrue(refresh.hasFocus, "Loading must not remove the focused refresh control")
            let busy = app.descendants(matching: .any).matching(identifier: "dashboard-refresh-status").firstMatch
            XCTAssertTrue(busy.wait(for: \.exists, toEqual: false, timeout: 15))
            XCTAssertEqual(host.frame.minY, restingFrame.minY, accuracy: 1)
        }

        app.terminate()
        app.launchArguments = fixtureArguments // No origin, login or token injected.
        app.launch()
        XCTAssertTrue(app.buttons["host-sessionfixture1"].waitForExistence(timeout: 20), "Keychain session must restore the fixture host")
        XCTAssertEqual(app.buttons["connection"].label, "Disconnect and forget")
        let restored = try await counters(origin)
        XCTAssertEqual(restored["auth_200"], 1, "Restoration must reuse the session without another password login")
        XCTAssertGreaterThan(restored["systems_200", default: 0], firstSystems)
        Self.forgetFixtureIfPresent(app)
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["host-sessionfixture1"].exists)
        XCTAssertEqual(app.buttons["connection"].label, "Connect")
        let afterForget = try await counters(origin)
        XCTAssertEqual(afterForget["auth_200"], 1)
    }

    /// Opt-in paired-device acceptance. Credentials enter inside the app, never XCTest.
    @MainActor func testRealAccountRemoteSubmitHistoryAndRestoration() throws {
        guard ProcessInfo.processInfo.environment["BESZELTV_REAL_ACCEPTANCE"] == "1" else {
            throw XCTSkip("Requires explicit paired-device acceptance setup and disabled attachments")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch() // Preserve all personal preferences and source configuration.
        let connection = app.buttons["connection"]
        guard connection.waitForExistence(timeout: 20) else { throw NSError(domain: "RealAcceptance", code: 1) }
        let restoreOnly = ProcessInfo.processInfo.environment["BESZELTV_REAL_RESTORE_ONLY"] == "1"
        if restoreOnly {
            guard connection.wait(for: \.label, toEqual: "Disconnect and forget", timeout: 30) else {
                throw NSError(domain: "RealAcceptance", code: 8)
            }
        } else {
            guard connection.label == "Connect" else { throw NSError(domain: "RealAcceptance", code: 9) }
            focus(connection, in: app)
            guard connection.hasFocus else { throw NSError(domain: "RealAcceptance", code: 2) }
            XCUIRemote.shared.press(.select)
            let submit = app.buttons["sign-in-submit"]
            guard submit.waitForExistence(timeout: 10), submit.wait(for: \.isEnabled, toEqual: true, timeout: 10) else {
                let stages = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Acceptance handoff'"))
                for index in 0..<stages.count { print(stages.element(boundBy: index).label) }
                throw NSError(domain: "RealAcceptance", code: 3)
            }
            focus(submit, in: app)
            guard submit.hasFocus else { throw NSError(domain: "RealAcceptance", code: 4) }
            XCUIRemote.shared.press(.select)
        }
        let hosts = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'host-' AND NOT identifier BEGINSWITH 'host-fixture-'") )
        guard hosts.firstMatch.waitForExistence(timeout: 30) else { throw NSError(domain: "RealAcceptance", code: 5) }
        XCTAssertEqual(hosts.count, 2, "Expected two real computer cards")
        XCTAssertEqual(connection.label, "Disconnect and forget")
        if ProcessInfo.processInfo.environment["BESZELTV_REAL_REFRESH_CHECK"] == "1" {
            let refresh = app.buttons["Refresh"]
            focus(refresh, in: app)
            XCTAssertTrue(refresh.hasFocus)
            let baseline = hosts.firstMatch.frame.minY
            var largestShift: CGFloat = 0
            for _ in 0..<3 {
                XCUIRemote.shared.press(.select)
                largestShift = max(largestShift, abs(hosts.firstMatch.frame.minY - baseline))
                XCTAssertTrue(refresh.hasFocus)
                let busy = app.descendants(matching: .any).matching(identifier: "dashboard-refresh-status").firstMatch
                XCTAssertTrue(busy.wait(for: \.exists, toEqual: false, timeout: 20))
            }
            // Observe across the production 30-second polling interval without injecting data.
            for _ in 0..<35 {
                Thread.sleep(forTimeInterval: 1)
                largestShift = max(largestShift, abs(hosts.firstMatch.frame.minY - baseline))
                XCTAssertTrue(refresh.hasFocus)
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
        XCTAssertEqual(connection.label, "Disconnect and forget")
        XCTAssertEqual(hosts.count, 2)
        if ProcessInfo.processInfo.environment["BESZELTV_REAL_FORGET"] == "1" {
            focus(connection, in: app)
            guard connection.hasFocus else { throw NSError(domain: "RealAcceptance", code: 7) }
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 15))
            app.terminate(); app.launch()
            XCTAssertEqual(connection.label, "Connect")
            XCTAssertFalse(hosts.firstMatch.exists)
        }
        // Leave the app visible; no screenshots, text injection, or private AX dumps.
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
    private static func focusControl(_ target: XCUIElement) {
        if target.hasFocus { return }
        for _ in 0..<16 {
            if target.hasFocus { return }
            XCUIRemote.shared.press(.up)
        }
        for _ in 0..<16 {
            for direction in [XCUIRemote.Button.left, .left, .left, .left, .right, .right, .right, .right, .right] {
                if target.hasFocus { return }
                XCUIRemote.shared.press(direction)
            }
            if target.hasFocus { return }
            XCUIRemote.shared.press(.down)
        }
        XCTAssertTrue(target.hasFocus, "Must focus actual remote control before Select")
    }

    @MainActor
    private static func forgetFixtureIfPresent(_ app: XCUIApplication) {
        guard app.buttons["host-sessionfixture1"].exists else { return }
        let disconnect = app.buttons["connection"]
        guard disconnect.label == "Disconnect and forget" else { return }
        focusControl(disconnect)
        guard disconnect.hasFocus else { return }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["host-fixture-0"].waitForExistence(timeout: 10), "Synthetic Keychain session cleanup must complete")
    }
}
