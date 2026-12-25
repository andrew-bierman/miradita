import XCTest

final class DashboardUITests: XCTestCase {
    @MainActor func testRemoteNavigationAndDemoStates() throws {
        try requireDisposableDriverSimulator()
        continueAfterFailure = false
        let app = XCUIApplication()
        ScreenshotLaunchConfiguration.apply(to: app)
        app.launch()
        try resetBoardIfNeeded(app)
        try focusDriverSettingsRoute("demo", in: app)
        XCUIRemote.shared.press(.select)
        let host = app.buttons["widget-demo-server"]
        XCTAssertTrue(host.waitForExistence(timeout: 10))
        focusSheetControl(host, in: app)
        XCTAssertTrue(host.hasFocus)
        capture("dashboard-healthy-demo")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["CPU & memory • Latest 30 samples"].exists)
        let detail = app.buttons["detailed-metrics"]
        focusSheetControl(detail, in: app)
        XCTAssertTrue(detail.hasFocus)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["DEMO DETAILS • Sample data"].waitForExistence(timeout: 5))
        let metricPicker = app.buttons["detail-metric-picker"]
        focusSheetControl(metricPicker, in: app)
        XCTAssertTrue(metricPicker.hasFocus)
        XCUIRemote.shared.press(.select)
        let memory = app.buttons["metric-option-memory"]
        XCTAssertTrue(app.buttons["metric-selection-close"].waitForExistence(timeout: 5))
        focusSheetControl(memory, in: app)
        XCTAssertTrue(memory.hasFocus)
        XCTAssertTrue(memory.label.contains("Memory utilization"))
        capture("tv-metric-selection")
        XCUIRemote.shared.press(.select)
        let selected = app.staticTexts["detail-selected-metric"]
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertEqual(selected.label, "Memory utilization")
        XCTAssertFalse(app.buttons["metric-selection-close"].exists)
        capture("tv-memory-history")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.staticTexts["DEMO HISTORY"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(host.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        backgroundAndActivate(app)
        XCTAssertTrue(host.waitForExistence(timeout: 5))
        XCTAssertTrue(host.hasFocus, "Demo remote focus remains usable after returning")
        focusSheetControl(app.buttons["healthy-demo-back"], in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(waitForNativeControlFocus(app.buttons["settings-demo"], timeout: 5))
        try focusDriverSettingsRoute("connection", in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Connect to Beszel"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["Password"].exists)
        capture("sign-in")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["settings-connection"].waitForExistence(timeout: 5))
        // Removed scenario controls have no current UI route. Their state semantics
        // are exercised by ConformanceTests and the separate FlowStateUITests journey.
    }
    @MainActor func testReleaseCapabilitiesPreserveUnavailableCards() throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        let app = XCUIApplication()
        try requireDisposableDriverSimulator()
        let configuration = #"{"version":1,"title":"Availability examples","columns":2,"cards":[{"id":"offline-library","type":"statistics","title":"Offline library import","binding":{"source":"homarr:example"}},{"id":"future-card","type":"future","title":"Future card","binding":{"source":"unconfigured"},"capability":"futureCapability"}]}"#
        app.launchArguments = ["--release-capabilities", "--dashboard-json", configuration]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-offline-library").firstMatch.waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        XCTAssertFalse(app.buttons["Healthy"].exists)
        XCTAssertFalse(app.buttons["settings-developer"].exists)
        let card = app.buttons["widget-offline-library"]
        focusSheetControl(card, in: app)
        XCTAssertTrue(card.label.contains("Unavailable in this build"))
        capture("release-disabled-card")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-detail-offline-library").firstMatch.waitForExistence(timeout: 5))
        capture("release-disabled-detail")
        XCUIRemote.shared.press(.menu)
        let unknown = app.buttons["widget-future-card"]
        focusSheetControl(unknown, in: app)
        XCTAssertTrue(unknown.label.contains("Unknown capability"))
        capture("release-unknown-card")
        app.terminate(); app.launchArguments = ["--release-capabilities"]; app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-offline-library").firstMatch.waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(unknown.exists)
        try focusDriverSettingsRoute("demo", in: app)
        XCTAssertTrue(app.buttons["settings-demo"].exists)
        #else
        throw XCTSkip("Policy fixture import uses an isolated DEBUG simulator; Release defaults have a separate test.")
        #endif
    }
    @MainActor func testCleanReleaseDefaults() throws {
        #if !DEBUG
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else { throw XCTSkip("Disposable simulator only") }
        #else
        throw XCTSkip("Release defaults are checked only on a disposable simulator")
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--dashboard-json", "invalid", "--import-homepage"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "host-fixture-0").firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Healthy"].exists)
        XCTAssertFalse(app.buttons["settings-developer"].exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "dashboard-configuration-error").firstMatch.exists)
        capture("release-default-dashboard")
        try focusDriverSettingsRoute("demo", in: app)
        let demo = app.buttons["settings-demo"]
        XCTAssertTrue(SessionPersistenceUITests.isFocused(demo))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["DEMO DATA • Synthetic examples only"].waitForExistence(timeout: 5))
        capture("release-default-demo")
        #else
        throw XCTSkip("Run in the actual Release configuration.")
        #endif
    }

    @MainActor func testOfflineAccessibilityAudit() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch(); try resetBoardIfNeeded(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "host-fixture-0").firstMatch.waitForExistence(timeout: 10))
        try app.performAccessibilityAudit(for: .all)
        try focusDriverSettingsRoute("demo", in: app)
        XCTAssertTrue(app.buttons["settings-demo"].waitForExistence(timeout: 10))
        try focusDriverSettingsRoute("demo", in: app)
        let demo = app.buttons["settings-demo"]
        XCTAssertTrue(SessionPersistenceUITests.isFocused(demo))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["DEMO DATA • Synthetic examples only"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        try app.performAccessibilityAudit(for: .all)
        capture("healthy-demo-accessibility-audit")
        #else
        throw XCTSkip("Accessibility audit uses a disposable simulator only.")
        #endif
    }

    @MainActor func testCaptureInstalledConnectionState() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["CAPTURE_INSTALLED_STATE"] == "1" || environment["TEST_RUNNER_CAPTURE_INSTALLED_STATE"] == "1" else {
            throw XCTSkip("Installed-board screenshots require explicit CAPTURE_INSTALLED_STATE=1 authorization.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        try focusDriverSettingsRoute("connection", in: app)
        capture("installed-board-overview")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Connect to Beszel"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["Password"].exists)
        capture("installed-beszel-connection-state")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(waitForNativeControlFocus(app.buttons["settings-connection"], timeout: 5))
    }

    @MainActor func testUnreadableSavedConfigurationRemainsVisibleAfterRelaunch() throws {
        #if targetEnvironment(simulator)
        let environment = ProcessInfo.processInfo.environment
        guard environment["TEST_RUNNER_RELEASE_RECOVERY_FIXTURE"] == "1" || environment["RELEASE_RECOVERY_FIXTURE"] == "1" else {
            throw XCTSkip("Requires unreadable configuration seeded in a disposable simulator.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let boardWarning = app.descendants(matching: .any).matching(identifier: "dashboard-configuration-error").firstMatch
        let sourceWarning = app.descendants(matching: .any).matching(identifier: "dashboard-deployment-error").firstMatch
        XCTAssertTrue(boardWarning.waitForExistence(timeout: 10))
        XCTAssertTrue(sourceWarning.exists)
        XCTAssertTrue(boardWarning.label.contains("original data is still on this device"))
        XCTAssertTrue(sourceWarning.label.contains("original data is still on this device"))
        capture("saved-configuration-recovery")
        focusConfigurationButton(app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["configuration-close"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        app.terminate()
        app.launch()
        XCTAssertTrue(boardWarning.waitForExistence(timeout: 10))
        XCTAssertTrue(sourceWarning.exists, "Inspecting and closing the editor must not silently replace unreadable saved sources")
        #else
        throw XCTSkip("Recovery fixture must never modify a physical device.")
        #endif
    }

    @MainActor func testHealthyDemoPreservesDashboard() throws {
        try requireDisposableDriverSimulator()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        func configurationSnapshot() throws -> (Data, Data, String) {
            try focusDriverSettingsRoute("advanced", in: app)
            XCUIRemote.shared.press(.select)
            openAdvancedConfiguration(app)
            let editor = app.textFields["Configuration or Homarr board JSON"]
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            let layoutText = try XCTUnwrap(editor.value as? String)
            let layout = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(layoutText.utf8)) as? [String: Any])
            let title = try XCTUnwrap(layout["title"] as? String)
            let sources = app.buttons["configuration-sources"]
            focusSheetControl(sources, in: app)
            XCUIRemote.shared.press(.select)
            openAdvancedSources(app)
            let deploymentEditor = app.textFields["deployment-json"]
            XCTAssertTrue(deploymentEditor.waitForExistence(timeout: 5))
            let deploymentText = try XCTUnwrap(deploymentEditor.value as? String)
            let deployment = try JSONSerialization.jsonObject(with: Data(deploymentText.utf8))
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(sources.waitForExistence(timeout: 5))
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["settings-advanced"].waitForExistence(timeout: 5))
            return (try JSONSerialization.data(withJSONObject: layout, options: [.sortedKeys]),
                    try JSONSerialization.data(withJSONObject: deployment, options: [.sortedKeys]), title)
        }
        let before = try configurationSnapshot()
        // Inspect sign-in without submitting or changing any saved session.
        try focusDriverSettingsRoute("connection", in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 5))
        focusSheetControl(app.buttons["sign-in-cancel"], in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["settings-connection"].waitForExistence(timeout: 5))
        try focusDriverSettingsRoute("demo", in: app)
        let entry = app.buttons["settings-demo"]
        XCTAssertTrue(SessionPersistenceUITests.isFocused(entry))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "healthy-demo-screen").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["DEMO DATA • Synthetic examples only"].exists)
        let demoOpenedAt = Date()
        capture("healthy-demo-overview")
        let names = ["server", "workstation", "queue", "workers", "activity", "series", "health", "capacity", "network", "books", "media", "downloads"]
        func assertDemoLabel(_ element: XCUIElement) {
            let fixture = element.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "DEMO")).firstMatch
            XCTAssertTrue(element.label.contains("DEMO") || fixture.exists)
            XCTAssertFalse(element.label.contains("LIVE SOURCE"))
            XCTAssertFalse(element.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "LIVE SOURCE")).firstMatch.exists)
        }
        for name in names {
            let card = app.buttons["widget-demo-" + name]
            focusSheetControl(card, in: app)
            XCTAssertTrue(card.hasFocus, "Remote must reach \(name)")
            assertDemoLabel(card)
            capture("healthy-demo-card-" + name)
            XCUIRemote.shared.press(.select)
            let detail = app.descendants(matching: .any).matching(identifier: "widget-detail-demo-" + name).firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 5))
            assertDemoLabel(detail)
            if name == "server" || name == "workstation" {
                XCTAssertTrue(app.staticTexts["CPU & memory • Latest 30 samples"].exists)
                capture("healthy-demo-detail-" + name)
                let metrics = app.buttons["detailed-metrics"]
                focusSheetControl(metrics, in: app)
                XCUIRemote.shared.press(.select)
                XCTAssertTrue(app.staticTexts["DEMO DETAILS • Sample data"].waitForExistence(timeout: 5))
                for section in ["cpu", "memory", "swap", "storage", "network", "interfaces", "diskIO", "load", "temperatures", "filesystems", "gpu", "battery", "fans", "wifi", "system"] {
                    let target = app.descendants(matching: .any).matching(identifier: "metric-section-" + section).firstMatch
                    for _ in 0..<24 where !target.hasFocus { XCUIRemote.shared.press(.down) }
                    XCTAssertTrue(target.hasFocus, "Remote must reach \(name) / \(section)")
                    if name == "server" { capture("healthy-demo-host-" + section) }
                }
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(metrics.waitForExistence(timeout: 5))
            } else {
                XCTAssertTrue(detail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Current sample")).firstMatch.exists)
                XCTAssertFalse(detail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Stale sample")).firstMatch.exists)
                capture("healthy-demo-detail-" + name)
            }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(card.wait(for: \.hasFocus, toEqual: true, timeout: 5), "Returning from \(name) must restore card focus")
        }
        // Exercise the real 180-second freshness boundary without changing the app clock.
        // Navigation above usually consumes most of this interval.
        let agingBoundary = expectation(description: "Static demo exceeds normal sample lifetime")
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 185 - Date().timeIntervalSince(demoOpenedAt))) {
            agingBoundary.fulfill()
        }
        wait(for: [agingBoundary], timeout: 190)
        let series = app.buttons["widget-demo-series"]
        focusSheetControl(series, in: app)
        XCTAssertTrue(series.hasFocus)
        XCTAssertFalse(series.label.contains("Stale sample"))
        XCUIRemote.shared.press(.select)
        let agedDetail = app.descendants(matching: .any).matching(identifier: "widget-detail-demo-series").firstMatch
        XCTAssertTrue(agedDetail.waitForExistence(timeout: 5))
        XCTAssertTrue(agedDetail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Current sample")).firstMatch.exists,
                      "Static demo details must remain consistent with the healthy overview after 180 seconds")
        XCTAssertFalse(agedDetail.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Stale sample")).firstMatch.exists)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(series.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        let back = app.buttons["healthy-demo-back"]
        focusSheetControl(back, in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitForNativeControlFocus(entry, timeout: 5), "Leaving the demo must restore focus to its Settings entry")
        try focusDriverSettingsRoute("advanced", in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(app.buttons["settings-advanced"]), "Configuration must remain reachable after returning from the demo")
        let after = try configurationSnapshot()
        XCTAssertTrue(before.0 == after.0, "Demo navigation must not modify the installed layout")
        XCTAssertTrue(before.1 == after.1, "Demo navigation must not modify source configuration")
        XCTAssertEqual(after.2, before.2)
    }

    @MainActor func testRuntimeBoardAndPersistence() throws {
        try requireDisposableDriverSimulator()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        focusConfigurationButton(app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(app.buttons["settings-advanced"]))
        XCUIRemote.shared.press(.select)
        openAdvancedConfiguration(app)
        focusSheetControl(app.buttons["configuration-example"], in: app)
        XCUIRemote.shared.press(.select)
        confirmAction("Replace layout", in: app)
        XCTAssertEqual(app.staticTexts["configuration-saved-title"].label, "Saved layout: Home overview")
        XCUIRemote.shared.press(.menu)
        try closeDriverSettingsAndView(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-books").firstMatch.waitForExistence(timeout: 5))
        capture("runtime-board")
        backgroundAndActivate(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-books").firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-books").firstMatch.waitForExistence(timeout: 5))
        // Restore the simulator's default board for other tests and manual previews.
        focusConfigurationButton(app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(app.buttons["settings-advanced"]))
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(app.staticTexts["configuration-saved-title"].label, "Saved layout: Home overview", "Saved title survives relaunch")
        openAdvancedConfiguration(app)
        focusSheetControl(app.buttons["configuration-reset"], in: app)
        XCUIRemote.shared.press(.select)
        confirmAction("Replace layout", in: app)
        XCUIRemote.shared.press(.menu)
        try closeDriverSettingsAndView(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "host-fixture-0").firstMatch.waitForExistence(timeout: 5))
    }
    @MainActor func testGalleryMetricDrilldownRemainsDemo() throws {
        try requireDisposableDriverSimulator()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        try focusDriverSettingsRoute("developer", in: app)
        let gallery = app.buttons["settings-developer"]
        XCTAssertTrue(SessionPersistenceUITests.isFocused(gallery))
        XCUIRemote.shared.press(.select)
        let computer = app.buttons["widget-metrics"]
        XCTAssertTrue(computer.waitForExistence(timeout: 5))
        for _ in 0..<8 where !computer.hasFocus { XCUIRemote.shared.press(.up) }
        XCTAssertTrue(computer.hasFocus)
        XCUIRemote.shared.press(.select)
        let detail = app.descendants(matching: .any).matching(identifier: "widget-detail-metrics").firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        let host = app.buttons["Example host"]
        let hostCell = app.cells.containing(.button, identifier: "Example host").firstMatch
        func hostFocused() -> Bool { (host.exists && host.hasFocus) || (hostCell.exists && hostCell.hasFocus) }
        // Start above the target after the destination has settled.
        for _ in 0..<6 { XCUIRemote.shared.press(.up) }
        for _ in 0..<8 {
            if hostFocused() { break }
            XCUIRemote.shared.press(.down)
        }
        if !hostFocused() {
            capture("gallery-host-focus-failure")
            let tree = XCTAttachment(string: app.debugDescription)
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertTrue(hostFocused())
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["DEMO DETAILS • Sample data"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["BESZEL DETAILS • Live source"].exists)
        capture("gallery-metric-demo-details")
        XCUIRemote.shared.press(.menu)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(computer.waitForExistence(timeout: 5))
    }

    @MainActor func testRemoteMetricVisibilityAndDensityPersist() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch(); try resetBoardIfNeeded(app)
        try focusDriverSettingsRoute("metrics", in: app)
        XCUIRemote.shared.press(.select)
        let density = app.buttons["card-density-computers"]
        focusSheetControl(density, in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(density))
        XCUIRemote.shared.press(.select)
        let detailed = app.buttons["Detailed"]
        focusSheetControl(detailed, in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(detailed))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(density.waitForExistence(timeout: 5))
        XCTAssertTrue(density.label.contains("Detailed") || (density.value as? String)?.contains("Detailed") == true)
        let memory = app.descendants(matching: .any).matching(identifier: "metric-visibility-computers-memory").firstMatch
        focusSheetControl(memory, in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(memory))
        XCTAssertEqual(memory.value as? String, "1")
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(memory.value as? String, "0")
        XCTAssertTrue(density.label.contains("Detailed") || (density.value as? String)?.contains("Detailed") == true, "Toggling Memory must not change density")
        capture("tv-density-and-hidden-memory")
        dismissSheet(app.buttons["metric-visibility-close"], revealing: app.buttons["settings-metrics"])
        try closeDriverSettingsAndView(app)
        app.terminate(); app.launch()
        let uptime = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Uptime:")).firstMatch
        XCTAssertTrue(uptime.waitForExistence(timeout: 10), "Detailed home information must persist")
        try focusDriverSettingsRoute("metrics", in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(memory.waitForExistence(timeout: 5))
        XCTAssertEqual(memory.value as? String, "0", "Hidden memory section must persist")
        XCTAssertTrue(density.label.contains("Detailed") || (density.value as? String)?.contains("Detailed") == true, "Detailed density survives relaunch")
        focusSheetControl(memory, in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(memory))
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(memory.value as? String, "1")
        focusSheetControl(density, in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(density))
        XCUIRemote.shared.press(.select)
        let standard = app.buttons["Standard"]
        focusSheetControl(standard, in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(standard), "Standard must receive remote focus before explicit selection")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(density.waitForExistence(timeout: 5))
        XCTAssertTrue(density.label.contains("Standard") || (density.value as? String)?.contains("Standard") == true)
        dismissSheet(app.buttons["metric-visibility-close"], revealing: app.buttons["settings-metrics"])
        try closeDriverSettingsAndView(app)
        XCTAssertFalse(uptime.exists, "Standard restores the simpler home card")
    }

    @MainActor func testRemoteSourceEditorAndPrivacyNavigation() throws {
        try requireDisposableDriverSimulator()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        try focusDriverSettingsRoute("advanced", in: app)
        XCUIRemote.shared.press(.select)
        let sources = app.buttons["configuration-sources"]
        focusSheetControl(sources, in: app); XCUIRemote.shared.press(.select)
        openAdvancedSources(app)
        let editor = app.textFields["deployment-json"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        focusSheetControl(editor, in: app)
        let original = try XCTUnwrap(editor.value as? String)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(original.utf8)) as? [String: Any])
        XCTAssertEqual(json["version"] as? Int, 1)
        // Saving existing validated text exercises the actual remote action without
        // importing any new endpoint, credentials or fixtures through a test seam.
        let save = app.buttons["deployment-apply"]
        focusSheetControl(save, in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        XCTAssertFalse(editor.exists)
        focusSheetControl(sources, in: app); XCUIRemote.shared.press(.select)
        openAdvancedSources(app)
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let saved = try XCTUnwrap(editor.value as? String)
        let savedJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(saved.utf8)) as? NSDictionary)
        XCTAssertEqual(savedJSON, json as NSDictionary)
        capture("tv-source-editor-preserved")
        dismissSheet(editor, revealing: sources)
        dismissSheet(app.buttons["configuration-close"], revealing: app.buttons["settings-advanced"])
        try focusDriverSettingsRoute("about", in: app)
        let privacy = app.buttons["settings-about"]
        XCTAssertTrue(SessionPersistenceUITests.isFocused(privacy)); XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Credentials and connections"].waitForExistence(timeout: 5))
        let independent = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "It does not stop Homepage requests.")).firstMatch
        XCTAssertTrue(independent.exists)
        let close = app.buttons["about-close"]
        focusSheetControl(close, in: app)
        capture("tv-privacy-remote-navigation")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitForNativeControlFocus(privacy, timeout: 5))
    }

    @MainActor func testRemoteInvalidJSONAndURLKeepSavedBoard() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch(); try resetBoardIfNeeded(app)
        focusConfigurationButton(app); XCUIRemote.shared.press(.select)
        let savedTitle = app.staticTexts["configuration-saved-title"]
        XCTAssertEqual(savedTitle.label, "Saved layout: At a glance")
        openAdvancedConfiguration(app)
        let editor = app.textFields["Configuration or Homarr board JSON"]
        try replaceRemoteText(editor, with: "{", in: app)
        let apply = app.buttons["configuration-apply"]
        focusSheetControl(apply, in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Invalid configuration. Use version 1, 1–4 columns, and at most 32 cards with unique IDs."].waitForExistence(timeout: 5))
        XCTAssertEqual(savedTitle.label, "Saved layout: At a glance")
        let url = app.textFields["HTTPS configuration URL"]
        try replaceRemoteText(url, with: "not-a-valid-url", in: app)
        let load = app.buttons["configuration-preview"]
        focusSheetControl(load, in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Could not load configuration. Use an HTTPS URL without credentials, query, or fragment. Redirects are not accepted."].waitForExistence(timeout: 5))
        XCTAssertEqual(savedTitle.label, "Saved layout: At a glance")
        focusSheetControl(app.buttons["configuration-advanced"], in: app)
        capture("tv-invalid-json-and-url-preserved")
        let downloadError = app.staticTexts["Could not load configuration. Use an HTTPS URL without credentials, query, or fragment. Redirects are not accepted."]
        let reset = app.buttons["configuration-reset"]
        focusSheetControl(reset, in: app); XCUIRemote.shared.press(.select)
        confirmAction("Replace layout", in: app)
        XCTAssertTrue(downloadError.wait(for: \.exists, toEqual: false, timeout: 5), "Reset must clear the previous validation error before testing transport failure")
        XCTAssertEqual(savedTitle.label, "Saved layout: At a glance")
        try replaceRemoteText(url, with: "https://127.0.0.1:1/config", in: app)
        focusSheetControl(load, in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(downloadError.waitForExistence(timeout: 35), "A failed loopback download must report failure rather than replacing the saved board")
        XCTAssertEqual(savedTitle.label, "Saved layout: At a glance")
        focusSheetControl(app.buttons["configuration-advanced"], in: app)
        capture("tv-failed-configuration-download-preserved")
        dismissSheet(app.buttons["configuration-close"], revealing: app.buttons["settings-advanced"])
        app.terminate(); app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "host-fixture-0").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["host-fixture-0"].exists)
    }

    @MainActor func testRemoteSourceEditingFailedImportAndRemovalPersist() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Source editing requires a disposable tvOS simulator; physical-device deployment is preserved.")
        #else
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch(); try resetBoardIfNeeded(app)
        focusConfigurationButton(app); XCUIRemote.shared.press(.select)
        let sources = app.buttons["configuration-sources"]
        func openSources() {
            focusSheetControl(sources, in: app); XCUIRemote.shared.press(.select)
            openAdvancedSources(app)
            XCTAssertTrue(app.textFields["deployment-json"].waitForExistence(timeout: 5))
        }
        let editor = app.textFields["deployment-json"]
        let save = app.buttons["deployment-apply"]
        let boardURL = "https://127.0.0.1:1/board"
        openSources()
        let existing = try remoteSourceJSON(editor)
        guard let existingSources = existing["sources"] as? [Any], existingSources.isEmpty,
              existing["boardURL"] == nil || existing["boardURL"] as? String == boardURL else {
            throw XCTSkip("Source editing requires a disposable empty deployment or this test's loopback fixture; existing deployment is preserved.")
        }
        // No metric sources means no polling. This loopback board is requested
        // only by the explicit import action below; it is not an external service.
        try replaceRemoteText(editor, with: #"{"version":1,"boardURL":"https://127.0.0.1:1/board","sources":[]}"#, in: app)
        focusSheetControl(save, in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(editor.wait(for: \.exists, toEqual: false, timeout: 5))
        openSources()
        var saved = try remoteSourceJSON(editor)
        XCTAssertEqual(saved["boardURL"] as? String, boardURL)
        try replaceRemoteText(editor, with: #"{"version":2,"sources":[]}"#, in: app)
        focusSheetControl(save, in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Invalid deployment configuration. Check the version, endpoints and field mappings."].waitForExistence(timeout: 5))
        XCTAssertTrue(editor.exists)
        dismissSheet(editor, revealing: sources)
        openSources()
        saved = try remoteSourceJSON(editor)
        XCTAssertEqual(saved["version"] as? Int, 1)
        XCTAssertEqual(saved["boardURL"] as? String, boardURL, "Rejected edit must preserve the valid source configuration")
        dismissSheet(editor, revealing: sources)
        let homepage = app.buttons["configuration-homepage"]
        focusSheetControl(homepage, in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@",
            "Could not read Homepage. Check the board endpoint and this device’s network access in Configure sources, then try again. Your current board is unchanged.")).firstMatch.waitForExistence(timeout: 25))
        XCTAssertEqual(app.staticTexts["configuration-saved-title"].label, "Saved layout: At a glance")
        capture("tv-failed-loopback-import-preserved")
        openSources()
        let remove = app.buttons["Remove sources"]
        focusSheetControl(remove, in: app); XCUIRemote.shared.press(.select)
        confirmAction("Remove sources", in: app)
        XCTAssertTrue(editor.wait(for: \.exists, toEqual: false, timeout: 5))
        dismissSheet(app.buttons["configuration-close"], revealing: app.buttons["settings-advanced"])
        app.terminate(); app.launch()
        focusConfigurationButton(app); XCUIRemote.shared.press(.select)
        openSources()
        saved = try remoteSourceJSON(editor)
        XCTAssertNil(saved["boardURL"], "Removed board URL must not return after relaunch")
        XCTAssertEqual((saved["sources"] as? [Any])?.count, 0)
        dismissSheet(editor, revealing: sources)
        dismissSheet(app.buttons["configuration-close"], revealing: app.buttons["settings-advanced"])
        #endif
    }

    @MainActor func testGuidedPreviewAndBoardEndpointPreserveConfiguration() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Guided editing uses only a disposable simulator.")
        #else
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch(); try resetBoardIfNeeded(app)
        focusConfigurationButton(app); XCUIRemote.shared.press(.select)
        XCTAssertFalse(app.textFields["Configuration or Homarr board JSON"].exists)
        XCTAssertTrue(app.buttons["configuration-sources"].exists)
        Thread.sleep(forTimeInterval: 1) // Let the native sheet transition finish before capturing.
        capture("guided-dashboard-setup")
        let sources = app.buttons["configuration-sources"]
        focusSheetControl(sources, in: app); XCUIRemote.shared.press(.select)
        XCTAssertFalse(app.textFields["deployment-json"].exists)
        Thread.sleep(forTimeInterval: 1) // Let the native sheet transition finish before capturing.
        capture("guided-source-setup")
        let endpoint = app.textFields["deployment-board-url"]
        try replaceRemoteText(endpoint, with: "https://127.0.0.1:1/board", in: app)
        focusSheetControl(app.buttons["deployment-save-board-url"], in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        openAdvancedConfiguration(app)
        let editor = app.textFields["Configuration or Homarr board JSON"]
        try replaceRemoteText(editor, with: #"{"version":1,"title":"Preview workspace","columns":2,"cards":[{"id":"library","type":"statistics","title":"Library mapping","binding":{"source":"demo:audiobookshelf","fieldKeys":[]},"notice":"1 unsupported mapping. No supported fields selected."}]}"#, in: app)
        capture("guided-advanced-config")
        focusSheetControl(app.buttons["configuration-apply"], in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["configuration-preview-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["configuration-saved-title"].label, "Saved layout: At a glance")
        Thread.sleep(forTimeInterval: 1) // Let the native sheet transition finish before capturing.
        capture("guided-import-preview")
        focusSheetControl(app.buttons["configuration-cancel-preview"], in: app); XCUIRemote.shared.press(.select)
        XCTAssertFalse(app.buttons["configuration-use-preview"].exists)
        XCTAssertEqual(app.staticTexts["configuration-saved-title"].label, "Saved layout: At a glance")
        capture("guided-import-cancelled")
        focusSheetControl(app.buttons["configuration-apply"], in: app); XCUIRemote.shared.press(.select)
        focusSheetControl(app.buttons["configuration-use-preview"], in: app); XCUIRemote.shared.press(.select)
        XCTAssertEqual(app.staticTexts["configuration-saved-title"].label, "Saved layout: Preview workspace")
        capture("guided-import-applied")
        XCUIRemote.shared.press(.menu); app.terminate(); app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-library").firstMatch.waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        let mappedCard = app.buttons["widget-library"]
        XCTAssertTrue(mappedCard.waitForExistence(timeout: 5))
        XCTAssertTrue(mappedCard.label.contains("1 unsupported mapping"))
        focusSheetControl(mappedCard, in: app)
        capture("guided-import-restored-notice")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["1 unsupported mapping. No supported fields selected."].waitForExistence(timeout: 5))
        capture("guided-import-detail-notice")
        XCUIRemote.shared.press(.menu)
        focusConfigurationButton(app); XCUIRemote.shared.press(.select)
        focusSheetControl(sources, in: app); XCUIRemote.shared.press(.select)
        XCTAssertEqual(endpoint.value as? String, "https://127.0.0.1:1/board")
        openAdvancedSources(app)
        let saved = try remoteSourceJSON(app.textFields["deployment-json"])
        XCTAssertEqual((saved["sources"] as? [Any])?.count, 0)
        XCTAssertEqual(saved["boardURL"] as? String, "https://127.0.0.1:1/board")
        #endif
    }

    @MainActor private func openAdvancedConfiguration(_ app: XCUIApplication) {
        if app.textFields["Configuration or Homarr board JSON"].exists { return }
        focusSheetControl(app.buttons["configuration-advanced"], in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.textFields["Configuration or Homarr board JSON"].waitForExistence(timeout: 5))
    }
    @MainActor private func openAdvancedSources(_ app: XCUIApplication) {
        if app.textFields["deployment-json"].exists { return }
        focusSheetControl(app.buttons["deployment-advanced"], in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.textFields["deployment-json"].waitForExistence(timeout: 5))
    }
    @MainActor private func confirmAction(_ title: String, in app: XCUIApplication) {
        let matches = app.alerts.buttons.matching(identifier: title)
        XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 5))
        // tvOS exposes both wrapper and leaf buttons for alert actions.
        // Confirm focus on a matching element before sending Select.
        func focused() -> Bool { matches.allElementsBoundByIndex.contains { $0.hasFocus } }
        for _ in 0..<2 where !focused() { XCUIRemote.shared.press(.right) }
        for _ in 0..<2 where !focused() { XCUIRemote.shared.press(.left) }
        XCTAssertTrue(focused())
        guard focused() else { return }
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.alerts.firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
    }

    @MainActor private func remoteSourceJSON(_ editor: XCUIElement) throws -> [String: Any] {
        let value = try XCTUnwrap(editor.value as? String)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(value.utf8)) as? [String: Any])
    }

    @MainActor private func replaceRemoteText(_ field: XCUIElement, with text: String, in app: XCUIApplication) throws {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let existing = try XCTUnwrap(field.value as? String)
        // Placeholder text is not input. Every other existing value is cleared
        // through actual keyboard events, not launch arguments or stored defaults.
        let placeholders = ["HTTPS configuration URL", "Configuration or Homarr board JSON", "Source JSON", "Board endpoint URL"]
        let count = placeholders.contains(existing) ? 0 : existing.count
        focusSheetControl(field, in: app)
        XCUIRemote.shared.press(.select)
        let keyboard = app.keyboards.firstMatch
        let shown = keyboard.waitForExistence(timeout: 5)
        if !shown {
            capture("tv-text-entry-keyboard-missing")
            let tree = XCTAttachment(string: app.debugDescription)
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertTrue(shown, "Remote Select must open the actual tvOS keyboard")
        let keyboardTree = XCTAttachment(string: app.debugDescription)
        keyboardTree.name = "tv-native-keyboard-before-edit"
        keyboardTree.lifetime = .keepAlways
        add(keyboardTree)
        capture("tv-native-keyboard-before-edit")
        // tvOS can replace the app field with a system keyboard field while
        // editing. Send events to its focused descendant through the app.
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + text)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(keyboard.wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Closing the keyboard must retain the configuration sheet")
        XCTAssertEqual(field.value as? String, text, "Native text editing must produce the exact intended draft")
    }

    @MainActor private func dismissSheet(_ current: XCUIElement, revealing parent: XCUIElement) {
        XCTAssertTrue(current.exists)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(current.wait(for: \.exists, toEqual: false, timeout: 5), "Dismiss each sheet before sending another Menu")
        XCTAssertTrue(parent.waitForExistence(timeout: 5))
    }

    @MainActor private func waitForNativeControlFocus(_ target: XCUIElement, timeout: TimeInterval) -> Bool {
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            SessionPersistenceUITests.isFocused(target)
        }, object: nil)
        return XCTWaiter.wait(for: [focused], timeout: timeout) == .completed
    }

    /// Traverse real controls in vertically stacked sheets, including segmented
    /// density choices and horizontal action rows. Never select without focus.
    @MainActor private func focusSheetControl(_ target: XCUIElement, in app: XCUIApplication) {
        if SessionPersistenceUITests.isFocused(target) { return }
        SessionPersistenceUITests.focusNavigationBarControl(target)
        for _ in 0..<20 {
            if SessionPersistenceUITests.isFocused(target) { return }
            XCUIRemote.shared.press(.up)
        }
        // Guided setup uses a vertical stack; reach it directly before the
        // fallback traversal needed by segmented metric controls.
        for _ in 0..<32 {
            if SessionPersistenceUITests.isFocused(target) { return }
            XCUIRemote.shared.press(.down)
        }
        // A vertical-only search ends at Close. Rewind before sweeping
        // horizontal picker choices, otherwise those rows are never revisited.
        for _ in 0..<20 { XCUIRemote.shared.press(.up) }
        for _ in 0..<24 {
            for _ in 0..<4 {
                if SessionPersistenceUITests.isFocused(target) { return }
                XCUIRemote.shared.press(.left)
            }
            for _ in 0..<5 {
                if SessionPersistenceUITests.isFocused(target) { return }
                XCUIRemote.shared.press(.right)
            }
            for _ in 0..<4 { XCUIRemote.shared.press(.left) }
            XCUIRemote.shared.press(.down)
        }
        capture("tv-sheet-control-focus-failure")
        let tree = XCTAttachment(string: app.debugDescription)
        tree.lifetime = .keepAlways
        add(tree)
        XCTFail("Remote could not focus \(target)")
    }

    @MainActor func testInstalledHomepagePreviewAndCancel() throws {
        guard let data = ProcessInfo.processInfo.environment["MIRADITA_HOMEPAGE_PREVIEW_EXPECTATIONS"]?.data(using: .utf8) else {
            throw XCTSkip("Provide independently observed Homepage titles and card count for read-only preview acceptance")
        }
        struct Expected: Decodable { let titles: [String]; let cardCount: Int }
        let expected = try JSONDecoder().decode(Expected.self, from: data)
        XCTAssertFalse(expected.titles.isEmpty)
        continueAfterFailure = false
        let app = XCUIApplication(); app.launch()
        focusConfigurationButton(app); XCUIRemote.shared.press(.select)
        let saved = app.staticTexts["configuration-saved-title"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        let originalTitle = saved.label
        let preview = app.buttons["configuration-homepage"]
        focusSheetControl(preview, in: app); XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["configuration-preview-title"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.staticTexts["\(expected.cardCount) cards • 2 columns"].exists)
        for title in expected.titles { XCTAssertTrue(app.staticTexts[title].firstMatch.exists, "Preview accounts for \(title)") }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Independent Beszel host source")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "No widget: this service is link-only")).firstMatch.exists)
        let cancel = app.buttons["configuration-cancel-preview"]
        focusSheetControl(cancel, in: app)
        capture("homepage-live-preview")
        XCUIRemote.shared.press(.select)
        XCTAssertFalse(app.buttons["configuration-use-preview"].exists)
        XCTAssertEqual(saved.label, originalTitle)
        capture("homepage-live-preview-cancelled")
        XCUIRemote.shared.press(.menu)
    }

    @MainActor func testHostConfigurationNoticeSurvivesRelaunch() throws {
        #if !targetEnvironment(simulator) || !DEBUG
        throw XCTSkip("Notice injection requires a Debug build on a disposable simulator.")
        #else
        continueAfterFailure = false
        let app = XCUIApplication()
        try requireDisposableDriverSimulator()
        let notice = "Independent Beszel host source; not inferred from Homepage service links."
        app.launchArguments = ["--dashboard-json", #"{"version":1,"title":"Host notice acceptance","columns":2,"cards":[{"id":"computers","type":"hosts","binding":{"source":"beszel"},"notice":"Independent Beszel host source; not inferred from Homepage service links."}]}"#]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "host-fixture-0").firstMatch.waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        let host = app.buttons["host-fixture-0"]
        XCTAssertTrue(host.waitForExistence(timeout: 10))
        XCTAssertTrue(host.label.contains(notice), "Configured host cards must explain their independent source")
        app.terminate(); app.launchArguments = []; app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "host-fixture-0").firstMatch.waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(host.waitForExistence(timeout: 10))
        XCTAssertTrue(host.label.contains(notice), "Notice survives restored configuration")
        for _ in 0..<8 where !host.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(host.hasFocus)
        capture("host-configuration-notice-card")
        XCUIRemote.shared.press(.select)
        capture("host-configuration-notice-history")
        XCTAssertTrue(app.staticTexts[notice].waitForExistence(timeout: 5), "History retains the complete configuration explanation")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(host.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        #endif
    }

    @MainActor func testLiveHomepageConfigurationAndCards() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["MIRADITA_LIVE_HOMEPAGE"] == "1",
              let deployment = environment["MIRADITA_DEPLOYMENT_JSON"], !deployment.isEmpty,
              let expectedJSON = environment["MIRADITA_LIVE_EXPECTED_CARDS_JSON"],
              let boardTitle = environment["MIRADITA_LIVE_BOARD_TITLE"], !boardTitle.isEmpty else {
            throw XCTSkip("Live test needs explicit external deployment JSON, board title, and expected card IDs/text")
        }
        try requireDisposableDriverSimulator()
        struct ExpectedCard: Decodable { let id: String; let text: String }
        let expected = try JSONDecoder().decode([ExpectedCard].self, from: Data(expectedJSON.utf8))
        XCTAssertFalse(expected.isEmpty)
        XCTAssertLessThanOrEqual(expected.count, 32)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--deployment-json", deployment]
        app.launch()
        focusConfigurationButton(app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["configuration-homepage"].waitForExistence(timeout: 5))
        focusSheetControl(app.buttons["configuration-homepage"], in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(app.buttons["configuration-homepage"]))
        XCUIRemote.shared.press(.select)
        let loaded = NSPredicate(format: "exists == false")
        expectation(for: loaded, evaluatedWith: app.progressIndicators.firstMatch)
        waitForExpectations(timeout: 25)
        focusSheetControl(app.buttons["configuration-use-preview"], in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(app.staticTexts["configuration-saved-title"].label, "Saved layout: " + boardTitle)
        XCUIRemote.shared.press(.menu)
        try closeDriverSettingsAndView(app)
        XCUIRemote.shared.press(.menu)
        for (index, expectedCard) in expected.enumerated() {
            XCTAssertFalse(expectedCard.id.isEmpty)
            XCTAssertFalse(expectedCard.text.isEmpty)
            let card = focusCard(id: "widget-" + expectedCard.id, in: app)
            let value = card.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", expectedCard.text)).firstMatch
            XCTAssertTrue(card.label.contains(expectedCard.text) || value.waitForExistence(timeout: 10), "Focused card must show its externally specified expected state")
            capture("live-source-card-\(index)")
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-detail-" + expectedCard.id).firstMatch.waitForExistence(timeout: 5))
            capture("live-source-detail-\(index)")
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertTrue(card.wait(for: \.hasFocus, toEqual: true, timeout: 5), "Returning from source details must restore remote focus")
        }
    }
    private func requireDisposableDriverSimulator() throws {
        #if targetEnvironment(simulator) && DEBUG
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else {
            throw XCTSkip("Explicit disposable simulator required before driver configuration changes")
        }
        #else
        throw XCTSkip("Driver configuration changes require a disposable DEBUG simulator")
        #endif
    }

    @MainActor private func focusDriverSettingsRoute(_ route: String, in app: XCUIApplication) throws {
        if !app.buttons["settings-refresh"].exists {
            if !app.buttons["dashboard-settings-open"].exists { XCUIRemote.shared.press(.menu) }
            let settings = app.buttons["dashboard-settings-open"]
            XCTAssertTrue(settings.waitForExistence(timeout: 5))
            focusSheetControl(settings, in: app)
            XCTAssertTrue(settings.hasFocus)
            XCUIRemote.shared.press(.select)
        }
        XCTAssertTrue(app.buttons["settings-refresh"].waitForExistence(timeout: 5))
        let entry = app.buttons["settings-" + route]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        focusSheetControl(entry, in: app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(entry))
    }

    @MainActor private func closeDriverSettingsAndView(_ app: XCUIApplication) throws {
        let close = app.buttons["settings-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        focusSheetControl(close, in: app)
        XCTAssertTrue(close.hasFocus)
        XCUIRemote.shared.press(.select)
        let done = app.buttons["dashboard-edit-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        focusSheetControl(done, in: app)
        XCTAssertTrue(done.hasFocus)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(done.wait(for: \.exists, toEqual: false, timeout: 5))
    }

    @MainActor private func focusConfigurationButton(_ app: XCUIApplication) {
        do { try focusDriverSettingsRoute("advanced", in: app) }
        catch { XCTFail("Could not reach Settings configuration: \(error)") }
    }

    @MainActor private func backgroundAndActivate(_ app: XCUIApplication) {
        XCUIRemote.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    }

    @MainActor private func focusCard(id: String, in app: XCUIApplication) -> XCUIElement {
        let card = app.descendants(matching: .any).matching(identifier: id).firstMatch
        let anchor = app.buttons["host-fixture-0"]
        for _ in 0..<24 {
            if anchor.exists && anchor.hasFocus { break }
            XCUIRemote.shared.press(.up)
            for _ in 0..<3 {
                if anchor.exists && anchor.hasFocus { break }
                XCUIRemote.shared.press(.left)
            }
        }
        XCTAssertTrue(anchor.exists && anchor.hasFocus, "Begin traversal from the first host navigation card")
        for _ in 0..<12 {
            // Descend from the left column so a final singleton card is not
            // skipped when the preceding row ends in the right column.
            for _ in 0..<3 { XCUIRemote.shared.press(.left) }
            XCUIRemote.shared.press(.down)
            for column in 0..<4 {
                if card.exists && card.hasFocus { return card }
                if column < 3 { XCUIRemote.shared.press(.right) }
            }
            if app.buttons["settings-advanced"].hasFocus { break }
        }
        capture("live-card-focus-failure")
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "live-card-accessibility-tree"
        tree.lifetime = .keepAlways
        add(tree)
        XCTFail("Could not focus \(id) using the remote")
        return card
    }

    @MainActor private func resetBoardIfNeeded(_ app: XCUIApplication) throws {
        try requireDisposableDriverSimulator()
        // A title is not a configuration fingerprint: density/visibility may
        // have changed without renaming the board, including in a failed test.
        focusConfigurationButton(app)
        XCTAssertTrue(SessionPersistenceUITests.isFocused(app.buttons["settings-advanced"]))
        XCUIRemote.shared.press(.select)
        openAdvancedConfiguration(app)
        focusSheetControl(app.buttons["configuration-reset"], in: app)
        XCUIRemote.shared.press(.select)
        confirmAction("Replace layout", in: app)
        XCUIRemote.shared.press(.menu)
        app.terminate()
        app.launch()
    }
    @MainActor private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 1) // Capture settled native transitions, not animated overlays.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// Used only by the two screenshot batch tests; normal UI tests keep their launch settings.
enum ScreenshotLaunchConfiguration {
    @MainActor static func apply(to app: XCUIApplication) {
        let environment = ProcessInfo.processInfo.environment
        guard let appearance = environment["SCREENSHOT_APPEARANCE"] ?? environment["TEST_RUNNER_SCREENSHOT_APPEARANCE"],
              ["dark", "light"].contains(appearance) else { return }
        app.launchArguments += ["--screenshot-appearance", appearance, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }
}
