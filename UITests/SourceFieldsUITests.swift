import XCTest

/// Requires a disposable DEBUG simulator and local fixture server.
/// Imports a synthetic board; never run against a simulator containing personal configuration.
final class SourceFieldsUITests: XCTestCase {
    @MainActor func testConfiguredSourceIDsNeverSelectBuiltInFixtures() async throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        guard environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1",
              let origin = environment["SOURCE_FIELDS_FIXTURE_ORIGIN"],
              let parts = URLComponents(string: origin), parts.scheme == "http", parts.host == "127.0.0.1",
              parts.port != nil, parts.path.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil else { throw XCTSkip("Requires opted-in disposable simulator and loopback fixture") }
        let ids = ["demo:showcase:demo-queue", "homarr:queue", "beszel"]
        let cards = ids.enumerated().map { index, id in
            ["id": "identity-\(index)", "type": "statistics", "title": "Configured queue \(index)", "binding": ["source": id]] as [String: Any]
        }
        let board = try JSONSerialization.data(withJSONObject: ["version": 1, "title": "Source identity acceptance", "columns": 3, "cards": cards])
        let app = XCUIApplication()
        func seed(_ route: String) throws {
            let sources = ids.map { ["id": $0, "title": "Configured HTTP queue", "presentation": "statistics",
                "endpoint": origin + route, "staleAfter": 180, "provenance": "live",
                "fields": [["key": "observed", "label": "Observed", "kind": "count", "unit": "jobs", "detail": ""]]] as [String: Any] }
            let deployment = try JSONSerialization.data(withJSONObject: ["version": 1, "sources": sources])
            app.launchArguments = baseArguments + ["--deployment-json", String(decoding: deployment, as: UTF8.self), "--dashboard-json", String(decoding: board, as: UTF8.self)]
            app.launch()
        }
        try seed("/source-identity")
        for index in ids.indices {
            let card = app.descendants(matching: .any).matching(identifier: "widget-identity-\(index)").firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 15))
            let observed = NSPredicate(format: "label MATCHES %@", "(?s).*Observed[^0-9]*731[^0-9]*jobs.*")
            let loaded = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: observed, object: card)], timeout: 15)
            XCTAssertEqual(loaded, .completed)
            XCTAssertFalse(card.label.contains("DEMO DATA"), "A configured live source never inherits fixture provenance")
            XCTAssertFalse(card.label.contains("Completed"), "Showcase values must not replace the HTTP response")
            XCTAssertTrue(card.label.contains("Sample time unavailable"), "A source without a timestamp must retain its unknown freshness")
            XCTAssertFalse(card.label.contains("No sample"), "Unknown measurement time must not misrepresent valid reported values as absent")
        }
        let healthy = XCTAttachment(screenshot: app.screenshot()); healthy.name = "Configured source identity HTTP values"; healthy.lifetime = .keepAlways; add(healthy)
        XCUIRemote.shared.press(.menu)
        try SessionPersistenceUITests.select(app.buttons["widget-identity-0"])
        let detail = app.descendants(matching: .any).matching(identifier: "widget-detail-identity-0").firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Sample time unavailable"].waitForExistence(timeout: 5), "Details retain unknown source time without claiming the sample is absent")
        XCTAssertFalse(app.staticTexts["No sample available"].exists)
        let unknownTime = XCTAttachment(screenshot: app.screenshot()); unknownTime.name = "Reported values with unknown source time"; unknownTime.lifetime = .keepAlways; add(unknownTime)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(detail.wait(for: \.exists, toEqual: false, timeout: 5))
        try SessionPersistenceUITests.openSettings(app)
        try select(app, "settings-layout")
        try select(app, "layout-card-identity-0")
        try select(app, "Edit card")
        try select(app, "card-editor-fields")
        XCTAssertTrue(app.buttons["card-fields-value-observed"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["card-fields-value-completed"].exists, "The layout editor catalog must use the configured snapshot")
        try select(app, "card-fields-cancel")
        try select(app, "card-editor-cancel")
        app.terminate()
        try seed("/source-identity/unauthorized")
        for index in ids.indices {
            let card = app.descendants(matching: .any).matching(identifier: "widget-identity-\(index)").firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 15))
            let failure = NSPredicate(format: "label CONTAINS %@", "Source authorization required")
            let rejected = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: failure, object: card)], timeout: 15)
            XCTAssertEqual(rejected, .completed)
            XCTAssertFalse(card.label.contains("Completed"))
            XCTAssertFalse(card.label.contains("DEMO DATA"))
        }
        let failed = XCTAttachment(screenshot: app.screenshot()); failed.name = "Configured source identity HTTP authorization failure"; failed.lifetime = .keepAlways; add(failed)
        #else
        throw XCTSkip("Source identity acceptance requires a disposable DEBUG simulator")
        #endif
    }
    @MainActor func testNestedDiscoveryCancelSaveAndRelaunch() async throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        guard environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1",
              let origin = environment["SOURCE_FIELDS_FIXTURE_ORIGIN"],
              let parts = URLComponents(string: origin), parts.scheme == "http",
              parts.host == "127.0.0.1", parts.port != nil,
              parts.user == nil, parts.password == nil, parts.query == nil,
              parts.fragment == nil, parts.path.isEmpty else {
            throw XCTSkip("Requires explicit disposable simulator opt-in and loopback source-fields fixture")
        }
        let app = XCUIApplication()
        let source: [String: Any] = ["id": "field-lab", "title": "Synthetic inventory",
            "presentation": "statistics", "endpoint": origin + "/summary", "staleAfter": 180,
            "provenance": "fixture", "fields": [["key": "pending", "label": "Pending",
                "kind": "count", "unit": "jobs", "detail": ""]]]
        let deployment = try JSONSerialization.data(withJSONObject: ["version": 1, "sources": [source]])
        app.launchArguments = baseArguments + ["--deployment-json", String(decoding: deployment, as: UTF8.self),
            "--dashboard-json", #"{"version":1,"title":"Field acceptance","columns":1,"cards":[{"id":"field-card","type":"statistics","title":"Synthetic inventory","binding":{"source":"field-lab"}}]}"#]
        app.launch()
        try await assertCard(app, containsAvailable: false)
        // Seed once, then exercise ordinary persisted state. Fixture import
        // arguments must not overwrite edits if SwiftUI reconstructs the root.
        app.terminate(); app.launchArguments = baseArguments; app.launch()
        try await assertCard(app, containsAvailable: false)

        // The HTTP production client has fetched the payload, but only Pending was configured.
        try openFields(app)
        try select(app, "source-fields-open-field-lab")
        try discoverAvailable(app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Field added to this draft")).firstMatch.waitForExistence(timeout: 5))
        try select(app, "source-fields-cancel")
        try select(app, "source-fields-open-field-lab")
        XCTAssertFalse(app.staticTexts["available"].exists, "Canceled source draft must not add the field")
        try discoverAvailable(app)
        try select(app, "source-fields-save")
        XCTAssertTrue(app.buttons["source-fields-open-field-lab"].waitForExistence(timeout: 5))

        // Relaunch WITHOUT fixture import arguments proves the normal stores persist the edit.
        app.terminate()
        app.launchArguments = baseArguments
        app.launch()
        try await assertCard(app, containsAvailable: true)

        // Explicitly remove the discovered field on this card, leaving its source intact.
        try openFields(app)
        try select(app, "card-fields-open-field-card")
        try select(app, "card-fields-all")
        let availableRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "card-fields-value-", "available"))
        let available = availableRows.firstMatch
        XCTAssertTrue(available.waitForExistence(timeout: 5))
        XCTAssertEqual(availableRows.count, 1, "The discovered field has one saved identity, independent of its display label")
        try select(app, available.identifier)
        try select(app, "Remove from selection")
        try select(app, "card-fields-save")
        app.terminate(); app.launchArguments = baseArguments; app.launch()
        try await assertCard(app, containsAvailable: false)

        // Nil fieldKeys restores all configured source fields, including the discovered path.
        try openFields(app)
        try select(app, "card-fields-open-field-card")
        try select(app, "card-fields-all")
        try select(app, "card-fields-save")
        app.terminate(); app.launchArguments = baseArguments; app.launch()
        try await assertCard(app, containsAvailable: true)
        #else
        throw XCTSkip("Source-field transport UI acceptance runs only on a disposable DEBUG simulator")
        #endif
    }


    /// Synthetic HTTP import preview; cancel must leave the persisted board intact.
    @MainActor func testHomepageImportReportCancelAndSavedEvidenceSurviveRelaunch() async throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        guard environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1",
              let origin = environment["SOURCE_FIELDS_FIXTURE_ORIGIN"],
              let parts = URLComponents(string: origin), parts.scheme == "http",
              parts.host == "127.0.0.1", parts.port != nil, parts.path.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil else {
            throw XCTSkip("Requires explicit disposable DEBUG simulator and local fixture")
        }
        let source: [String: Any] = ["id": "field-lab", "title": "Synthetic inventory",
            "presentation": "statistics", "endpoint": origin + "/summary", "staleAfter": 180,
            "provenance": "fixture", "homepage": ["group": "Work", "service": "Queue", "index": 0],
            "fields": [["key": "pending", "label": "Pending", "kind": "count", "unit": "jobs", "detail": ""]]]
        let deployment = try JSONSerialization.data(withJSONObject: ["version": 1,
            "boardURL": origin + "/board", "sources": [source]])
        let app = XCUIApplication()
        app.launchArguments = baseArguments + ["--deployment-json", String(decoding: deployment, as: UTF8.self),
            "--dashboard-json", #"{"version":1,"title":"Import acceptance unchanged","columns":1,"cards":[{"id":"field-card","type":"statistics","binding":{"source":"field-lab"}}]}"#]
        app.launch()
        try await assertCard(app, containsAvailable: false)
        // Seed once, then exercise ordinary persisted state. Fixture import
        // arguments must not overwrite edits if SwiftUI reconstructs the root.
        app.terminate(); app.launchArguments = baseArguments; app.launch()
        try await assertCard(app, containsAvailable: false)
        XCUIRemote.shared.press(.menu)
        try select(app, "dashboard-settings-open")
        try select(app, "settings-advanced")
        let savedTitle = app.staticTexts["configuration-saved-title"]
        XCTAssertTrue(savedTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(savedTitle.label.contains("Import acceptance unchanged"))
        try select(app, "configuration-homepage")
        let candidate = app.staticTexts["configuration-preview-title"]
        XCTAssertTrue(candidate.waitForExistence(timeout: 15), "Production HTTP board fetch must produce the preview")
        XCTAssertTrue(candidate.label.contains("Home"))
        try select(app, "configuration-import-coverage")
        XCTAssertTrue(app.buttons["import-original-board"].waitForExistence(timeout: 5))
        try select(app, "import-original-board")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "source-data-detail").firstMatch.waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        try select(app, "import-report-close")
        XCTAssertTrue(candidate.waitForExistence(timeout: 5), "Closing inspection must preserve the candidate")
        XCTAssertTrue(app.buttons["configuration-use-preview"].exists)
        try select(app, "configuration-cancel-preview")
        XCTAssertFalse(candidate.exists)
        XCTAssertTrue(savedTitle.label.contains("Import acceptance unchanged"))
        app.terminate()
        app.launchArguments = baseArguments // No reimport: verify persisted original state.
        app.launch()
        try await assertCard(app, containsAvailable: false)
        XCUIRemote.shared.press(.menu)
        try select(app, "dashboard-settings-open")
        try select(app, "settings-advanced")
        XCTAssertTrue(savedTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(savedTitle.label.contains("Import acceptance unchanged"))

        // Apply only in this disposable layout, then verify the saved source evidence
        // through native Settings after a normal process relaunch.
        try select(app, "configuration-homepage")
        XCTAssertTrue(candidate.waitForExistence(timeout: 15))
        try select(app, "configuration-use-preview")
        // Explicitly rebind this native card; the source snapshot ID never replaces its native ID.
        let choice = app.descendants(matching: .any).matching(identifier: "import-card-choice-field-lab").firstMatch
        try SessionPersistenceUITests.select(choice)
        try SessionPersistenceUITests.select(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Keep existing: field-card")).firstMatch)
        try select(app, "import-ownership-apply")
        XCTAssertTrue(app.buttons["configuration-saved-import"].waitForExistence(timeout: 5))
        app.terminate(); app.launchArguments = baseArguments; app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-field-card").firstMatch.waitForExistence(timeout: 15))
        XCUIRemote.shared.press(.menu)
        try select(app, "dashboard-settings-open")
        try select(app, "settings-advanced")
        try select(app, "configuration-saved-import")
        try select(app, "import-original-board")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "source-data-detail").firstMatch.waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        try select(app, "import-report-close")
        XCTAssertTrue(app.buttons["configuration-saved-import"].waitForExistence(timeout: 5))
        #else
        throw XCTSkip("Synthetic board-preview test requires a disposable DEBUG simulator")
        #endif
    }

    @MainActor func testCaptureSavedImportEvidence() throws {
        #if targetEnvironment(simulator) && DEBUG
        guard ProcessInfo.processInfo.environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1" else {
            throw XCTSkip("Requires the previously seeded disposable synthetic simulator")
        }
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = baseArguments + ["--screenshot-appearance", "dark"]; app.launch()
        XCUIRemote.shared.press(.menu)
        try select(app, "dashboard-settings-open")
        try select(app, "settings-advanced")
        XCTAssertTrue(app.buttons["configuration-saved-import"].waitForExistence(timeout: 5))
        let setup = XCTAttachment(screenshot: app.screenshot()); setup.name = "Synthetic saved import Settings"; setup.lifetime = .keepAlways; add(setup)
        try select(app, "configuration-saved-import")
        XCTAssertTrue(app.buttons["import-original-board"].waitForExistence(timeout: 5))
        let report = XCTAttachment(screenshot: app.screenshot()); report.name = "Synthetic saved import coverage"; report.lifetime = .keepAlways; add(report)
        try select(app, "import-original-board")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "source-data-detail").firstMatch.waitForExistence(timeout: 5))
        let document = XCTAttachment(screenshot: app.screenshot()); document.name = "Synthetic saved source document"; document.lifetime = .keepAlways; add(document)
        #else
        throw XCTSkip("Synthetic import captures require a disposable DEBUG simulator")
        #endif
    }

    private var baseArguments: [String] {
        ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }
    @MainActor private func assertCard(_ app: XCUIApplication, containsAvailable: Bool) async throws {
        let card = app.descendants(matching: .any).matching(identifier: "widget-field-card").firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        let pending = NSPredicate(format: "label MATCHES %@", "(?s).*Pending[^0-9]*12[^0-9]*jobs.*")
        let loaded = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: pending, object: card)], timeout: 15)
        XCTAssertEqual(loaded, .completed)
        let nested = NSPredicate(format: "label MATCHES %@", "(?s).*available[^0-9]*37([^0-9].*|$)")
        if containsAvailable {
            let result = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: nested, object: card)], timeout: 10)
            XCTAssertEqual(result, .completed, "Saved nested path must render its actual HTTP value")
        } else {
            XCTAssertFalse(nested.evaluate(with: card), "Unselected available=37 statistic must not appear on the card")
        }
    }
    @MainActor private func openFields(_ app: XCUIApplication) throws {
        XCUIRemote.shared.press(.menu) // Native Menu enters Edit directly.
        try select(app, "dashboard-settings-open")
        try select(app, "settings-fields")
    }
    @MainActor private func discoverAvailable(_ app: XCUIApplication) throws {
        try select(app, "source-fields-add")
        // Fixture object order is deliberate: pending, inventory, workers, provenance.
        try select(app, "source-field-item-1")
        try select(app, "source-field-item-0")
        XCTAssertTrue(app.staticTexts["available"].waitForExistence(timeout: 5))
        try select(app, "source-field-select")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Field added to this draft")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["available"].exists, "Selected field must remain in the draft before Save")
    }
    /// Many long-named sources, unreachable and rejected ones included, stay inside the screen.
    @MainActor func testHomepageSourcesScreensWithManyLongSources() throws {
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
        func json(_ object: [String: Any]) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self) }
        let app = XCUIApplication()
        app.launchArguments = ["--deployment-json", try json(["version": 1, "sources": sources]),
                               "--dashboard-json", try json(["version": 1, "title": "Sources", "columns": 3, "cards": cards])]
        app.launch()
        // View mode hides the bar, so wait for a card; openSettings brings the bar back.
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-card-0").firstMatch.waitForExistence(timeout: 20))
        sleep(4)
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        capture("home")
        // Menu leaves View mode. The tvOS bar can drop the button's identifier, so match its title too.
        let settings = app.buttons.matching(NSPredicate(format: "identifier == 'dashboard-settings-open' OR label == 'Settings'")).firstMatch
        if !settings.exists {
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(settings.waitForExistence(timeout: 10))
        }
        try SessionPersistenceUITests.select(settings)
        try select(app, "settings-sources")
        XCTAssertTrue(app.buttons["deployment-source-credentials"].waitForExistence(timeout: 5))
        capture("sources")
        for index in titles.indices {
            let row = app.descendants(matching: .any).matching(identifier: "saved-source-source-\(index)").firstMatch
            if row.exists { XCTAssertLessThanOrEqual(row.frame.maxX, app.frame.maxX) }
        }
    }
    @MainActor private func select(_ app: XCUIApplication, _ identifier: String) throws {
        let target = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5), "Missing control: \(identifier)")
        func focused() -> Bool {
            guard target.exists else { return false }
            if target.hasFocus { return true }
            // A native List may focus its row instead of the child control.
            let rows = app.cells.containing(.any, identifier: identifier)
            return rows.count == 1 && rows.firstMatch.hasFocus
        }
        for direction in [XCUIRemote.Button.up, .right, .left, .down, .up] {
            if focused() { break }
            for _ in 0..<(direction == .down ? 40 : 8) {
                if focused() { break }
                XCUIRemote.shared.press(direction)
            }
        }
        guard focused() else {
            XCTFail("Remote could not focus requested control: \(identifier)")
            throw NSError(domain: "SourceFieldsRemoteFocus", code: 1)
        }
        XCUIRemote.shared.press(.select)
    }
}
