import XCTest

/// Opt-in integration against tools/test-beszel-session-server.py, never a real hub.
final class SessionPersistenceUITests: XCTestCase {
    @MainActor
    func testRememberRelaunchAndForgetWithLoopbackFixture() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["MIRADITA_SESSION_FIXTURE"] == "1",
              let origin = environment["MIRADITA_SESSION_FIXTURE_ORIGIN"],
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
        // A hosts-only board and no sources, regardless of what earlier plan tests saved.
        let fixtureArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                "--dashboard-json", #"{"version":1,"title":"Session fixture","columns":2,"cards":[{"id":"computers","type":"hosts","binding":{"source":"beszel"}}]}"#,
                                "--deployment-json", #"{"version":1,"sources":[]}"#]
        app.launchArguments = fixtureArguments
        app.launch()
        // Recover only this fixture after an interrupted prior test; never touch another account.
        if Self.host("sessionfixture1", in: app).waitForExistence(timeout: 5) {
            try Self.forgetFixtureIfPresent(app)
            app.terminate()
            app.launch()
        }
        XCTAssertTrue(Self.host("fixture-0", in: app).waitForExistence(timeout: 15), "Dedicated simulator must start in demo with no saved real session")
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
        let remember = app.descendants(matching: .any).matching(identifier: "remember-beszel-session").firstMatch
        Self.scrollDownToExist(remember)
        XCTAssertTrue(remember.exists)
        let submit = app.buttons["sign-in-submit"]
        Self.scrollDownToExist(submit)
        XCTAssertTrue(submit.exists, "Connect must follow the sign-in fields")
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
        XCTAssertTrue(Self.host("sessionfixture1", in: app).waitForExistence(timeout: 20))
        let signedIn = try await counters(origin)
        XCTAssertEqual(signedIn["auth_200"], 1)
        let firstSystems = signedIn["systems_200", default: 0]
        XCTAssertGreaterThan(firstSystems, 0)

        if environment["MIRADITA_REFRESH_LAYOUT_CHECK"] == "1" {
            try Self.checkSettingsRefresh(app, host: Self.host("sessionfixture1", in: app), count: 1)
        }

        app.terminate()
        app.launchArguments = fixtureArguments // No origin, login or token injected.
        app.launch()
        XCTAssertTrue(Self.host("sessionfixture1", in: app).waitForExistence(timeout: 20), "Keychain session must restore the fixture host")
        try Self.assertConnectionSummary(app, connected: true)
        let restored = try await counters(origin)
        XCTAssertEqual(restored["auth_200"], 1, "Restoration must reuse the session without another password login")
        XCTAssertGreaterThan(restored["refresh_200", default: 0], signedIn["refresh_200", default: 0], "Restoration must renew the session")
        XCTAssertGreaterThan(restored["systems_200", default: 0], firstSystems)
        try Self.forgetFixtureIfPresent(app)
        XCTAssertTrue(Self.host("fixture-0", in: app).waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(Self.host("fixture-0", in: app).waitForExistence(timeout: 15))
        // A restore can land after the demo host appears; give it the same window it gets when signed in.
        XCTAssertFalse(Self.host("sessionfixture1", in: app).waitForExistence(timeout: 20), "Forget must not restore the fixture session")
        try Self.assertConnectionSummary(app, connected: false)
        let afterForget = try await counters(origin)
        XCTAssertEqual(afterForget["auth_200"], 1)
    }

    /// Opt-in paired-device acceptance. Credentials enter inside the app, never XCTest.
    /// The runner must keep screenshots/attachments disabled (keepNever).
    /// Uses draft-only controls on hardware. Never chooses Save layout or enters credentials.
    @MainActor func testLiveChartDraftEditingAndCancel() throws {
        #if targetEnvironment(simulator) && DEBUG
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else { throw XCTSkip("Disposable simulator only") }
        #else
        guard ProcessInfo.processInfo.environment["MIRADITA_CANDIDATE_RESTORE_ONLY"] == "1" else { throw XCTSkip("Existing-session physical opt-in only") }
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        #if targetEnvironment(simulator) && DEBUG
        app.launchArguments = ["--release-capabilities", "--dashboard-json", #"{"version":1,"title":"Draft acceptance","columns":4,"cards":[{"id":"hosts","type":"hosts","size":"small","binding":{"source":"beszel"}}]}"#, "--deployment-json", #"{"version":1,"sources":[]}"#]
        #endif
        app.launchArguments += ["--screenshot-appearance", "light"]
        app.launch()
        let hosts = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'host-'"))
        XCTAssertTrue(hosts.firstMatch.waitForExistence(timeout: 30))
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["dashboard-arrange-open"])
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'layout-card-'"))
        let originalIDs = cards.allElementsBoundByIndex.map(\.identifier)
        try Self.select(app.buttons["layout-grid-options"])
        let originalPaging = app.buttons["layout-screen-paging"].value as? String
        try Self.select(app.buttons["layout-screen-paging"])
        XCTAssertNotEqual(app.buttons["layout-screen-paging"].value as? String, originalPaging)
        try Self.select(app.buttons["layout-appearance"])
        let selectedAppearance = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'appearance-' AND value == 'Selected'"))
        let originalAppearance = Set(selectedAppearance.allElementsBoundByIndex.map(\.identifier))
        try Self.select(app.buttons["appearance-background-slate"])
        try Self.select(app.buttons["appearance-accent-teal"])
        XCTAssertEqual(app.buttons["appearance-background-slate"].value as? String, "Selected")
        let appearance = XCTAttachment(screenshot: app.screenshot()); appearance.name = "appearance-controls"; appearance.lifetime = .keepAlways; add(appearance)
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["layout-grid-close"])
        XCTAssertTrue(app.buttons["layout-grid-close"].wait(for: \.exists, toEqual: false, timeout: 5))
        let draft = XCTAttachment(screenshot: app.screenshot()); draft.name = "appearance-live-draft"; draft.lifetime = .keepAlways; add(draft)
        try Self.select(app.buttons["layout-grid-options"])
        try Self.select(app.buttons["layout-add-chart"])
        try Self.select(app.buttons["chart-style"])
        try Self.select(app.buttons["Area"])
        try Self.select(app.buttons["chart-save"])
        XCTAssertTrue(app.buttons["chart-save"].wait(for: \.exists, toEqual: false, timeout: 5))
        let added = cards.allElementsBoundByIndex.filter { !originalIDs.contains($0.identifier) }
        XCTAssertEqual(added.count, 1)
        let chart = try XCTUnwrap(added.first)
        try Self.select(chart)
        try Self.select(app.buttons.matching(identifier: "Large").firstMatch)
        Self.focusControl(chart)
        XCTAssertTrue(Self.isFocused(chart))
        let preview = XCTAttachment(screenshot: app.screenshot()); preview.name = "current-live-draft-chart"; preview.lifetime = .keepAlways; add(preview)
        try Self.select(app.buttons["layout-cancel"])
        try Self.select(app.buttons["dashboard-edit-done"])
        app.terminate()
        app.launchArguments = ["--release-capabilities"]
        app.launch()
        XCTAssertTrue(hosts.firstMatch.waitForExistence(timeout: 30))
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["dashboard-arrange-open"])
        XCTAssertEqual(cards.allElementsBoundByIndex.map(\.identifier), originalIDs)
        try Self.select(app.buttons["layout-grid-options"])
        XCTAssertEqual(app.buttons["layout-screen-paging"].value as? String, originalPaging)
        try Self.select(app.buttons["layout-appearance"])
        XCTAssertEqual(Set(selectedAppearance.allElementsBoundByIndex.map(\.identifier)), originalAppearance)
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["layout-grid-close"])
        try Self.select(app.buttons["layout-cancel"])
        try Self.select(app.buttons["dashboard-edit-done"])
        print("CURRENT_DRAFT_ACCEPTANCE appearance=true pagingDraft=true areaChart=true cancelRelaunchPreservesBoard=true")
    }

    /// Opt-in passive hardware soak. No input, configuration writes or credentials.
    @MainActor func testPhysicalFifteenMinuteViewSoak() throws {
        guard ProcessInfo.processInfo.environment["MIRADITA_PHYSICAL_SOAK"] == "1" else {
            throw XCTSkip("Explicit serialized physical soak only")
        }
        continueAfterFailure = false
        executionTimeAllowance = 1_080
        let app = XCUIApplication()
        app.activate()
        let hosts = app.descendants(matching: .any).matching(NSPredicate(format:
            "identifier BEGINSWITH 'host-' AND NOT identifier BEGINSWITH 'host-fixture-'"))
        XCTAssertTrue(hosts.firstMatch.waitForExistence(timeout: 30))
        // The same element may appear at multiple accessibility levels; retain unique IDs.
        let ids = Array(Set(hosts.allElementsBoundByIndex.map(\.identifier))).sorted()
        XCTAssertEqual(ids.count, 2)
        let cards = ids.map { app.descendants(matching: .any).matching(identifier: $0).firstMatch }
        let frames = cards.map(\.frame)
        func sample(_ card: XCUIElement) -> String {
            let label = card.label
            guard let range = label.range(of: #"Sample: [0-9:]+\s*[AP]M"#, options: .regularExpression) else { return "" }
            return String(label[range])
        }
        var previous = cards.map(sample)
        XCTAssertTrue(previous.allSatisfy { !$0.isEmpty }, "Expected sample timestamps in English host labels")
        var advances = [0, 0]
        var largestShift: CGFloat = 0
        var capturedShift = false
        func diagnosticCapture(_ name: String) {
            guard ProcessInfo.processInfo.environment["MIRADITA_SAFE_UI_CAPTURE"] == "1" else { return }
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = name; image.lifetime = .keepAlways; add(image)
        }
        let options = XCTMeasureOptions()
        options.iterationCount = 1
        var invocation = 0
        measure(metrics: [XCTMemoryMetric(application: app)], options: options) {
            invocation += 1
            // XCTest discards its first invocation; do not perform a second soak.
            guard invocation > 1 else { return }
            let started = ProcessInfo.processInfo.systemUptime
            var observations = 0
            while ProcessInfo.processInfo.systemUptime - started < 900 {
                Thread.sleep(forTimeInterval: 5)
                XCTAssertEqual(app.state, .runningForeground)
                XCTAssertFalse(app.buttons["dashboard-settings-open"].exists)
                XCTAssertFalse(app.staticTexts["session-error"].exists)
                for index in cards.indices {
                    let card = cards[index]
                    XCTAssertTrue(card.exists)
                    let stale = card.label.contains("STALE")
                    let frame = card.frame
                    let shift = max(abs(frame.minY - frames[index].minY), abs(frame.minX - frames[index].minX), abs(frame.width - frames[index].width), abs(frame.height - frames[index].height))
                    largestShift = max(largestShift, shift)
                    if (shift > 1 && !capturedShift) || stale {
                        let interrupted = app.staticTexts["Showing last known values — connection interrupted"].exists
                        print("SOAK_EVENT elapsedSeconds=\(Int(ProcessInfo.processInfo.systemUptime - started)) hostIndex=\(index) stale=\(stale) interruptedNotice=\(interrupted) baseline=\(frames[index]) current=\(frame) appFrame=\(app.frame)")
                        diagnosticCapture(stale ? "soak-first-stale" : "soak-first-geometry-change")
                        capturedShift = true
                    }
                    XCTAssertFalse(stale)
                    let current = sample(card)
                    XCTAssertFalse(current.isEmpty)
                    if current != previous[index] { advances[index] += 1; previous[index] = current }
                }
                observations += 1
                if observations % 10 == 0 {
                    print("SOAK_PROGRESS elapsedSeconds=\(Int(ProcessInfo.processInfo.systemUptime - started)) observations=\(observations) sampleChanges=\(advances) maxGeometryShift=\(largestShift)")
                }
            }
            XCTAssertLessThanOrEqual(largestShift, 1)
            XCTAssertTrue(advances.allSatisfy { $0 >= 10 }, "Each live host should advance repeatedly during fifteen minutes")
            print("SOAK_COMPLETE seconds=\(Int(ProcessInfo.processInfo.systemUptime - started)) observations=\(observations) sampleChanges=\(advances) maxGeometryShift=\(largestShift)")
        }
        if ProcessInfo.processInfo.environment["MIRADITA_SAFE_UI_CAPTURE"] == "1" {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "physical-fifteen-minute-final-view"; image.lifetime = .keepAlways; add(image)
        }
    }

    /// Explicit physical copy acceptance. Only a newly created layout may be deleted.
    @MainActor func testPhysicalDisposableLayoutCopyAndRestore() throws {
        guard ProcessInfo.processInfo.environment["MIRADITA_CANDIDATE_RESTORE_ONLY"] == "1" else {
            throw XCTSkip("Authorized disposable-copy physical acceptance only")
        }
        let app = XCUIApplication()
        app.activate()
        func require(_ condition: Bool, _ message: String) throws {
            guard condition else { throw NSError(domain: "PhysicalLayoutCopy", code: 1,
                userInfo: [NSLocalizedDescriptionKey: message]) }
        }
        func openLayouts() throws {
            try Self.openSettings(app)
            try Self.select(app.buttons["settings-layouts"])
        }
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-layout-select-'"))
        func ids() -> Set<String> { Set(rows.allElementsBoundByIndex.map(\.identifier)) }
        func leaveLayouts() throws {
            XCUIRemote.shared.press(.menu)
            try Self.closeSettingsAndView(app)
        }
        try openLayouts()
        try require(rows.firstMatch.waitForExistence(timeout: 10), "Saved layouts must be visible")
        let initialIDs = ids()
        let original = rows.matching(NSPredicate(format: "value == 'Active'")).firstMatch
        try require(original.exists, "Original active selection must be known before any write")
        let originalIdentifier = original.identifier
        let originalID = String(originalIdentifier.dropFirst("saved-layout-select-".count))
        var createdIdentifier: String?
        var insideLayouts = true
        func restoreAndRemoveCopy() throws {
            if !insideLayouts { try openLayouts(); insideLayouts = true }
            try Self.select(app.buttons[originalIdentifier])
            try require(app.buttons[originalIdentifier].value as? String == "Active", "Original selection must be restored before deletion")
            if let createdIdentifier, !initialIDs.contains(createdIdentifier), app.buttons[createdIdentifier].exists {
                let createdID = String(createdIdentifier.dropFirst("saved-layout-select-".count))
                try Self.select(app.buttons["saved-layout-delete-" + createdID])
                let confirm = app.buttons.matching(NSPredicate(format:
                    "label BEGINSWITH 'Delete ' AND NOT identifier BEGINSWITH 'saved-layout-' ")).firstMatch
                try Self.select(confirm)
                try require(app.buttons[createdIdentifier].wait(for: \.exists, toEqual: false, timeout: 5), "Only the disposable copy must be removed")
            }
            try require(ids() == initialIDs, "Original saved-layout collection must remain intact")
            try leaveLayouts(); insideLayouts = false
        }
        do {
            try Self.select(app.buttons["saved-layout-duplicate-" + originalID])
            try Self.select(app.buttons["saved-layout-name-save"])
            try require(app.buttons["saved-layout-name-save"].wait(for: \.exists, toEqual: false, timeout: 5), "Copy save must finish")
            let afterSaveIDs = ids()
            let additions = afterSaveIDs.subtracting(initialIDs)
            try require(initialIDs.isSubset(of: afterSaveIDs), "Initial layouts must remain visible before cleanup can be armed")
            try require(additions.count == 1, "Exactly one disposable layout must be created")
            let candidate = try XCTUnwrap(additions.first)
            try require(app.buttons[candidate].value as? String == "Active", "New copy must be selected before cleanup can be armed")
            // Only validated, newly active identity is eligible for deletion.
            createdIdentifier = candidate
            try leaveLayouts(); insideLayouts = false
            app.terminate(); app.launch()
            try openLayouts(); insideLayouts = true
            try require(app.buttons[createdIdentifier!].value as? String == "Active", "Copy selection must survive relaunch")
            try restoreAndRemoveCopy()
            app.terminate(); app.launch()
            try openLayouts(); insideLayouts = true
            try require(app.buttons[originalIdentifier].value as? String == "Active", "Original selection must survive relaunch")
            try require(ids() == initialIDs, "Disposable deletion must persist without changing original layouts")
            try leaveLayouts(); insideLayouts = false
            print("PHYSICAL_LAYOUT_COPY duplicate=true copyRelaunch=true originalRestored=true exactCopyDeleted=true originalRelaunch=true")
        } catch {
            // No reset or broad deletion fallback; unknown UI/state is an explicit blocker.
            do { try restoreAndRemoveCopy() }
            catch { print("PHYSICAL_LAYOUT_COPY cleanupBlocked=true"); throw error }
            if createdIdentifier == nil { print("PHYSICAL_LAYOUT_COPY cleanupBlocked=true unprovenCandidateNotDeleted=true") }
            throw error
        }
    }

    @MainActor func testReleaseCandidateRestoredSessionAndRemoteFlow() throws {
        guard ProcessInfo.processInfo.environment["MIRADITA_CANDIDATE_RESTORE_ONLY"] == "1" else {
            throw XCTSkip("Explicit restored-session acceptance only; no credential intake or configuration writes")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        let predicate = NSPredicate(format: "identifier BEGINSWITH 'host-' AND NOT identifier BEGINSWITH 'host-fixture-'")
        func capture(_ name: String) {
            guard ProcessInfo.processInfo.environment["MIRADITA_SAFE_UI_CAPTURE"] == "1" else { return }
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        }
        app.launch()
        let visibleHosts = app.descendants(matching: .any).matching(predicate)
        XCTAssertTrue(visibleHosts.firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["session-error"].exists)
        XCTAssertFalse(app.buttons["dashboard-settings-open"].exists)
        capture("candidate-physical-neutral-view")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5))
        let hosts = app.buttons.matching(predicate)
        XCTAssertEqual(hosts.count, 2)
        capture("candidate-physical-edit")
        for index in 0..<2 {
            let host = hosts.element(boundBy: index)
            try Self.select(host)
            XCTAssertTrue(app.staticTexts["BESZEL HISTORY"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts["CPU & memory • Latest 60 samples"].exists)
            if index == 0 { capture("candidate-physical-host-detail") }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(host.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        }
        try Self.select(app.buttons["dashboard-settings-open"])
        XCTAssertTrue(app.buttons["settings-close"].waitForExistence(timeout: 5))
        capture("candidate-physical-settings")
        let refresh = app.buttons["settings-refresh"]
        try Self.select(refresh)
        for _ in 0..<2 {
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Ready"), object: refresh)], timeout: 20), .completed)
            let completed = app.staticTexts["settings-host-refresh-completed"]
            XCTAssertTrue(completed.exists)
            let previous = completed.value as? String ?? ""
            try Self.select(refresh)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", previous), object: completed)], timeout: 20), .completed)
        }
        try Self.closeSettingsAndView(app)
        let baseline = visibleHosts.firstMatch.frame
        var largestShift: CGFloat = 0
        for _ in 0..<35 {
            Thread.sleep(forTimeInterval: 1)
            largestShift = max(largestShift, abs(visibleHosts.firstMatch.frame.minY - baseline.minY))
            XCTAssertFalse(app.buttons["dashboard-settings-open"].exists)
        }
        XCTAssertLessThanOrEqual(largestShift, 1)
        print("CANDIDATE_ACCEPTANCE realHosts=2 historyPerHost=60 refreshes=3 pollSeconds=35 maxVerticalShift=\(largestShift)")
        XCUIRemote.shared.press(.home); app.activate()
        XCTAssertTrue(visibleHosts.firstMatch.waitForExistence(timeout: 15))
        app.terminate(); app.launch()
        XCTAssertTrue(visibleHosts.firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["session-error"].exists)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["dashboard-settings-open"].waitForExistence(timeout: 5))
        XCTAssertTrue(hosts.firstMatch.waitForExistence(timeout: 10))
        capture("candidate-physical-relaunch-edit")
        XCTAssertEqual(hosts.count, 2)
        try Self.select(app.buttons["dashboard-edit-done"])
        capture("candidate-physical-restored-view")
    }

    /// Dedicated simulator saves; hardware uses only draft cancel with the restored session.
    @MainActor func testInPlaceEditorCandidate() throws {
        #if targetEnvironment(simulator) && DEBUG
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else { throw XCTSkip("Disposable simulator only") }
        #else
        guard ProcessInfo.processInfo.environment["MIRADITA_CANDIDATE_RESTORE_ONLY"] == "1" else { throw XCTSkip("Restored-session physical opt-in only") }
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        #if targetEnvironment(simulator) && DEBUG
        app.launchArguments = ["--release-capabilities", "--dashboard-json", #"{"version":1,"title":"Editor acceptance","columns":2,"cards":[{"id":"host","type":"hosts","binding":{"source":"beszel","hostId":"fixture-0"}},{"id":"chart","type":"hostChart","title":"CPU history","size":"large","binding":{"source":"beszel","hostId":"fixture-0"},"chart":{"seriesID":"cpu","style":"line"}}]}"#, "--deployment-json", #"{"version":1,"sources":[]}"#]
        #endif
        app.launch()
        let visibleHost = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'host-' ")).firstMatch
        XCTAssertTrue(visibleHost.waitForExistence(timeout: 30))
        func capture(_ name: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
        capture("inplace-before-view")
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["dashboard-arrange-open"])
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'layout-card-'"))
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        let first = cards.firstMatch
        let id = first.identifier
        let originalHeight = first.frame.height
        let originalIDs = cards.allElementsBoundByIndex.map(\.identifier)
        try Self.select(first)
        try Self.select(app.buttons.matching(identifier: "Move").firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Moving"), object: app.buttons[id])], timeout: 5), .completed)
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThanOrEqual(app.buttons[id].frame.minY, app.frame.minY)
        XCTAssertLessThanOrEqual(app.buttons[id].frame.maxY, app.frame.maxY)
        #if targetEnvironment(simulator) && DEBUG
        XCTAssertGreaterThan(app.buttons[id].frame.midY, app.buttons["layout-card-chart"].frame.midY, "Down must move the host after the known chart neighbor")
        #endif
        capture("inplace-moving")
        XCTAssertTrue(Self.isFocused(app.buttons[id]))
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Editable widget"), object: app.buttons[id])], timeout: 5), .completed)
        try Self.select(app.buttons[id])
        try Self.select(app.buttons.matching(identifier: "Move").firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Moving"), object: app.buttons[id])], timeout: 5), .completed)
        #if targetEnvironment(simulator) && DEBUG
        let droppedIDs = cards.allElementsBoundByIndex.map(\.identifier)
        #endif
        XCUIRemote.shared.press(.up)
        #if targetEnvironment(simulator) && DEBUG
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(app.buttons[id].frame.midY, app.buttons["layout-card-chart"].frame.midY)
        #endif
        XCUIRemote.shared.press(.menu)
        #if targetEnvironment(simulator) && DEBUG
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(cards.allElementsBoundByIndex.map(\.identifier), droppedIDs)
        XCTAssertGreaterThan(app.buttons[id].frame.midY, app.buttons["layout-card-chart"].frame.midY)
        #endif
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Editable widget"), object: app.buttons[id])], timeout: 5), .completed)
        try Self.select(app.buttons[id])
        try Self.select(app.buttons.matching(identifier: "Small").firstMatch)
        XCTAssertTrue(app.buttons.matching(identifier: "Small").firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let smallHeight = app.buttons[id].frame.height
        capture("inplace-resized-small")
        try Self.select(app.buttons[id])
        try Self.select(app.buttons.matching(identifier: "Large").firstMatch)
        XCTAssertTrue(app.buttons.matching(identifier: "Large").firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
        Self.focusControl(app.buttons[id])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThan(app.buttons[id].frame.height, smallHeight)
        let bounds = app.buttons[id].frame
        XCTAssertGreaterThanOrEqual(bounds.minY, app.frame.minY)
        XCTAssertLessThanOrEqual(bounds.maxY, app.frame.maxY)
        capture("inplace-resized-large")
        #if targetEnvironment(simulator) && DEBUG
        let chart = app.buttons["layout-card-chart"]
        Self.focusControl(chart)
        XCTAssertTrue(Self.isFocused(chart))
        XCTAssertGreaterThanOrEqual(chart.frame.minY, app.frame.minY)
        XCTAssertLessThanOrEqual(chart.frame.maxY, app.frame.maxY)
        capture("inplace-large-chart")
        #else
        let beforeChartIDs = Set(cards.allElementsBoundByIndex.map(\.identifier))
        try Self.select(app.buttons["layout-grid-options"])
        try Self.select(app.buttons["layout-add-chart"])
        try Self.select(app.buttons["chart-save"])
        XCTAssertTrue(app.buttons["chart-save"].wait(for: \.exists, toEqual: false, timeout: 5))
        let added = cards.allElementsBoundByIndex.filter { !beforeChartIDs.contains($0.identifier) }
        XCTAssertEqual(added.count, 1)
        let chart = try XCTUnwrap(added.first)
        try Self.select(chart)
        try Self.select(app.buttons.matching(identifier: "Large").firstMatch)
        XCTAssertTrue(app.buttons.matching(identifier: "Large").firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
        Self.focusControl(chart)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThanOrEqual(chart.frame.minY, app.frame.minY)
        XCTAssertLessThanOrEqual(chart.frame.maxY, app.frame.maxY)
        capture("inplace-live-large-chart")
        #endif
        try Self.select(app.buttons["layout-cancel"])
        XCTAssertTrue(app.buttons["dashboard-edit-done"].waitForExistence(timeout: 5))
        try Self.select(app.buttons["dashboard-edit-done"])
        app.terminate()
        #if targetEnvironment(simulator) && DEBUG
        app.launchArguments = ["--release-capabilities"]
        #endif
        app.launch()
        XCTAssertTrue(visibleHost.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["dashboard-edit-done"].exists)
        capture("inplace-cancel-relaunch")
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["dashboard-arrange-open"])
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(cards.allElementsBoundByIndex.map(\.identifier), originalIDs)
        XCTAssertEqual(app.buttons[id].frame.height, originalHeight, accuracy: 3)
        try Self.select(app.buttons["layout-cancel"])
        try Self.select(app.buttons["dashboard-edit-done"])
        print("INPLACE_ACCEPTANCE drop=true cancelMove=true resizeSmallLarge=true originalOrderAndSizeRestored=true relaunch=true savedPersonalBoard=false")
    }

    @MainActor func testDensityScreenFitMatrix() throws {
        #if targetEnvironment(simulator) && DEBUG
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else { throw XCTSkip("Disposable simulator only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let families = [("statistics", "demo-queue"), ("list", "demo-workers"), ("health", "demo-health"), ("gauges", "demo-capacity"), ("timeSeries", "demo-series"), ("metrics", "demo-server"), ("unsupported", "missing")]
        for density in ["compact", "standard", "comfortable"] {
            var cards: [[String: Any]] = []
            for size in ["small", "medium", "large"] {
                for (family, source) in families {
                    cards.append(["id": "\(family)-\(size)", "type": family, "title": "\(family.capitalized) · Long home laboratory display name", "size": size, "capability": "healthyDemo", "binding": ["source": "demo:showcase:" + source]])
                }
            }
            for size in ["small", "medium", "large"] {
                for style in ["line", "area", "bar"] {
                    cards.append(["id": "chart-\(style)-\(size)", "type": "hostChart", "title": "CPU history · " + style, "size": size, "binding": ["source": "beszel", "hostId": "fixture-0"], "chart": ["seriesID": "cpu", "style": style]])
                }
            }
            let board: [String: Any] = ["version": 1, "title": "Density acceptance", "columns": 4, "visualDensity": density, "screenPaging": true, "cards": cards, "sections": [["id": "mixed", "title": "Mixed home laboratory · Screen fit", "cardIDs": cards.compactMap { $0["id"] as? String }]]]
            let json = String(decoding: try JSONSerialization.data(withJSONObject: board), as: UTF8.self)
            app.launchArguments = ["--release-capabilities", "--dashboard-json", json, "--deployment-json", #"{"version":1,"sources":[]}"#]
            app.launch()
            let initial = XCTAttachment(screenshot: app.screenshot()); initial.name = "density-\(density)-initial"; initial.lifetime = .keepAlways; add(initial)
            let indicator = app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch
            XCTAssertTrue(indicator.waitForExistence(timeout: 15))
            let pieces = (indicator.value as? String ?? "").components(separatedBy: " / ")
            let count = try XCTUnwrap(Int(pieces.last ?? ""))
            XCTAssertGreaterThan(count, 1)
            for page in 1...count {
                XCTAssertEqual(indicator.value as? String, "\(page) / \(count)")
                let attachment = XCTAttachment(screenshot: app.screenshot())
                attachment.name = "density-\(density)-page-\(page)"; attachment.lifetime = .keepAlways; add(attachment)
                // Passive View exposes one focusable surface, not each layout container.
                // Retained screenshots provide the separate visual bounds/overlap evidence.
                if page < count { XCUIRemote.shared.press(.right); Thread.sleep(forTimeInterval: 0.5) }
            }
            app.terminate()
        }
        #else
        throw XCTSkip("Isolated synthetic matrix only")
        #endif
    }

    @MainActor func testNamedLayoutAppearancePagingAndRelaunch() throws {
        #if targetEnvironment(simulator) && DEBUG
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else { throw XCTSkip("Disposable simulator only") }
        #else
        guard ProcessInfo.processInfo.environment["MIRADITA_CANDIDATE_RESTORE_ONLY"] == "1" else { throw XCTSkip("Authorized disposable layout on physical device only") }
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--release-capabilities", "--screenshot-appearance", "light"]
        app.launch()
        try Self.openSettings(app)
        try Self.select(app.buttons["settings-layouts"])
        let selections = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-layout-select-'"))
        XCTAssertTrue(selections.firstMatch.waitForExistence(timeout: 10))
        let original = selections.matching(NSPredicate(format: "value == 'Active'")).firstMatch
        XCTAssertTrue(original.exists)
        let originalID = String(original.identifier.dropFirst("saved-layout-select-".count))
        try Self.select(app.buttons["saved-layout-duplicate-" + originalID])
        try Self.select(app.buttons["saved-layout-name-save"])
        XCTAssertTrue(app.buttons["saved-layout-name-save"].wait(for: \.exists, toEqual: false, timeout: 5))
        let active = selections.matching(NSPredicate(format: "value == 'Active'")).firstMatch
        XCTAssertNotEqual(active.identifier, "saved-layout-select-" + originalID)
        let copiedID = String(active.identifier.dropFirst("saved-layout-select-".count))
        print("DISPOSABLE_LAYOUT original=\(originalID) created=\(copiedID)")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "named-layouts-copy"; shot.lifetime = .keepAlways; add(shot)
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["settings-layout"])
        try Self.select(app.buttons["layout-grid-options"])
        try Self.select(app.buttons["layout-add-chart"])
        try Self.select(app.buttons["chart-size"])
        try Self.select(app.buttons.matching(identifier: "Large square").firstMatch)
        try Self.select(app.buttons["chart-save"])
        XCTAssertTrue(app.buttons["chart-save"].wait(for: \.exists, toEqual: false, timeout: 5))
        try Self.select(app.buttons["layout-grid-options"])
        try Self.select(app.buttons["layout-columns-3"])
        try Self.select(app.buttons["layout-grid-options"])
        if app.buttons["layout-screen-paging"].value as? String != "On" {
            try Self.select(app.buttons["layout-screen-paging"])
        }
        XCTAssertEqual(app.buttons["layout-screen-paging"].value as? String, "On")
        try Self.select(app.buttons["layout-visual-density-compact"])
        try Self.select(app.buttons["layout-grid-options"])
        try Self.select(app.buttons["layout-appearance"])
        try Self.select(app.buttons["appearance-background-midnight"])
        try Self.select(app.buttons["appearance-accent-purple"])
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["layout-grid-close"])
        try Self.select(app.buttons["layout-save"])
        app.terminate(); app.launch()
        let page = app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        let firstPage = page.value as? String
        let pageCount = try XCTUnwrap(Int((firstPage ?? "").components(separatedBy: " / ").last ?? ""))
        XCTAssertGreaterThan(pageCount, 1)
        XCUIRemote.shared.press(.right)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", firstPage ?? ""), object: page)], timeout: 5), .completed)
        let paged = XCTAttachment(screenshot: app.screenshot()); paged.name = "appearance-paged-layout"; paged.lifetime = .keepAlways; add(paged)
        XCUIRemote.shared.press(.left)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", firstPage ?? ""), object: page)], timeout: 5), .completed)
        try Self.openSettings(app)
        try Self.select(app.buttons["settings-layouts"])
        XCTAssertEqual(app.buttons["saved-layout-select-" + copiedID].value as? String, "Active")
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["settings-layout"])
        XCTAssertEqual(app.buttons["layout-grid-options"].value as? String, "3 columns")
        try Self.select(app.buttons["layout-grid-options"])
        XCTAssertEqual(app.buttons["layout-visual-density-compact"].value as? String, "Selected")
        XCTAssertEqual(app.buttons["layout-screen-paging"].value as? String, "On")
        try Self.select(app.buttons["layout-appearance"])
        XCTAssertEqual(app.buttons["appearance-background-midnight"].value as? String, "Selected")
        XCTAssertEqual(app.buttons["appearance-accent-purple"].value as? String, "Selected")
        try Self.select(app.buttons["appearance-reset"])
        XCTAssertEqual(app.buttons["appearance-background-system"].value as? String, "Selected")
        XCTAssertEqual(app.buttons["appearance-accent-system"].value as? String, "Selected")
        XCUIRemote.shared.press(.menu)
        XCTAssertEqual(app.buttons["layout-visual-density-standard"].value as? String, "Selected")
        XCTAssertEqual(app.buttons["layout-screen-paging"].value as? String, "On")
        try Self.select(app.buttons["layout-grid-close"])
        try Self.select(app.buttons["layout-cancel"])
        try Self.select(app.buttons["settings-layout"])
        try Self.select(app.buttons["layout-grid-options"])
        try Self.select(app.buttons["layout-appearance"])
        XCTAssertEqual(app.buttons["appearance-background-midnight"].value as? String, "Selected")
        XCTAssertEqual(app.buttons["appearance-accent-purple"].value as? String, "Selected")
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["layout-grid-close"])
        try Self.select(app.buttons["layout-cancel"])
        try Self.select(app.buttons["settings-layouts"])
        try Self.select(app.buttons["saved-layout-select-" + originalID])
        XCTAssertEqual(app.buttons["saved-layout-select-" + originalID].value as? String, "Active")
        try Self.select(app.buttons["saved-layout-delete-" + copiedID])
        let delete = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete ' AND NOT identifier BEGINSWITH 'saved-layout-' ")).firstMatch
        try Self.select(delete)
        XCTAssertTrue(app.buttons["saved-layout-select-" + copiedID].wait(for: \.exists, toEqual: false, timeout: 5))
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["settings-close"])
        if app.buttons["dashboard-edit-done"].exists { try Self.select(app.buttons["dashboard-edit-done"]) }
        print("NAMED_LAYOUT_UI duplicate=true appearancePersisted=true resetDraft=true pagingRemote=true relaunch=true switchOriginal=true disposableRemoved=true")
    }

    @MainActor func testAppearanceViewportAndRemoteReturn() throws {
        #if targetEnvironment(simulator) && DEBUG
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else { throw XCTSkip("Disposable simulator only") }
        #else
        guard ProcessInfo.processInfo.environment["MIRADITA_CANDIDATE_RESTORE_ONLY"] == "1" else { throw XCTSkip("Authorized restored session only") }
        #endif
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["dashboard-arrange-open"])
        try Self.select(app.buttons["layout-grid-options"])
        try Self.select(app.buttons["layout-appearance"])
        let title = app.staticTexts["appearance-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        func capture(_ name: String, focused: XCUIElement) {
            XCTAssertTrue(Self.isFocused(focused))
            XCTAssertGreaterThanOrEqual(focused.frame.minY, title.frame.maxY)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        let top = app.buttons["appearance-background-system"]
        Self.focusControl(top)
        capture("appearance-top-focused", focused: top)
        let bottom = app.buttons["appearance-reset"]
        Self.focusControl(bottom)
        capture("appearance-scrolled-reset-focused", focused: bottom)
        Self.focusControl(app.buttons["appearance-accent-teal"])
        capture("appearance-accent-focused", focused: app.buttons["appearance-accent-teal"])
        Self.focusControl(top)
        capture("appearance-return-top", focused: top)
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["layout-grid-close"])
        try Self.select(app.buttons["layout-cancel"])
        try Self.select(app.buttons["dashboard-edit-done"])
        XCTAssertTrue(app.buttons["dashboard-edit-done"].wait(for: \.exists, toEqual: false, timeout: 5))
    }

    @MainActor func testPhysicalCompactHostSummaryDraft() throws {
        guard ProcessInfo.processInfo.environment["MIRADITA_CANDIDATE_RESTORE_ONLY"] == "1" else { throw XCTSkip("Authorized restored-session draft only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let host = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'host-'" )).firstMatch
        XCTAssertTrue(host.waitForExistence(timeout: 30))
        XCUIRemote.shared.press(.menu)
        try Self.select(app.buttons["dashboard-arrange-open"])
        let computers = app.buttons["layout-card-computers"]
        XCTAssertTrue(computers.waitForExistence(timeout: 5))
        try Self.select(computers)
        try Self.select(app.buttons.matching(identifier: "Small").firstMatch)
        XCTAssertTrue(app.buttons.matching(identifier: "Small").firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
        Self.focusControl(computers)
        let small = XCTAttachment(screenshot: app.screenshot()); small.name = "physical-small-host-summary"; small.lifetime = .keepAlways; add(small)
        try Self.select(computers)
        try Self.select(app.buttons.matching(identifier: "More details").firstMatch)
        XCTAssertTrue(app.buttons.matching(identifier: "More details").firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
        Self.focusControl(computers)
        let detailed = XCTAttachment(screenshot: app.screenshot()); detailed.name = "physical-small-host-more-details"; detailed.lifetime = .keepAlways; add(detailed)
        try Self.select(app.buttons["layout-cancel"])
        try Self.select(app.buttons["dashboard-edit-done"])
    }

    @MainActor func testCaptureInstalledViewEditSettings() throws {
        guard ProcessInfo.processInfo.environment["MIRADITA_SAFE_UI_CAPTURE"] == "1" else {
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
        guard environment["MIRADITA_REAL_ACCEPTANCE"] == "1" else {
            throw XCTSkip("Requires explicit paired-device acceptance setup and disabled attachments")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch() // Preserve all personal preferences and source configuration.
        let restoreOnly = environment["MIRADITA_REAL_RESTORE_ONLY"] == "1"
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
        if environment["MIRADITA_SETTINGS_ROUTES_CHECK"] == "1" {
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
        if environment["MIRADITA_REAL_REFRESH_CHECK"] == "1" {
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
        if environment["MIRADITA_REAL_FORGET"] == "1" {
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
    static func isFocused(_ target: XCUIElement) -> Bool {
        guard target.exists else { return false }
        if target.hasFocus { return true }
        if target.elementType == .button {
            // Native tvOS confirmation dialogs expose a button container around
            // the actual focused button. Select still goes through XCUIRemote.
            let focusedChildren = target.descendants(matching: .button).matching(NSPredicate(format: "hasFocus == true"))
            if focusedChildren.count == 1 { return true }
        }
        guard let rows = listRows(containing: target) else { return false }
        return rows.count == 1 && rows.firstMatch.hasFocus
    }

    /// A native List or Form focuses the row, not the button, field or toggle inside it.
    @MainActor
    private static func listRows(containing target: XCUIElement) -> XCUIElementQuery? {
        let type = target.elementType
        guard [.button, .textField, .secureTextField, .switch].contains(type) else { return nil }
        let identity = [target.identifier, target.label, target.placeholderValue ?? ""].first { !$0.isEmpty }
        guard let identity else { return nil }
        return XCUIApplication().cells.containing(type, identifier: identity)
    }

    /// Reaches a toolbar item the way a viewer does: up out of the content, then along the bar.
    /// Does nothing for a control outside the navigation bar.
    @MainActor
    static func focusNavigationBarControl(_ target: XCUIElement) {
        guard target.exists, target.elementType == .button, !target.identifier.isEmpty else { return }
        let buttons = XCUIApplication().navigationBars.buttons
        guard buttons[target.identifier].firstMatch.exists else { return }
        for _ in 0..<24 {
            if isFocused(target) { return }
            let focused = buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            guard focused.exists else { XCUIRemote.shared.press(.up); continue }
            let distance = target.frame.midX - focused.frame.midX
            guard abs(distance) > 1 else { return }
            XCUIRemote.shared.press(distance < 0 ? .left : .right)
        }
    }

    /// Lazy List and Form rows leave the hierarchy offscreen; move focus down until one exists.
    @MainActor
    private static func scrollDownToExist(_ target: XCUIElement) {
        for _ in 0..<12 where !target.exists { XCUIRemote.shared.press(.down) }
    }

    @MainActor
    static func focusControl(_ target: XCUIElement) {
        if isFocused(target) { return }
        focusNavigationBarControl(target)
        if isFocused(target) { return }
        // Native List rows can be far apart after editing a long board. Follow
        // their actual vertical position instead of alternating fixed sweeps.
        let app = XCUIApplication()
        for _ in 0..<80 {
            if isFocused(target) { return }
            guard target.exists else { break }
            guard let rows = listRows(containing: target), rows.count == 1 else { break }
            let focusedRow = app.cells.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            let focusedButton = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            let focused = focusedRow.exists ? focusedRow : focusedButton
            guard focused.exists else { break }
            let current = focused.frame, destination = rows.firstMatch.frame
            guard current.height > 0, destination.height > 0,
                  abs(current.midY - destination.midY) > 1 else { break }
            XCUIRemote.shared.press(destination.midY < current.midY ? .up : .down)
        }
        if target.identifier.hasPrefix("chart-") || target.identifier.hasPrefix("layout-card-") {
            // Navigate the mixed-size grid by its real geometry. A vertical sweep
            // can skip a small card beside a taller card without a focus defect.
            for _ in 0..<20 {
                if isFocused(target) { return }
                let focused = XCUIApplication().buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
                guard focused.exists, target.exists else { break }
                let current = focused.frame, destination = target.frame
                let verticalOverlap = min(current.maxY, destination.maxY) - max(current.minY, destination.minY)
                let direction: XCUIRemote.Button
                if verticalOverlap > min(current.height, destination.height) * 0.25 && abs(current.midX - destination.midX) > 1 {
                    direction = destination.midX < current.midX ? .left : .right
                } else {
                    direction = destination.midY < current.midY ? .up : .down
                }
                XCUIRemote.shared.press(direction)
            }
        }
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
    static func openSettings(_ app: XCUIApplication) throws {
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
    static func select(_ target: XCUIElement) throws {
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

    /// Passive View exposes host cards as plain elements; only Edit makes them buttons.
    @MainActor
    private static func host(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "host-" + id).firstMatch
    }

    @MainActor
    private static func forgetFixtureIfPresent(_ app: XCUIApplication) throws {
        guard host("sessionfixture1", in: app).exists else { return }
        try openSettings(app)
        try confirmForget(app)
        try closeSettingsAndView(app)
        XCTAssertTrue(host("fixture-0", in: app).waitForExistence(timeout: 10), "Synthetic Keychain session cleanup must complete")
    }
}
