import XCTest

/// Requires a disposable DEBUG simulator and local fixture server.
/// Imports a synthetic board; never run against a simulator containing personal configuration.
final class SourceFieldsUITests: XCTestCase {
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
