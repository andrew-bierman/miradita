import XCTest

/// Synthetic configuration on an explicitly disposable simulator. Remote Select is never replaced with taps.
final class DashboardCustomizationUITests: XCTestCase {
    @MainActor func testHealthyKitchenSinkPagesDetailsAndTypedFieldChoices() throws {
        #if DEBUG && targetEnvironment(simulator)
        _ = try fixtureOrigin()
        continueAfterFailure = false
        let app = XCUIApplication()
        // These are existing supported DemoShowcase bindings, not a test-only provider or a live API claim.
        let groups: [(String, String, [(String, String, String)])] = [
            ("computers", "Computers", [("demo-server", "Home server", "metrics"), ("demo-workstation", "Studio workstation", "metrics")]),
            ("work", "Work & automation", [("demo-queue", "Job queue", "statistics"), ("demo-workers", "Workers", "list"), ("demo-activity", "Agent activity", "list"), ("demo-series", "Queue throughput", "timeSeries")]),
            ("services", "Services & capacity", [("demo-health", "Service health", "health"), ("demo-capacity", "Server capacity", "gauges"), ("demo-network", "Server traffic", "timeSeries")]),
            ("library", "Library & media", [("demo-books", "Audiobook library", "statistics"), ("demo-media", "Media playback", "statistics"), ("demo-downloads", "Library transfers", "list")])
        ]
        var cards: [[String: Any]] = groups.flatMap { group in group.2.map { id, title, family in
            ["id": "kitchen-" + id, "title": title, "type": family, "size": "small", "density": "compact",
             "binding": ["source": "demo:showcase:" + id], "capability": "healthyDemo"]
        } }
        cards.append(["id": "kitchen-unsupported", "title": "Unsupported fallback example", "type": "future-provider",
                      "size": "small", "binding": ["source": "fixture:unsupported"],
                      "notice": "Intentional unsupported example; this card preserves its saved configuration."])
        var sections: [[String: Any]] = groups.map { group in
            ["id": group.0, "title": group.1, "cardIDs": group.2.map { "kitchen-" + $0.0 }]
        }
        sections.append(["id": "fallback", "title": "Separate unsupported example", "cardIDs": ["kitchen-unsupported"]])
        let board = try JSONSerialization.data(withJSONObject: ["version": 1, "title": "Kitchen Sink · Synthetic examples",
            "columns": 3, "screenPaging": true, "cards": cards, "sections": sections])
        app.launchArguments = arguments("light") + ["--dashboard-json", String(decoding: board, as: UTF8.self),
            "--deployment-json", #"{"version":1,"sources":[]}"#]
        app.launch()
        var inspected = Set<String>()
        for (index, group) in groups.enumerated() {
            for (id, title, _) in group.2 {
                let card = kitchenPageCard(app, title: title)
                XCTAssertTrue(card.waitForExistence(timeout: 15))
                XCTAssertTrue(card.label.contains(title))
                XCTAssertTrue(card.label.contains("DEMO DATA"), "Healthy cards contain the loaded synthetic sample")
                XCTAssertFalse(card.label.contains("Source unavailable"), "Healthy examples must use loaded values")
                XCTAssertFalse(card.label.contains("No native provider"))
                inspected.insert(id)
            }
            try assertCalmView(app)
            try settledCapture(app, anchor: app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch,
                               name: "kitchen-healthy-light-\(index)-\(group.0)", requiresFocus: false)
            XCUIRemote.shared.press(.right)
        }
        XCTAssertEqual(inspected.count, 12)
        XCTAssertEqual(Set(groups.flatMap { $0.2.map { $0.2 } }).count, 6)
        let fallback = kitchenPageCard(app, title: "Unsupported fallback example")
        XCTAssertTrue(fallback.waitForExistence(timeout: 5))
        XCTAssertTrue(fallback.label.contains("Unsupported widget"))
        try settledCapture(app, anchor: app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch,
                           name: "kitchen-separate-unsupported-example", requiresFocus: false)
        XCUIRemote.shared.press(.menu)
        try SessionPersistenceUITests.select(fallback)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-detail-kitchen-unsupported").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Intentional unsupported example")).firstMatch.waitForExistence(timeout: 5))
        try settledCapture(app, anchor: app.buttons["widget-detail-back"], name: "kitchen-unsupported-details-light")
        try select(app, "widget-detail-back")
        try select(app, "dashboard-edit-done")
        relaunch(app, appearance: "dark")
        let server = kitchenPageCard(app, title: "Home server")
        XCTAssertTrue(server.waitForExistence(timeout: 15))
        try assertCalmView(app)
        try settledCapture(app, anchor: app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch,
                           name: "kitchen-healthy-dark-computers", requiresFocus: false)
        XCUIRemote.shared.press(.menu)
        try SessionPersistenceUITests.select(server)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-detail-kitchen-demo-server").firstMatch.waitForExistence(timeout: 5))
        try settledCapture(app, anchor: app.buttons["widget-detail-back"], name: "kitchen-computer-details-dark")
        try select(app, "widget-detail-back")
        try select(app, "dashboard-edit-done")
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        let health = kitchenPageCard(app, title: "Service health")
        XCTAssertTrue(health.waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        try SessionPersistenceUITests.select(health)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-detail-kitchen-demo-health").firstMatch.waitForExistence(timeout: 5))
        try settledCapture(app, anchor: app.buttons["widget-detail-back"], name: "kitchen-operational-health-details-dark")
        try select(app, "widget-detail-back")
        try openLayout(app)
        let expectedNativeIDs = groups.flatMap { $0.2.map { "kitchen-" + $0.0 } } + ["kitchen-unsupported"]
        XCTAssertEqual(layoutCards(app).count, 13)
        for id in expectedNativeIDs {
            XCTAssertTrue(app.buttons["layout-card-" + id].waitForExistence(timeout: 5), "Every saved healthy/fallback native identity is retained")
        }
        for (id, key, label) in [("demo-queue", "pending", "Pending"), ("demo-workers", "worker-a", "Indexer"),
                                  ("demo-health", "gateway", "Gateway"), ("demo-capacity", "disk", "Storage used"),
                                  ("demo-network", "download", "Server download")] {
            try select(app, "layout-card-kitchen-" + id)
            try SessionPersistenceUITests.select(app.buttons["Edit card"].firstMatch)
            try select(app, "card-editor-fields")
            let value = app.buttons["card-fields-value-" + key]
            XCTAssertTrue(value.waitForExistence(timeout: 5))
            XCTAssertTrue(value.label.contains(label), "Native choices use the actual typed value identity and source label")
            try settledCapture(app, anchor: value, name: "kitchen-typed-fields-" + id)
            try select(app, "card-fields-cancel")
            try select(app, "card-editor-cancel")
        }
        try select(app, "layout-cancel")
        try select(app, "settings-close")
        try select(app, "dashboard-edit-done")
        try assertCalmView(app)
        #else
        throw XCTSkip("Native customization requires an explicitly disposable DEBUG tvOS simulator")
        #endif
    }

    @MainActor func testNormalSettingsMetricGroupToggleSurvivesViewAndRelaunch() throws {
        #if DEBUG && targetEnvironment(simulator)
        _ = try fixtureOrigin()
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = arguments("dark") + ["--dashboard-json",
            #"{"version":1,"title":"Metric controls acceptance","columns":2,"cards":[{"id":"metric-host","type":"hosts","binding":{"source":"beszel","hostId":"fixture-0"}}]}"#,
            "--deployment-json", #"{"version":1,"sources":[]}"#]
        app.launch()
        let host = app.descendants(matching: .any).matching(identifier: "host-fixture-0").firstMatch
        XCTAssertTrue(host.waitForExistence(timeout: 15))
        try SessionPersistenceUITests.openSettings(app)
        try select(app, "settings-metrics")
        let toggle = app.switches["metric-visibility-metric-host-cpu"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let original = toggle.value as? String
        try focusFormControl(toggle, app: app)
        XCUIRemote.shared.press(.select)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            toggle.exists && (toggle.value as? String) != original
        }, object: nil)], timeout: 5), .completed)
        let saved = toggle.value as? String
        try settledCapture(app, anchor: toggle, name: "customization-normal-metric-controls-dark", requiresFocus: false)
        try select(app, "metric-visibility-close")
        try select(app, "settings-close")
        try select(app, "dashboard-edit-done")
        try assertCalmView(app)
        relaunch(app, appearance: "dark")
        XCTAssertTrue(host.waitForExistence(timeout: 15))
        try SessionPersistenceUITests.openSettings(app)
        try select(app, "settings-metrics")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, saved, "The ordinary Settings route persists the selected metric group")
        try select(app, "metric-visibility-close")
        #else
        throw XCTSkip("Native customization requires an explicitly disposable DEBUG tvOS simulator")
        #endif
    }

    @MainActor func testStandaloneFieldLabelsInheritCancelSaveResetAndRelaunch() throws {
        #if DEBUG && targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        try seed(app, origin: fixtureOrigin(), appearance: "dark")
        try openFields(app)
        let inherited = app.switches["card-fields-all"].value as? String
        try select(app, "card-fields-value-pending")
        try select(app, "card-field-edit-label")
        try replace("Canceled value", field: app.textFields["card-field-label"], app: app)
        try select(app, "card-field-label-cancel")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["card-fields-value-pending"].label.contains("Pending"))
        try editPendingLabel("Waiting jobs", app: app)
        XCTAssertEqual(app.switches["card-fields-all"].value as? String, inherited, "A label edit retains inherited selection")
        XCTAssertTrue(app.buttons["card-fields-value-pending"].label.contains("Waiting jobs"))
        try settledCapture(app, anchor: app.buttons["card-fields-save"], name: "customization-standalone-inherited-label-dark")
        try select(app, "card-fields-save")
        relaunch(app, appearance: "dark")
        try expectValue("Waiting jobs", app: app)
        try openFields(app)
        try select(app, "card-fields-value-pending")
        try select(app, "card-field-edit-label")
        try select(app, "card-field-label-reset")
        XCUIRemote.shared.press(.menu)
        try select(app, "card-fields-save")
        relaunch(app, appearance: "dark")
        try expectValue("Pending", app: app)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "widget-native-queue").firstMatch.label.contains("Waiting jobs"))
        #else
        throw XCTSkip("Native customization requires an explicitly disposable DEBUG tvOS simulator")
        #endif
    }

    @MainActor func testNestedFieldsSectionsAndBoardTitleStayInParentTransaction() throws {
        #if DEBUG && targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        try seed(app, origin: fixtureOrigin(), appearance: "light")
        // Adopt the existing card through normal review, then exercise native edits against that source baseline.
        try SessionPersistenceUITests.openSettings(app)
        try select(app, "settings-advanced")
        try previewImport(app)
        try choose(app, identifier: "import-card-choice-field-lab", option: "Keep existing: Original queue")
        XCTAssertTrue(app.buttons["import-ownership-apply"].isEnabled)
        try select(app, "import-ownership-apply")
        XCTAssertTrue(app.buttons["configuration-saved-import"].waitForExistence(timeout: 5))
        relaunch(app, appearance: "light")
        try openLayout(app)
        try openNestedFields(app)
        try editPendingLabel("Discarded nested value", app: app)
        try select(app, "card-fields-save")
        try select(app, "card-editor-cancel")
        try select(app, "layout-cancel")
        relaunch(app, appearance: "light")
        try expectValue("Pending", app: app)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "widget-native-queue").firstMatch.label.contains("Discarded nested value"))
        try openLayout(app)
        try openNestedFields(app)
        try editPendingLabel("Layout waiting", app: app)
        try select(app, "card-fields-save")
        try select(app, "card-editor-save")
        try select(app, "layout-grid-options")
        try select(app, "layout-title-open")
        try replace("Everyday display", field: app.textFields["layout-title"], app: app)
        try settledCapture(app, anchor: app.buttons["layout-title-save"], name: "customization-dashboard-title-form-light")
        try select(app, "layout-title-save")
        try select(app, "layout-sections-open")
        try select(app, "sections-add")
        try replace("Monitoring", field: app.textFields["section-title"], app: app)
        try settledCapture(app, anchor: app.buttons["section-save"], name: "customization-add-section-form-light")
        try select(app, "section-save")
        let section = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'section-open-' AND identifier != 'section-open-work'")).firstMatch
        XCTAssertTrue(section.waitForExistence(timeout: 5))
        let destinationID = String(section.identifier.dropFirst("section-open-".count))
        try select(app, "section-open-" + destinationID)
        try select(app, "section-earlier")
        try settledCapture(app, anchor: app.buttons["section-save"], name: "customization-edit-section-form-light")
        try select(app, "section-save")
        try select(app, "section-open-work")
        try replace("Monitoring", field: app.textFields["section-title"], app: app)
        try select(app, "section-save")
        XCTAssertTrue(app.buttons["section-open-work"].label.contains("Monitoring • Original queue"))
        XCTAssertTrue(app.buttons["section-open-" + destinationID].label.contains("Monitoring • Empty section"))
        XCUIRemote.shared.press(.menu)
        try select(app, "layout-grid-close")
        try select(app, "layout-card-native-queue")
        try SessionPersistenceUITests.select(app.buttons["Edit card"].firstMatch)
        try expectSelection(app, identifier: "card-editor-section", option: "Monitoring • Original queue")
        try select(app, "card-editor-section")
        let currentSection = app.buttons.matching(NSPredicate(format: "label == %@", "Monitoring • Original queue")).firstMatch
        XCTAssertTrue(currentSection.waitForExistence(timeout: 5))
        try SessionPersistenceUITests.select(currentSection)
        XCTAssertTrue(currentSection.exists && currentSection.isSelected, "Selecting the current native option retains that exact section")
        XCUIRemote.shared.press(.menu)
        try expectSelection(app, identifier: "card-editor-section", option: "Monitoring • Original queue")
        try select(app, "card-editor-cancel")
        try select(app, "layout-grid-options")
        try select(app, "layout-sections-open")
        try select(app, "section-open-work")
        XCTAssertFalse(app.buttons["section-remove"].isEnabled, "Populated section removal requires a chosen destination")
        try choose(app, identifier: "section-remove-destination", option: "Monitoring • Empty section")
        try select(app, "section-remove")
        try SessionPersistenceUITests.select(app.alerts.buttons["Cancel"].firstMatch)
        XCTAssertTrue(app.buttons["section-remove"].exists)
        try select(app, "section-remove")
        XCTAssertTrue(app.alerts.buttons["section-remove-confirm"].waitForExistence(timeout: 5))
        try SessionPersistenceUITests.select(app.alerts.buttons["Remove section, keep cards"].firstMatch)
        XCTAssertFalse(app.buttons["section-open-work"].exists)
        XCTAssertTrue(app.buttons["section-open-" + destinationID].label.contains("1 card"), "Every contained card survives section removal")
        XCUIRemote.shared.press(.menu)
        try select(app, "layout-grid-close")
        try settledCapture(app, anchor: app.buttons["layout-save"], name: "customization-sections-and-fields-light")
        try select(app, "layout-save")
        relaunch(app, appearance: "light")
        try expectValue("Layout waiting", app: app)
        XCTAssertTrue(app.staticTexts["Monitoring"].exists)
        try SessionPersistenceUITests.openSettings(app)
        try select(app, "settings-advanced")
        XCTAssertTrue(app.staticTexts["configuration-saved-title"].label.contains("Everyday display"))
        try previewImport(app)
        try choose(app, identifier: "import-ownership-mode", option: "Reimport, keep my changes")
        if !app.buttons["import-ownership-apply"].isEnabled {
            try choose(app, identifier: "import-section-choice-homepage-group-0", option: "Monitoring")
        }
        XCTAssertTrue(app.buttons["import-ownership-apply"].isEnabled)
        try settledCapture(app, anchor: app.buttons["import-ownership-apply"], name: "customization-reimport-preserves-native-choices")
        try select(app, "import-ownership-apply")
        XCTAssertTrue(app.staticTexts["configuration-saved-title"].label.contains("Everyday display"))
        relaunch(app, appearance: "light")
        try expectValue("Layout waiting", app: app)
        XCTAssertTrue(app.staticTexts["Monitoring"].exists)
        try settledCapture(app, anchor: app.staticTexts["Monitoring"], name: "customization-post-reimport-monitoring-light", requiresFocus: false)
        try SessionPersistenceUITests.openSettings(app)
        try select(app, "settings-advanced")
        XCTAssertTrue(app.staticTexts["configuration-saved-title"].label.contains("Everyday display"))
        XCUIRemote.shared.press(.menu)
        try select(app, "settings-layouts")
        XCTAssertTrue(app.staticTexts["Everyday"].exists, "Dashboard title changes do not rename the saved layout")
        XCUIRemote.shared.press(.menu)
        try select(app, "settings-metrics")
        XCTAssertTrue(app.buttons["metric-visibility-close"].waitForExistence(timeout: 5), "Common metric controls are reachable without Advanced")
        try select(app, "metric-visibility-close")
        #else
        throw XCTSkip("Native customization requires an explicitly disposable DEBUG tvOS simulator")
        #endif
    }
    @MainActor func testFirstCardFormAcceptsExplicitEmptySectionsAndCancelPreservesEmptyBoard() throws {
        #if DEBUG && targetEnvironment(simulator)
        let origin = try fixtureOrigin()
        continueAfterFailure = false
        let app = XCUIApplication()
        try seed(app, origin: origin, appearance: "light", empty: true)
        try openLayout(app)
        XCTAssertEqual(layoutCards(app).count, 0)
        try select(app, "layout-add-card")
        XCTAssertFalse(app.buttons["card-editor-section"].exists, "An empty section array has no destination to choose")
        try select(app, "card-editor-save")
        XCTAssertEqual(layoutCards(app).count, 1, "The real form passes no destination and accepts the first card")
        try select(app, "layout-cancel")
        relaunch(app, appearance: "light")
        try openLayout(app)
        XCTAssertEqual(layoutCards(app).count, 0, "Parent Cancel retains the valid empty saved board")
        try select(app, "layout-cancel")
        #else
        throw XCTSkip("Native customization requires an explicitly disposable DEBUG tvOS simulator")
        #endif
    }
    @MainActor func testCardFormsCancelDuplicateRemovalSaveAndRelaunch() throws {
        #if DEBUG && targetEnvironment(simulator)
        let origin = try fixtureOrigin()
        continueAfterFailure = false
        let app = XCUIApplication()
        try seed(app, origin: origin, appearance: "light")
        func waitForCardCount(_ expected: Int, diagnostic: String) {
            let cards = layoutCards(app)
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in cards.count == expected }, object: nil)
            let result = XCTWaiter.wait(for: [ready], timeout: 5)
            if result != .completed {
                let hierarchy = XCTAttachment(string: app.debugDescription)
                hierarchy.name = diagnostic + "-hierarchy-after-five-seconds"
                hierarchy.lifetime = .keepAlways
                add(hierarchy)
                let frame = XCTAttachment(screenshot: app.screenshot())
                frame.name = diagnostic + "-frame-after-five-seconds"
                frame.lifetime = .keepAlways
                add(frame)
            }
            XCTAssertEqual(result, .completed, "The exact expected card count must settle within five seconds")
        }
        try openLayout(app)
        try select(app, "layout-add-card")
        try expectSelection(app, identifier: "card-editor-source", option: "Primary queue")
        try select(app, "card-editor-cancel")
        XCTAssertEqual(layoutCards(app).count, 1, "Child Cancel never adds a card")
        try select(app, "layout-card-native-queue")
        try SessionPersistenceUITests.select(app.buttons["Edit card"].firstMatch)
        try replace("Canceled title", field: app.textFields["card-editor-title"], app: app)
        try select(app, "card-editor-cancel")
        XCTAssertTrue(app.buttons["layout-card-native-queue"].label.contains("Original queue"))
        try select(app, "layout-card-native-queue")
        try SessionPersistenceUITests.select(app.buttons["Duplicate card"].firstMatch)
        waitForCardCount(2, diagnostic: "customization-duplicate")
        XCTAssertEqual(layoutCards(app).count, 2)
        try select(app, "layout-cancel")
        relaunch(app, appearance: "light")
        try openLayout(app)
        XCTAssertEqual(layoutCards(app).count, 1, "Parent Cancel discards the complete duplicate transaction")
        try select(app, "layout-add-card")
        try choose(app, identifier: "card-editor-source", option: "Secondary queue")
        try replace("Added queue", field: app.textFields["card-editor-title"], app: app)
        try select(app, "card-editor-save")
        waitForCardCount(2, diagnostic: "customization-add")
        XCTAssertEqual(layoutCards(app).count, 2)
        let added = layoutCards(app).allElementsBoundByIndex.first { $0.identifier != "layout-card-native-queue" }
        let addedID = String(try XCTUnwrap(added).identifier.dropFirst("layout-card-".count))
        XCTAssertNotEqual(addedID, "native-queue")
        try select(app, "layout-card-native-queue")
        try SessionPersistenceUITests.select(app.buttons["Remove card"].firstMatch)
        try SessionPersistenceUITests.select(app.alerts.buttons["Cancel"].firstMatch)
        XCTAssertEqual(layoutCards(app).count, 2, "Destructive confirmation is reversible")
        try select(app, "layout-card-native-queue")
        try SessionPersistenceUITests.select(app.buttons["Remove card"].firstMatch)
        XCTAssertTrue(app.alerts.buttons["layout-remove-confirm"].waitForExistence(timeout: 5))
        try SessionPersistenceUITests.select(app.alerts.buttons["Remove from layout"].firstMatch)
        waitForCardCount(1, diagnostic: "customization-confirmed-remove")
        XCTAssertEqual(layoutCards(app).count, 1)
        try settledCapture(app, anchor: app.buttons["layout-save"], name: "customization-card-draft-light")
        try select(app, "layout-save")
        relaunch(app, appearance: "light")
        let saved = app.descendants(matching: .any).matching(identifier: "widget-" + addedID).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        XCTAssertTrue(saved.label.contains("Added queue"))
        XCTAssertTrue(saved.label.contains("12"), "Configured fixture values are loaded after ordinary relaunch")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "widget-native-queue").firstMatch.exists)
        try openLayout(app)
        try select(app, "layout-card-" + addedID)
        try SessionPersistenceUITests.select(app.buttons["Edit card"].firstMatch)
        try expectSelection(app, identifier: "card-editor-source", option: "Secondary queue")
        try select(app, "card-editor-cancel")
        try select(app, "layout-cancel")
        #else
        throw XCTSkip("Native customization requires an explicitly disposable DEBUG tvOS simulator")
        #endif
    }

    @MainActor private func fixtureOrigin() throws -> String {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1",
              let origin = environment["SOURCE_FIELDS_FIXTURE_ORIGIN"], let url = URLComponents(string: origin),
              url.scheme == "http", url.host == "127.0.0.1", url.port != nil, url.path.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil
        else { throw XCTSkip("Explicit disposable simulator and loopback source-field fixture required") }
        return origin
    }
    @MainActor private func seed(_ app: XCUIApplication, origin: String, appearance: String, empty: Bool = false) throws {
        let field: [String: Any] = ["key": "pending", "label": "Pending", "kind": "count", "unit": "jobs", "detail": ""]
        let sources: [[String: Any]] = [("field-lab", "Primary queue"), ("second-lab", "Secondary queue")].map { id, title in
            var source: [String: Any] = ["id": id, "title": title, "presentation": "statistics", "endpoint": origin + "/summary",
             "provenance": "fixture", "staleAfter": 180, "fields": [field]]
            if id == "field-lab" { source["homepage"] = ["group": "Work", "service": "Queue", "index": 0] }
            return source
        }
        let deployment = try JSONSerialization.data(withJSONObject: ["version": 1, "boardURL": origin + "/board", "sources": sources])
        let board = #"{"version":1,"title":"Customization acceptance","columns":2,"cards":[{"id":"native-queue","type":"statistics","title":"Original queue","size":"small","binding":{"source":"field-lab"}}],"sections":[{"id":"work","title":"Work","cardIDs":["native-queue"]}]}"#
        let selectedBoard = empty ? #"{"version":1,"title":"Empty acceptance","columns":2,"cards":[],"sections":[]}"# : board
        app.launchArguments = arguments(appearance) + ["--deployment-json", String(decoding: deployment, as: UTF8.self), "--dashboard-json", selectedBoard]
        app.launch()
        if !empty {
            let card = app.descendants(matching: .any).matching(identifier: "widget-native-queue").firstMatch
            let healthy = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in card.exists && card.label.contains("12") }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [healthy], timeout: 15), .completed)
        } else {
            let setup = app.buttons["dashboard-edit-open"]
            XCTAssertTrue(setup.waitForExistence(timeout: 15))
            XCTAssertTrue(setup.label.hasPrefix("Set up"), setup.label)
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch.exists)
        }
        relaunch(app, appearance: appearance)
    }
    @MainActor private func arguments(_ appearance: String) -> [String] {
        ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--screenshot-appearance", appearance]
    }
    @MainActor private func relaunch(_ app: XCUIApplication, appearance: String) {
        app.terminate(); app.launchArguments = arguments(appearance); app.launch()
    }
    @MainActor private func openLayout(_ app: XCUIApplication) throws {
        try SessionPersistenceUITests.openSettings(app)
        try select(app, "settings-layout")
        XCTAssertTrue(app.buttons["layout-save"].waitForExistence(timeout: 5))
    }
    @MainActor private func layoutCards(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'layout-card-'"))
    }
    @MainActor private func kitchenPageCard(_ app: XCUIApplication, title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@",
            "dashboard-screen-page", title + ",")).firstMatch
    }
    @MainActor private func select(_ app: XCUIApplication, _ identifier: String) throws {
        try SessionPersistenceUITests.select(app.buttons[identifier])
    }
    @MainActor private func choose(_ app: XCUIApplication, identifier: String, option: String) throws {
        try select(app, identifier)
        let button = app.buttons.matching(NSPredicate(format: "label == %@", option)).firstMatch
        if button.waitForExistence(timeout: 2) { try SessionPersistenceUITests.select(button) }
        else { try SessionPersistenceUITests.select(app.cells.matching(NSPredicate(format: "label == %@", option)).firstMatch) }
        try expectSelection(app, identifier: identifier, option: option)
    }
    @MainActor private func expectSelection(_ app: XCUIApplication, identifier: String, option: String) throws {
        let selected = app.buttons[identifier]
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", option, option), object: selected)], timeout: 5), .completed,
                       "The unique picker must expose its chosen value: \(option)")
    }
    @MainActor private func replace(_ text: String, field: XCUIElement, app: XCUIApplication) throws {
        try focusFormControl(field, app: app)
        let previous = field.value as? String ?? ""
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        if !["Title override", "Card label override", "Dashboard title", "Section title"].contains(previous) && !previous.isEmpty {
            app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        app.typeText(text); XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.keyboards.firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
        XCTAssertEqual(field.value as? String, text)
    }
    @MainActor private func openFields(_ app: XCUIApplication) throws {
        try SessionPersistenceUITests.openSettings(app)
        try select(app, "settings-fields")
        try select(app, "card-fields-open-native-queue")
        XCTAssertTrue(app.buttons["card-fields-value-pending"].waitForExistence(timeout: 5))
    }
    @MainActor private func openNestedFields(_ app: XCUIApplication) throws {
        try select(app, "layout-card-native-queue")
        try SessionPersistenceUITests.select(app.buttons["Edit card"].firstMatch)
        try select(app, "card-editor-fields")
        XCTAssertTrue(app.buttons["card-fields-value-pending"].waitForExistence(timeout: 5))
    }
    @MainActor private func editPendingLabel(_ value: String, app: XCUIApplication) throws {
        try select(app, "card-fields-value-pending")
        try select(app, "card-field-edit-label")
        try replace(value, field: app.textFields["card-field-label"], app: app)
        try select(app, "card-field-label-save")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["card-fields-save"].waitForExistence(timeout: 5))
    }
    @MainActor private func expectValue(_ label: String, app: XCUIApplication) throws {
        let card = app.descendants(matching: .any).matching(identifier: "widget-native-queue").firstMatch
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in card.exists && card.label.contains(label) && card.label.contains("12") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 15), .completed)
    }
    @MainActor private func previewImport(_ app: XCUIApplication) throws {
        try select(app, "configuration-homepage")
        XCTAssertTrue(app.staticTexts["configuration-preview-title"].waitForExistence(timeout: 15))
        try select(app, "configuration-use-preview")
        XCTAssertTrue(app.buttons["import-ownership-cancel"].waitForExistence(timeout: 5))
    }
    @MainActor private func focusFormControl(_ target: XCUIElement, app: XCUIApplication) throws {
        let rows = app.cells.containing(target.elementType, identifier: target.identifier)
        for _ in 0..<45 {
            if target.exists && (target.hasFocus || (rows.count == 1 && rows.firstMatch.hasFocus)) { return }
            let focused = app.cells.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            if focused.exists, target.exists {
                XCUIRemote.shared.press(target.frame.midY < focused.frame.midY ? .up : .down)
            } else { XCUIRemote.shared.press(.down) }
        }
        XCTFail("The native form control must receive focus before Select")
        throw NSError(domain: "CustomizationFormFocus", code: 1)
    }
    @MainActor private func assertCalmView(_ app: XCUIApplication) throws {
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch.waitForExistence(timeout: 5))
        for identifier in ["dashboard-settings-open", "dashboard-arrange-open", "dashboard-edit-done"] {
            XCTAssertFalse(app.buttons[identifier].exists, "Passive View has no administrative chrome")
        }
        for title in ["Refresh", "Disconnect", "Privacy policy"] { XCTAssertFalse(app.buttons[title].exists) }
    }
    @MainActor private func settledCapture(_ app: XCUIApplication, anchor: XCUIElement, name: String, requiresFocus: Bool = true) throws {
        if requiresFocus { SessionPersistenceUITests.focusControl(anchor) }
        var previous: CGRect?
        var stable = 0
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard anchor.exists, anchor.isHittable, !requiresFocus || SessionPersistenceUITests.isFocused(anchor) else { return false }
            let frame = anchor.frame; stable = frame == previous ? stable + 1 : 0; previous = frame
            return stable >= 3
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
