import XCTest

/// Run on a disposable simulator. This suite imports only synthetic board data,
/// never enters credentials and never operates on a physical Apple TV.
final class ViewModeUITests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        #if targetEnvironment(simulator) && DEBUG
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else {
            throw XCTSkip("Explicit disposable simulator required before importing synthetic layouts")
        }
        #else
        throw XCTSkip("Requires a disposable DEBUG simulator; never imports configuration on hardware")
        #endif
    }

    @MainActor func testViewUsesSafeTopAndKeepsOverflowScrollable() throws {
        let app = XCUIApplication()
        var topMargins: [(String, CGFloat)] = []
        for (scenario, count) in [("short", 2), ("near-fit", 4), ("overflow", 8)] {
            let cards: [[String: Any]] = (0..<count).map { index in
                ["id": "vertical-\(index)", "type": "statistics", "title": "Library \(index + 1)",
                 "binding": ["source": "demo:audiobookshelf", "fieldKeys": scenario == "near-fit" ? ["libraryCount", "totalAudiobooks", "totalPodcasts"] : ["libraryCount", "totalAudiobooks", "totalPodcasts", "totalListeningTimeSeconds", "activeSessions"]]]
            }
            let data = try JSONSerialization.data(withJSONObject: ["version": 1, "title": "Vertical margins", "columns": 2, "cards": cards])
            app.launchArguments = ["--release-capabilities", "--screenshot-appearance", "light",
                "--dashboard-json", String(decoding: data, as: UTF8.self), "--deployment-json", #"{"version":1,"sources":[]}"#,
                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            let first = app.descendants(matching: .any).matching(identifier: "widget-vertical-0").firstMatch
            let last = app.descendants(matching: .any).matching(identifier: "widget-vertical-\(count - 1)").firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 10) && last.exists)
            Thread.sleep(forTimeInterval: 2)
            let bounds = first.frame.union(last.frame)
            let top = bounds.minY - app.frame.minY, bottom = app.frame.maxY - bounds.maxY
            let passive = app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch
            print("VERTICAL_MARGINS scenario=\(scenario) window=\(app.frame) viewport=\(passive.frame) content=\(bounds) top=\(top) bottom=\(bottom)")
            capture(app, "Synthetic vertical \(scenario) initial View")
            if scenario != "overflow" {
                XCTAssertLessThan(bounds.height, app.frame.height - 120, "Fixture content must fit within tvOS safe area")
                topMargins.append((scenario, top))
            } else {
                XCTAssertGreaterThan(bounds.height, app.frame.height, "Fixture must genuinely overflow")
                XCTAssertGreaterThanOrEqual(top, 59, "Overflow begins at safe top, not in the middle")
            }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5))
            if scenario == "overflow" {
                let target = app.buttons["widget-vertical-\(count - 1)"]
                try focus(target)
                XCTAssertTrue(isFocused(target))
                XCTAssertTrue(target.isHittable)
                XCTAssertLessThanOrEqual(target.frame.maxY, app.frame.maxY - 20, "Entire focused final card must remain visible with bottom clearance")
                capture(app, "Synthetic vertical overflow final row focused")
                XCUIRemote.shared.press(.select)
                XCTAssertTrue(app.buttons["widget-detail-back"].waitForExistence(timeout: 5))
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(target.waitForExistence(timeout: 5))
            } else {
                try focus(app.buttons["dashboard-settings-open"])
                capture(app, "Synthetic vertical \(scenario) focused Edit")
            }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["dashboard-settings-open"].wait(for: \.exists, toEqual: false, timeout: 5))
            Thread.sleep(forTimeInterval: 2)
            if scenario != "overflow" { assertSameFrame(first.frame.union(last.frame), bounds) }
            app.terminate()
            app.launchArguments = ["--release-capabilities", "--screenshot-appearance", "light"]
            app.launch()
            XCTAssertTrue(first.waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 2)
            assertSameFrame(first.frame.union(last.frame), bounds)
            assertCleanView(app)
            XCTAssertFalse(app.staticTexts["Vertical margins"].exists, "Passive View has no decorative title header")
            capture(app, "Synthetic vertical \(scenario) relaunched View")
            app.terminate()
        }
        for (scenario, top) in topMargins {
            XCTAssertEqual(top, 60, accuracy: 1, "\(scenario) starts at native TV safe top without duplicate header padding")
        }
    }

    @MainActor func testStandardViewBalancesFullRowMargins() throws {
        let app = XCUIApplication()
        var measurements: [(String, CGFloat, CGFloat)] = []
        for scenario in ["original", "sized", "mixed"] {
            let original: [[String: Any]] = [
                ["id": "margin-library", "type": "statistics", "title": "Library", "binding": ["source": "demo:audiobookshelf"]],
                ["id": "margin-media", "type": "statistics", "title": "Media", "binding": ["source": "demo:jellyfin"]]
            ]
            var sized = original
            for i in sized.indices { sized[i]["id"] = "sized-" + String(i); sized[i]["size"] = "small" }
            let cards = scenario == "original" ? original : scenario == "sized" ? sized : original + sized
            let data = try JSONSerialization.data(withJSONObject: ["version": 1, "title": "Margin check", "columns": 2, "cards": cards])
            app.launchArguments = ["--release-capabilities", "--screenshot-appearance", "light",
                "--dashboard-json", String(decoding: data, as: UTF8.self), "--deployment-json", #"{"version":1,"sources":[]}"#,
                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            let firstID = scenario == "original" ? "widget-margin-library" : "widget-sized-0"
            let secondID = scenario == "original" ? "widget-margin-media" : "widget-sized-1"
            let first = app.descendants(matching: .any).matching(identifier: firstID).firstMatch
            let second = app.descendants(matching: .any).matching(identifier: secondID).firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 10) && second.exists)
            Thread.sleep(forTimeInterval: 2)
            let bounds = first.frame.union(second.frame)
            let left = bounds.minX - app.frame.minX, right = app.frame.maxX - bounds.maxX
            measurements.append((scenario, left, right))
            print("VIEW_MARGINS scenario=\(scenario) window=\(app.frame) content=\(bounds) left=\(left) right=\(right)")
            capture(app, "Synthetic margin \(scenario) idle View")
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5))
            try focus(app.buttons["dashboard-settings-open"])
            capture(app, "Synthetic margin \(scenario) focused Edit")
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["dashboard-settings-open"].wait(for: \.exists, toEqual: false, timeout: 5))
            Thread.sleep(forTimeInterval: 2)
            assertSameFrame(first.frame.union(second.frame), bounds)
            capture(app, "Synthetic margin \(scenario) returned View")
            app.terminate()
        }
        for (scenario, left, right) in measurements {
            XCTAssertEqual(left, right, accuracy: 1, "Complete \(scenario) row must have balanced horizontal margins")
        }
    }

    @MainActor func testDraftCancelPreservesSavedBoard() throws {
        let app = try launchFixture()
        let originalFrame = app.descendants(matching: .any).matching(identifier: "widget-view-library").firstMatch.frame
        XCUIRemote.shared.press(.menu)
        try select(app.buttons["dashboard-arrange-open"])
        try cardAction("Small", cardID: "view-library", app: app)
        let draftCard = app.buttons["layout-card-view-library"]
        XCTAssertTrue(draftCard.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["layout-save"].exists)
        capture(app, "Synthetic unsaved layout size change")
        try select(app.buttons["layout-cancel"])
        app.terminate()
        app.launchArguments = ["--release-capabilities"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-view-library").firstMatch.waitForExistence(timeout: 10))
        let library = app.descendants(matching: .any).matching(identifier: "widget-view-library").firstMatch
        XCTAssertTrue(library.label.contains("Audiobooks"), "Cancel must restore original unsized card with all statistics")
        assertSameFrame(library.frame, originalFrame)
        assertCleanView(app)
    }

    @MainActor func testContentOnlyViewSettingsAndDone() throws {
        let app = try launchFixture()
        assertCleanView(app)
        let card = app.descendants(matching: .any).matching(identifier: "widget-view-library").firstMatch
        let originalFrame = card.frame

        XCUIRemote.shared.press(.menu)
        let settings = app.buttons["dashboard-settings-open"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        try focus(settings)
        XCTAssertEqual(settings.label, "Settings", "The gear-only control keeps its accessible name")
        capture(app, "Synthetic Edit with focused Settings gear")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings-refresh"].exists)
        XCTAssertTrue(app.buttons["settings-connection"].exists)
        XCTAssertFalse(app.buttons["settings-developer"].exists,
                       "The release capability preset must not expose developer tools")
        XCTAssertTrue(app.navigationBars.buttons["settings-close"].exists, "Done must be a navigation bar control")
        XCTAssertLessThan(app.buttons["settings-close"].frame.width, app.frame.width / 2,
                          "Done must remain a scoped header control")
        capture(app, "Synthetic scoped Settings header")
        let demo = app.buttons["settings-demo"]
        try select(demo)
        let demoScreen = app.descendants(matching: .any).matching(identifier: "healthy-demo-screen").firstMatch
        XCTAssertTrue(demoScreen.waitForExistence(timeout: 5))
        let server = app.buttons["widget-demo-server"]
        try select(server)
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        let metrics = app.buttons["detailed-metrics"]
        try select(metrics)
        XCTAssertTrue(app.staticTexts["DEMO DETAILS • Sample data"].waitForExistence(timeout: 5))
        try chooseDayRange(app)
        for section in ["cpu", "memory", "system"] {
            let target = app.descendants(matching: .any).matching(identifier: "metric-section-" + section).firstMatch
            for _ in 0..<24 where !target.hasFocus { XCUIRemote.shared.press(.down) }
            XCTAssertTrue(target.hasFocus, "Remote must reach the scrolled \(section) section")
            capture(app, "Synthetic host metrics with focused \(section)")
        }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(metrics.waitForExistence(timeout: 5))
        XCTAssertTrue(metrics.wait(for: \.hasFocus, toEqual: true, timeout: 5), "Back must return focus to the control that opened the details")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(server.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        let back = app.buttons["healthy-demo-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertEqual(back.label, "Back to Settings", "The label names the destination actually revealed")
        try focus(back)
        capture(app, "Synthetic demo with focused Back to Settings")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(demoScreen.wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.isFocused(demo) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
        capture(app, "Synthetic demo returned to Settings")
        try select(app.buttons["settings-about"])
        let sourceRemovalHelp = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@",
            "To stop summary requests, open Settings → Homepage sources → Advanced: source JSON → Remove sources.")).firstMatch
        XCTAssertTrue(sourceRemovalHelp.waitForExistence(timeout: 5))
        capture(app, "Synthetic privacy with current source settings path")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["about-close"].wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        let close = app.buttons["settings-close"]
        try focus(close)
        XCTAssertTrue(isFocused(close), "Remote must return from the last Settings row to header Done")
        capture(app, "Synthetic Settings Done focused after privacy")
        try select(close)
        XCTAssertTrue(app.buttons["dashboard-edit-done"].waitForExistence(timeout: 5))
        try select(app.buttons["dashboard-edit-done"])
        XCTAssertTrue(app.buttons["dashboard-edit-done"].wait(for: \.exists, toEqual: false, timeout: 5))
        assertCleanView(app)
        assertSameFrame(card.frame, originalFrame)
    }

    @MainActor func testNativeEditPersistsUntilExplicitExit() async throws {
        let app = try launchFixture()
        let card = app.descendants(matching: .any).matching(identifier: "widget-view-library").firstMatch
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

    @MainActor func testLayoutEditorAndAppearanceUseNativeTitlesAndReachableToolbar() throws {
        let app = try launchFixture()
        try openSettings(app)
        assertNativeTitle("Settings", in: app)
        try SessionPersistenceUITests.select(app.buttons["settings-layout"])
        XCTAssertTrue(app.buttons["layout-card-view-library"].waitForExistence(timeout: 5))
        assertNativeTitle("Everyday", in: app)
        for identifier in ["layout-cancel", "layout-add-card", "layout-save", "layout-grid-options"] {
            XCTAssertTrue(app.navigationBars.buttons[identifier].exists, "\(identifier) must be in the navigation bar")
            try focus(app.buttons[identifier])
        }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["layout-appearance"].waitForExistence(timeout: 5))
        assertNativeTitle("Grid options", in: app)
        try SessionPersistenceUITests.select(app.buttons["layout-appearance"])
        let first = app.buttons["appearance-background-system"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        assertNativeTitle("Appearance", in: app)
        press(.down, until: app.buttons["appearance-reset"])
        press(.up, until: first)
        capture(app, "Synthetic Appearance with native title")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["layout-appearance"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["layout-cancel"].waitForExistence(timeout: 5))
        try select(app.buttons["layout-cancel"])
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5), "Cancel must return to Settings")
    }

    @MainActor func testSettingsFormsUseNativeTitlesAndReachInlineClose() throws {
        let app = try launchFixture()
        try openSettings(app)
        for (route, title, close) in [("settings-connection", "Connect to Beszel", "sign-in-cancel"),
                                      ("settings-metrics", "Card layout & metrics", "metric-visibility-close"),
                                      ("settings-advanced", "Dashboard setup", "configuration-close")] {
            try SessionPersistenceUITests.select(app.buttons[route])
            assertNativeTitle(title, in: app)
            // The final row stays in the form so a remote never has to climb back to the bar.
            press(.down, until: app.buttons[close])
            XCTAssertFalse(app.navigationBars.buttons[close].exists, "\(close) must stay at the end of the form")
            capture(app, "Synthetic \(title) at its last row")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons[close].wait(for: \.exists, toEqual: false, timeout: 5))
            XCTAssertTrue(app.buttons[route].waitForExistence(timeout: 5), "\(close) must return to Settings")
        }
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
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-view-library").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-view-media").firstMatch.exists)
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

    @MainActor func testSizedWidgetsNeutralViewArrangeAndRelaunch() throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        let app = XCUIApplication()
        let board = #"{"version":1,"title":"Synthetic widget sizes","columns":4,"cards":[{"id":"small-library","type":"statistics","title":"Library","density":"compact","size":"small","binding":{"source":"demo:audiobookshelf"}},{"id":"small-media","type":"statistics","title":"Media","density":"compact","size":"small","binding":{"source":"demo:jellyfin"}},{"id":"wide-host","type":"hosts","density":"compact","size":"medium","binding":{"source":"beszel","hostId":"fixture-0"}},{"id":"large-history","type":"hostChart","density":"compact","size":"large","binding":{"source":"beszel","hostId":"fixture-0"},"chart":{"seriesID":"cpu","style":"line"}},{"id":"wide-history","type":"hostChart","density":"compact","size":"medium","binding":{"source":"beszel","hostId":"fixture-1"},"chart":{"seriesID":"memory","style":"area"}}]}"#
        let base = ["--release-capabilities", "--screenshot-appearance", "dark", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments = base + ["--dashboard-json", board, "--deployment-json", #"{"version":1,"sources":[]}"#]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-small-library").firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "chart-large-history").firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["session-error"].exists, "Fresh signed simulator must have no restoration error")
        XCTAssertFalse(app.buttons["widget-small-library"].exists, "Idle cards must not remain focusable links")
        capture(app, "Synthetic widget sizes neutral View")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["dashboard-arrange-open"].waitForExistence(timeout: 5), "Menu must re-enter native interaction without a hidden focus target")
        for copy in ["Full source in details", "All metrics in details", "gaps remain visible"] {
            XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", copy)).firstMatch.exists)
        }
        capture(app, "Synthetic widget sizes Edit")
        try select(app.buttons["dashboard-arrange-open"])
        let libraryDraft = app.buttons["layout-card-small-library"]
        let mediaDraft = app.buttons["layout-card-small-media"]
        try cardAction("Move", cardID: "small-library", app: app)
        try waitForValue("Moving", on: libraryDraft)
        XCUIRemote.shared.press(.right)
        try waitForOrder(libraryDraft, after: mediaDraft)
        XCUIRemote.shared.press(.menu)
        try waitForValue("Editable widget", on: libraryDraft)
        try waitForOrder(mediaDraft, after: libraryDraft)
        try cardAction("Medium wide", cardID: "small-library", app: app)
        try cardAction("Move", cardID: "small-library", app: app)
        try waitForValue("Moving", on: libraryDraft)
        XCUIRemote.shared.press(.right)
        try waitForOrder(libraryDraft, after: mediaDraft)
        // The moving card retains focus. Select drops it without another directional event.
        XCTAssertTrue(isFocused(libraryDraft))
        XCUIRemote.shared.press(.select)
        try waitForValue("Editable widget", on: libraryDraft)
        capture(app, "Synthetic remote widget editor")
        try cardAction("Customize chart", cardID: "wide-history", app: app)
        XCTAssertTrue(app.buttons["chart-metric"].waitForExistence(timeout: 5))
        try select(app.buttons["chart-metric"])
        let cpuChoice = app.buttons["CPU (%)"]
        XCTAssertTrue(cpuChoice.waitForExistence(timeout: 5))
        try focus(cpuChoice)
        capture(app, "Synthetic chart metric choices settled with focused option")
        XCUIRemote.shared.press(.select)
        try select(app.buttons["chart-save"])
        try select(app.buttons["layout-save"])
        try select(app.buttons["dashboard-edit-done"])
        XCTAssertFalse(app.buttons["widget-small-library"].exists)
        app.terminate(); app.launchArguments = base; app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "chart-large-history").firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["dashboard-settings-open"].exists)
        capture(app, "Synthetic widget sizes after relaunch")
        let library = app.descendants(matching: .any).matching(identifier: "widget-small-library").firstMatch
        let media = app.descendants(matching: .any).matching(identifier: "widget-small-media").firstMatch
        XCTAssertGreaterThan(library.frame.width, media.frame.width * 1.8, "Saved medium size must survive relaunch")
        XCTAssertGreaterThan(library.frame.minX, media.frame.minX, "Dropped card order must survive relaunch")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "chart-wide-history").firstMatch.label.contains("CPU"), "Changed chart metric must survive relaunch")
        capture(app, "Synthetic widget sizes after relaunch")
        #else
        throw XCTSkip("Disposable simulator only")
        #endif
    }
    @MainActor func testLegacyHostRemoteDetailFromNeutralView() throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--release-capabilities", "--dashboard-json", #"{"version":1,"title":"Synthetic legacy hosts","columns":2,"cards":[{"id":"hosts","type":"hosts","density":"detailed","binding":{"source":"beszel"}},{"id":"library","type":"statistics","binding":{"source":"demo:audiobookshelf"}}]}"#, "--deployment-json", #"{"version":1,"sources":[]}"#]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "host-fixture-0").firstMatch.waitForExistence(timeout: 15))
        for entry in [XCUIRemote.Button.menu, .down, .select] {
            XCUIRemote.shared.press(entry)
            let host = app.buttons["host-fixture-0"]
            XCTAssertTrue(host.waitForExistence(timeout: 5))
            try select(host)
            XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
            if entry == .menu { capture(app, "Synthetic native host History") }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(host.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            XCUIRemote.shared.press(.menu)
            XCTAssertFalse(app.buttons["host-fixture-0"].exists)
        }
        #else
        throw XCTSkip("Disposable simulator only")
        #endif
    }

    @MainActor func testAttentionStripIsPassiveInViewAndOpensItsComputerInEdit() throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--release-capabilities", "--demo-scene", "Host down", "--dashboard-json", #"{"version":1,"title":"Attention acceptance","columns":2,"cards":[{"id":"hosts","type":"hosts","binding":{"source":"beszel"}}]}"#, "--deployment-json", #"{"version":1,"sources":[]}"#, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let strip = app.descendants(matching: .any).matching(identifier: "attention-strip").firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 15))
        XCTAssertTrue(strip.label.contains("Needs attention: 1") && strip.label.contains("Workstation"), strip.label)
        assertCleanView(app)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch.exists, "View must have no focused button")
        capture(app, "Synthetic attention strip in View")

        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["dashboard-edit-done"].waitForExistence(timeout: 5))
        try select(app.buttons["attention-strip"])
        let row = app.descendants(matching: .any).matching(identifier: "attention-host-fixture-1").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Critical") && row.label.contains("Down"), row.label)
        capture(app, "Synthetic attention list")
        try select(row)
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["attention-strip"].waitForExistence(timeout: 5))
        #else
        throw XCTSkip("Disposable simulator only")
        #endif
    }

    @MainActor func testCandidateLightDarkAccessibilityAndSettings() throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        let board = #"{"version":1,"title":"Synthetic visual acceptance","columns":4,"cards":[{"id":"library","type":"statistics","title":"Library","density":"compact","size":"small","binding":{"source":"demo:audiobookshelf"}},{"id":"host","type":"hosts","density":"compact","size":"medium","binding":{"source":"beszel","hostId":"fixture-0"}},{"id":"history","type":"hostChart","density":"compact","size":"small","binding":{"source":"beszel","hostId":"fixture-1"},"chart":{"seriesID":"cpu","style":"line"}}]}"#
        for appearance in ProcessInfo.processInfo.environment["MIRADITA_ACCEPTANCE_APPEARANCE"].map({ [$0] }) ?? ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["--release-capabilities", "--screenshot-appearance", appearance,
                "--dashboard-json", board, "--deployment-json", #"{"version":1,"sources":[]}"#,
                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "chart-history").firstMatch.waitForExistence(timeout: 15))
            for instruction in ["open details", "Full source in details", "All metrics in details", "gaps remain visible"] {
                XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", instruction)).firstMatch.exists)
            }
            capture(app, "Synthetic candidate \(appearance) neutral View")
            try app.performAccessibilityAudit(for: [.contrast, .textClipped, .sufficientElementDescription])
            try openSettings(app)
            try app.performAccessibilityAudit(for: [.contrast, .textClipped, .sufficientElementDescription])
            capture(app, "Synthetic candidate \(appearance) Settings")
            try select(app.buttons["settings-close"])
            try select(app.buttons["dashboard-edit-done"])
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5))
            try select(app.buttons["dashboard-edit-done"])
            app.terminate()
        }
        #else
        throw XCTSkip("Disposable simulator only")
        #endif
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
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
        if !empty { XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-view-library").firstMatch.waitForExistence(timeout: 10)) }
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

    @MainActor private func assertNativeTitle(_ title: String, in app: XCUIApplication,
                                             file: StaticString = #filePath, line: UInt = #line) {
        let heading = app.navigationBars.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "\(title) must be a navigation bar title", file: file, line: line)
    }

    @MainActor private func press(_ direction: XCUIRemote.Button, until target: XCUIElement,
                                  file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<24 where !isFocused(target) { XCUIRemote.shared.press(direction) }
        XCTAssertTrue(isFocused(target), "Remote must reach \(target)", file: file, line: line)
    }

    @MainActor private func select(_ target: XCUIElement) throws {
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        try focus(target)
        XCUIRemote.shared.press(.select)
    }

    @MainActor private func cardAction(_ title: String, cardID: String, app: XCUIApplication) throws {
        try select(app.buttons["layout-card-" + cardID])
        try select(app.buttons[title].firstMatch)
    }

    @MainActor private func waitForValue(_ value: String, on element: XCUIElement) throws {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            element.exists && element.value as? String == value
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
    }

    @MainActor private func waitForOrder(_ later: XCUIElement, after earlier: XCUIElement) throws {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard later.exists, earlier.exists else { return false }
            // These two cards share the first row; centers ignore native focus scaling.
            return later.frame.midX > earlier.frame.midX
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
    }

    /// Directional events only. No coordinate taps, keyboard-helper text or direct
    /// activation, and never send Select unless the target really has tvOS focus.
    /// Walks the remote from the metric picker onto the range picker and picks 24 hours.
    @MainActor private func chooseDayRange(_ app: XCUIApplication) throws {
        let picker = app.descendants(matching: .any).matching(identifier: "detail-range-picker").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        try focus(app.buttons["detail-metric-picker"])
        XCUIRemote.shared.press(.down)
        let focused = NSPredicate(format: "hasFocus == true")
        XCTAssertTrue(picker.descendants(matching: .any).matching(focused).firstMatch.waitForExistence(timeout: 5) || picker.hasFocus,
                      "Remote must reach the range picker")
        let average = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Each point is an average")).firstMatch
        XCTAssertFalse(average.exists)
        XCUIRemote.shared.press(.right); XCUIRemote.shared.press(.right); XCUIRemote.shared.press(.select)
        XCTAssertTrue(average.waitForExistence(timeout: 10), "24 hours must replace the last hour")
        XCTAssertTrue(app.staticTexts["detail-chart-peak"].exists)
        capture(app, "Synthetic 24 hour history")
    }

    @MainActor private func isFocused(_ target: XCUIElement) -> Bool {
        guard target.exists else { return false }
        if target.hasFocus { return true }
        let identity = target.identifier.isEmpty ? target.label : target.identifier
        let rows = XCUIApplication().cells.containing(.button, identifier: identity)
        return rows.count == 1 && rows.firstMatch.hasFocus
    }

    @MainActor private func focus(_ target: XCUIElement) throws {
        if isFocused(target) { return }
        SessionPersistenceUITests.focusNavigationBarControl(target)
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
