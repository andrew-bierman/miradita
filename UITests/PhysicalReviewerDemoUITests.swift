import XCTest

/// Opt-in normal Release hardware route. No fixture arguments, credentials, reset or configuration writes.
final class PhysicalReviewerDemoUITests: XCTestCase {
    @MainActor func testNormalReleaseDemoAndReturnPreservesLiveLayout() throws {
        #if targetEnvironment(simulator) || DEBUG
        throw XCTSkip("Normal Release physical acceptance only")
        #else
        guard ProcessInfo.processInfo.environment["MIRADITA_PHYSICAL_REVIEWER_DEMO"] == "1" else {
            throw XCTSkip("Explicit physical reviewer demo acceptance required")
        }
        continueAfterFailure = false
        executionTimeAllowance = 720
        let app = XCUIApplication()
        app.activate()
        let hostPredicate = NSPredicate(format: "identifier BEGINSWITH 'host-' AND NOT identifier BEGINSWITH 'host-fixture-'")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 10))
        let originalHosts = Set(app.buttons.matching(hostPredicate).allElementsBoundByIndex.map(\.identifier))
        XCTAssertEqual(originalHosts.count, 2)
        try SessionPersistenceUITests.openSettings(app)
        func selection() throws -> (String, Set<String>) {
            try SessionPersistenceUITests.select(app.buttons["settings-layouts"])
            let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-layout-select-'"))
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
            let active = rows.matching(NSPredicate(format: "value == 'Active'")).firstMatch
            XCTAssertTrue(active.exists)
            let result = (active.identifier, Set(rows.allElementsBoundByIndex.map(\.identifier)))
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["settings-demo"].waitForExistence(timeout: 5))
            return result
        }
        let before = try selection()
        addTeardownBlock { @MainActor in
            // Navigation only: never select a layout or alter source/session state.
            // Register before Demo entry so XCTest assertion aborts still unwind.
            var returned = false
            do {
            for _ in 0..<5 {
                let details = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'widget-detail-demo-'"))
                if details.firstMatch.exists {
                    XCUIRemote.shared.press(.menu)
                    guard app.buttons["healthy-demo-back"].waitForExistence(timeout: 5) else { break }
                } else if app.buttons["healthy-demo-back"].exists {
                    try SessionPersistenceUITests.select(app.buttons["healthy-demo-back"])
                    guard app.buttons["settings-close"].waitForExistence(timeout: 5) else { break }
                } else if app.buttons["settings-close"].exists {
                    try SessionPersistenceUITests.select(app.buttons["settings-close"])
                } else if app.buttons["dashboard-edit-done"].exists {
                    guard Set(app.buttons.matching(hostPredicate).allElementsBoundByIndex.map(\.identifier)) == originalHosts else { break }
                    try SessionPersistenceUITests.select(app.buttons["dashboard-edit-done"])
                } else if app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch.exists {
                    guard Set(app.descendants(matching: .any).matching(hostPredicate).allElementsBoundByIndex.map(\.identifier)) == originalHosts,
                          !app.buttons["dashboard-settings-open"].exists else { break }
                    returned = true
                    break
                } else { break }
            }
            } catch {
                print("PHYSICAL_DEMO_CLEANUP cleanupBlocked=true")
                throw error
            }
            print(returned ? "PHYSICAL_DEMO_CLEANUP finalView=true" : "PHYSICAL_DEMO_CLEANUP cleanupBlocked=true")
            XCTAssertTrue(returned, "Recognized navigation must restore clean View; no reset or unknown route is allowed")
        }
        try SessionPersistenceUITests.select(app.buttons["settings-demo"])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "healthy-demo-screen").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["DEMO DATA • Synthetic examples only"].exists)
        let names = ["server", "workstation", "queue", "workers", "activity", "series", "health", "capacity", "network", "books", "media", "downloads"]
        for name in names {
            let card = app.buttons["widget-demo-" + name]
            // Demo is a two-column grid, not a native Settings List. Follow
            // actual card geometry using bounded real remote input.
            for _ in 0..<20 {
                if SessionPersistenceUITests.isFocused(card) { break }
                let focused = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
                guard focused.exists, card.exists else { break }
                let current = focused.frame, target = card.frame
                guard !current.isEmpty, !target.isEmpty else { break }
                let horizontal = abs(current.midX - target.midX) > min(current.width, target.width) * 0.5
                let direction: XCUIRemote.Button = horizontal
                    ? (target.midX < current.midX ? .left : .right)
                    : (target.midY < current.midY ? .up : .down)
                XCUIRemote.shared.press(direction)
            }
            XCTAssertTrue(SessionPersistenceUITests.isFocused(card), "Demo card must have real remote focus before Select")
            XCUIRemote.shared.press(.select)
            let detail = app.descendants(matching: .any).matching(identifier: "widget-detail-demo-" + name).firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 10))
            let demo = detail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "DEMO")).firstMatch
            XCTAssertTrue(detail.label.contains("DEMO") || demo.exists)
            XCTAssertFalse(detail.label.contains("LIVE SOURCE"))
            XCTAssertFalse(detail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "LIVE SOURCE")).firstMatch.exists)
            if name == "server" || name == "workstation" {
                XCTAssertTrue(app.staticTexts["CPU & memory • Latest 30 samples"].exists)
            } else {
                XCTAssertTrue(detail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Current sample")).firstMatch.exists)
                XCTAssertFalse(detail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Stale sample")).firstMatch.exists)
            }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(card.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        }
        XCTAssertEqual(app.buttons["healthy-demo-back"].label, "Back to Settings")
        try SessionPersistenceUITests.select(app.buttons["healthy-demo-back"])
        let demoEntry = app.buttons["settings-demo"]
        let focusReturned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            SessionPersistenceUITests.isFocused(demoEntry)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [focusReturned], timeout: 5), .completed)
        let after = try selection()
        XCTAssertEqual(after.0, before.0)
        XCTAssertEqual(after.1, before.1)
        try SessionPersistenceUITests.select(app.buttons["settings-close"])
        XCTAssertEqual(Set(app.buttons.matching(hostPredicate).allElementsBoundByIndex.map(\.identifier)), originalHosts)
        try SessionPersistenceUITests.select(app.buttons["dashboard-edit-done"])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dashboard-settings-open"].exists)
        print("PHYSICAL_REVIEWER_DEMO cards=12 families=6 details=12 hostHistories=2x30 originalLayoutRetained=true originalHostIDsRetained=true finalView=true")
        #endif
    }
}
