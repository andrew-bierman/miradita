import XCTest

/// Ordinary account-free entry on a newly created task-owned simulator only.
final class CleanReleaseDemoUITests: XCTestCase {
    override func setUpWithError() throws {
        #if targetEnvironment(simulator) && !DEBUG
        guard ProcessInfo.processInfo.environment["MIRADITA_CLEAN_RELEASE_SIMULATOR"] == "1" else {
            throw XCTSkip("Requires separately recorded fresh task-owned simulator installation")
        }
        continueAfterFailure = false
        executionTimeAllowance = 600
        #else
        throw XCTSkip("Normal Release simulator only; never physical or DEBUG")
        #endif
    }

    @MainActor func testOrdinaryAccountFreeDemoEntryAndReturn() throws {
        try journey(names: ["server", "queue"], captures: true)
    }

    @MainActor private func journey(names: [String], captures: Bool) throws {
        let app = XCUIApplication()
        app.launchArguments = []
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        let initialReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.buttons["dashboard-edit-open"].exists || app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [initialReady], timeout: 10), .completed)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        if captures { capture(app, "Clean normal Release initial screen") }
        if app.buttons["dashboard-edit-open"].exists {
            try SessionPersistenceUITests.select(app.buttons["dashboard-edit-open"])
        }
        try SessionPersistenceUITests.openSettings(app)
        XCTAssertTrue(app.buttons["settings-demo"].exists)
        XCTAssertFalse(app.textFields["beszel-server"].exists)
        assertNotConnected(app)
        if captures { capture(app, "Clean normal Release ordinary Settings") }
        addTeardownBlock { @MainActor in
            do {
                var restored = false
                for _ in 0..<5 {
                    if app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'widget-detail-demo-'")).firstMatch.exists {
                        XCUIRemote.shared.press(.menu)
                        guard app.buttons["healthy-demo-back"].waitForExistence(timeout: 5) else { break }
                    } else if app.buttons["healthy-demo-back"].exists {
                        try SessionPersistenceUITests.select(app.buttons["healthy-demo-back"])
                    } else if app.buttons["settings-close"].exists {
                        try SessionPersistenceUITests.select(app.buttons["settings-close"])
                    } else if app.buttons["dashboard-edit-done"].exists {
                        try SessionPersistenceUITests.select(app.buttons["dashboard-edit-done"])
                    } else if !app.buttons["dashboard-settings-open"].exists &&
                        (app.buttons["dashboard-edit-open"].exists || app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch.exists) {
                        restored = true; break
                    } else { break }
                }
                print("CLEAN_DEMO_CLEANUP returned=\(restored)")
                XCTAssertTrue(restored, "Only recognized navigation may restore dashboard")
            } catch { print("CLEAN_DEMO_CLEANUP cleanupBlocked=true"); throw error }
        }
        try SessionPersistenceUITests.select(app.buttons["settings-demo"])
        XCTAssertTrue(app.staticTexts["DEMO DATA • Synthetic examples only"].waitForExistence(timeout: 5))
        if captures { capture(app, "Clean normal Release Demo overview") }
        for name in names {
            let target = app.buttons["widget-demo-" + name]
            for _ in 0..<20 {
                if SessionPersistenceUITests.isFocused(target) { break }
                let focused = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
                guard focused.exists, target.exists else { break }
                let current = focused.frame, destination = target.frame
                guard !current.isEmpty, !destination.isEmpty else { break }
                let horizontal = abs(current.midX - destination.midX) > min(current.width, destination.width) * 0.5
                let direction: XCUIRemote.Button = horizontal ? (destination.midX < current.midX ? .left : .right) : (destination.midY < current.midY ? .up : .down)
                XCUIRemote.shared.press(direction)
            }
            if !SessionPersistenceUITests.isFocused(target) { capture(app, "Synthetic bounded focus failure " + name) }
            XCTAssertTrue(SessionPersistenceUITests.isFocused(target), "Actual focus required before Select")
            XCUIRemote.shared.press(.select)
            let detail = app.descendants(matching: .any).matching(identifier: "widget-detail-demo-" + name).firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 10))
            XCTAssertTrue(detail.label.contains("DEMO") || detail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'DEMO'")).firstMatch.exists)
            XCTAssertFalse(detail.label.contains("LIVE SOURCE"))
            XCTAssertFalse(detail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'LIVE SOURCE'")).firstMatch.exists)
            XCTAssertFalse(app.secureTextFields.firstMatch.exists)
            if captures { capture(app, "Clean normal Release Demo detail " + name) }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(target.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        }
        XCTAssertEqual(app.buttons["healthy-demo-back"].label, "Back to Settings")
        try SessionPersistenceUITests.select(app.buttons["healthy-demo-back"])
        let returnedFocus = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in SessionPersistenceUITests.isFocused(app.buttons["settings-demo"]) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [returnedFocus], timeout: 5), .completed)
        assertNotConnected(app)
        if captures { capture(app, "Clean normal Release returned Settings") }
        try SessionPersistenceUITests.select(app.buttons["settings-close"])
        try SessionPersistenceUITests.select(app.buttons["dashboard-edit-done"])
        XCTAssertFalse(app.buttons["dashboard-settings-open"].exists)
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        if captures { capture(app, "Clean normal Release returned dashboard") }
    }

    @MainActor private func assertNotConnected(_ app: XCUIApplication) {
        let summary = app.buttons["settings-connection"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let disconnected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "Not connected"), object: summary)
        XCTAssertEqual(XCTWaiter.wait(for: [disconnected], timeout: 10), .completed)
        XCTAssertFalse(app.buttons["settings-disconnect"].exists)
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 2)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
