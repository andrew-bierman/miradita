import XCTest

/// Synthetic HTTP only. This test does not prove a real Homepage deployment or physical acceptance.
final class DashboardOwnershipUITests: XCTestCase {
    @MainActor func testDataOnlyReviewCancelExplicitAdditionAndRelaunch() throws {
        #if DEBUG && targetEnvironment(simulator)
        let environment = ProcessInfo.processInfo.environment
        guard environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1",
              let origin = environment["SOURCE_FIELDS_FIXTURE_ORIGIN"],
              let parts = URLComponents(string: origin), parts.scheme == "http", parts.host == "127.0.0.1", parts.port != nil,
              parts.path.isEmpty, parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw XCTSkip("Requires explicit disposable simulator and tools/test-source-fields-server.py loopback fixture") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let source: [String: Any] = ["id": "field-lab", "title": "Synthetic inventory", "presentation": "statistics",
            "endpoint": origin + "/summary", "staleAfter": 180, "provenance": "fixture",
            "homepage": ["group": "Work", "service": "Queue", "index": 0],
            "fields": [["key": "pending", "label": "Pending", "kind": "count", "unit": "jobs", "detail": ""]]]
        let deployment = try JSONSerialization.data(withJSONObject: ["version": 1, "boardURL": origin + "/board", "sources": [source]])
        let arguments = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--screenshot-appearance", "light"]
        app.launchArguments = arguments + ["--deployment-json", String(decoding: deployment, as: UTF8.self),
            "--dashboard-json", #"{"version":1,"title":"Ownership acceptance","columns":1,"cards":[{"id":"native-queue","type":"statistics","title":"My native queue","notice":"Synthetic configuration note retained in details","binding":{"source":"field-lab"}}]}"#]
        app.launch()
        XCTAssertTrue(card(app, id: "native-queue").waitForExistence(timeout: 15))
        app.terminate(); app.launchArguments = arguments; app.launch()
        let note = "Synthetic configuration note retained in details"
        let nativeCard = card(app, id: "native-queue")
        XCTAssertTrue(nativeCard.waitForExistence(timeout: 15))
        XCTAssertFalse(nativeCard.label.contains(note), "Passive View keeps configuration notes off the card face")
        capture("ownership-passive-view-no-configuration-note")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["widget-native-queue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["widget-native-queue"].label.contains(note), "Edit retains the complete saved note")
        try SessionPersistenceUITests.select(app.buttons["widget-native-queue"])
        XCTAssertTrue(app.staticTexts[note].waitForExistence(timeout: 5), "Details retain the note")
        capture("ownership-configuration-note-in-details")
        XCUIRemote.shared.press(.menu)
        try SessionPersistenceUITests.select(app.buttons["dashboard-edit-done"])
        XCTAssertFalse(card(app, id: "native-queue").label.contains(note))
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        let title = app.staticTexts["configuration-saved-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(title.label.contains("Ownership acceptance"))
        try preview(app)
        XCTAssertTrue(app.buttons["import-ownership-apply"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["import-ownership-counts"].label.contains("Source cards: 1 • Selected: 0 • Unselected: 1"))
        capture("ownership-data-only-unselected")
        try SessionPersistenceUITests.select(app.buttons["import-ownership-cancel"])
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(title.label.contains("Ownership acceptance"))
        XCTAssertFalse(app.buttons["configuration-saved-import"].exists, "Cancel saves no evidence or ownership")
        capture("ownership-cancelled")
        try preview(app)
        let choice = app.descendants(matching: .any).matching(identifier: "import-card-choice-field-lab").firstMatch
        try SessionPersistenceUITests.select(choice)
        let addition = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Add new card")).firstMatch
        try SessionPersistenceUITests.select(addition)
        let apply = app.buttons["import-ownership-apply"]
        XCTAssertTrue(apply.isEnabled)
        capture("ownership-explicit-addition")
        try SessionPersistenceUITests.select(apply)
        XCTAssertTrue(app.buttons["configuration-saved-import"].waitForExistence(timeout: 5))
        XCTAssertTrue(title.label.contains("Ownership acceptance"), "Data-only keeps the native board title")
        capture("ownership-applied")
        app.terminate(); app.launchArguments = arguments; app.launch()
        XCTAssertTrue(card(app, id: "native-queue").waitForExistence(timeout: 15))
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        XCTAssertTrue(app.staticTexts["configuration-saved-title"].label.contains("Ownership acceptance"))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "2 cards")).firstMatch.waitForExistence(timeout: 5), "One selected addition persists without duplicating or removing the native card")
        XCTAssertTrue(app.buttons["configuration-saved-import"].exists)
        capture("ownership-relaunch")
        #else
        throw XCTSkip("Ownership UI acceptance runs only on a disposable DEBUG simulator with Release capabilities")
        #endif
    }

    @MainActor func testSecondGenerationReimportConflictCancelOverridesAndRelaunch() async throws {
        #if DEBUG && targetEnvironment(simulator)
        let origin = try fixtureOrigin()
        try await generation("one", origin: origin)
        continueAfterFailure = false
        let app = XCUIApplication()
        var sources: [[String: Any]] = [("field-lab", "Queue"), ("archive-lab", "Archive"), ("addition-lab", "New arrival")].map { id, name in
            ["id": id, "title": name, "presentation": "statistics", "endpoint": origin + "/summary", "staleAfter": 180,
             "provenance": "fixture", "homepage": ["group": "Work", "service": name, "index": 0],
             "fields": [["key": "pending", "label": "Pending", "kind": "count", "unit": "jobs", "detail": ""]]]
        }
        for (id, group, index) in [("secondary-queue", "Work", 1), ("storage-queue", "Storage", 0)] {
            sources.append(["id": id, "title": "Queue", "presentation": "statistics", "endpoint": origin + "/summary", "staleAfter": 180,
                "provenance": "fixture", "homepage": ["group": group, "service": "Queue", "index": index],
                "fields": [["key": "pending", "label": "Pending", "kind": "count", "unit": "jobs", "detail": ""]]])
        }
        let deployment = try JSONSerialization.data(withJSONObject: ["version": 1, "boardURL": origin + "/ownership/board", "sources": sources])
        let arguments = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--screenshot-appearance", "dark"]
        app.launchArguments = arguments + ["--deployment-json", String(decoding: deployment, as: UTF8.self),
            "--dashboard-json", #"{"version":1,"title":"Reimport acceptance","columns":2,"cards":[{"id":"personal","type":"statistics","title":"My personal card","size":"small","binding":{"source":"demo:audiobookshelf"}}]}"#]
        app.launch()
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        try preview(app)
        for (id, context) in [("field-lab", "Work · Widget 1"), ("secondary-queue", "Work · Widget 2"), ("storage-queue", "Storage · Widget 1")] {
            let picker = app.buttons["import-card-choice-" + id]
            SessionPersistenceUITests.focusControl(picker)
            XCTAssertTrue(picker.label.contains(context), "Same-named source cards need visible and spoken group/widget context")
            XCTAssertTrue(SessionPersistenceUITests.isFocused(picker))
            capture("ownership-focused-source-context-" + id)
        }
        capture("ownership-distinct-incoming-source-context")
        try choose(app, picker: "import-ownership-mode", option: "Use source grouping")
        try choose(app, picker: "import-card-choice-field-lab", option: "Add new card")
        try choose(app, picker: "import-card-choice-archive-lab", option: "Add new card")
        try choose(app, picker: "import-section-choice-homepage-group-0", option: "Create a new native section")
        XCTAssertTrue(app.staticTexts["import-ownership-counts"].label.contains("Selected: 2"))
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "import-reset-card-personal").firstMatch.exists, "Unrelated native-only cards have no source reset")
        XCTAssertTrue(app.buttons["import-ownership-apply"].isEnabled, "Source grouping leaves unrelated native placement intact")
        capture("ownership-generation-one-source-grouping")
        try SessionPersistenceUITests.select(app.buttons["import-ownership-apply"])
        XCTAssertTrue(app.buttons["configuration-saved-import"].waitForExistence(timeout: 5))
        app.terminate(); app.launchArguments = arguments; app.launch()
        let queue = widget(app, title: "Queue")
        let archive = widget(app, title: "Archive")
        XCTAssertTrue(queue.waitForExistence(timeout: 15)); XCTAssertTrue(archive.exists)
        let queueID = String(queue.identifier.dropFirst("widget-".count))
        let archiveID = String(archive.identifier.dropFirst("widget-".count))
        XCTAssertNotEqual(queueID, "field-lab", "Native IDs are independent of source IDs")
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-layout"])
        try SessionPersistenceUITests.select(app.buttons["layout-card-" + queueID])
        try SessionPersistenceUITests.select(app.buttons["Large"].firstMatch)
        try SessionPersistenceUITests.select(app.buttons["layout-card-" + archiveID])
        try SessionPersistenceUITests.select(app.buttons["Small"].firstMatch)
        SessionPersistenceUITests.focusControl(app.buttons["layout-card-" + queueID])
        let savedQueueSize = app.buttons["layout-card-" + queueID].frame.size
        capture("ownership-native-size-overrides")
        try SessionPersistenceUITests.select(app.buttons["layout-save"])
        try await generation("two", origin: origin)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        try preview(app)
        let removal = app.switches["import-remove-card-" + archiveID]
        let originalRemoval = try XCTUnwrap(removal.value as? String)
        try toggle(removal, app: app)
        XCTAssertTrue(removal.exists, "A checked removal remains available to undo")
        try toggle(removal, app: app)
        XCTAssertEqual(removal.value as? String, originalRemoval, "Removal can be reversed before Apply")
        capture("ownership-reversible-missing-removal")
        try SessionPersistenceUITests.select(app.buttons["import-ownership-cancel"])
        app.terminate(); app.launchArguments = arguments; app.launch()
        XCTAssertTrue(card(app, id: archiveID).waitForExistence(timeout: 15), "Cancel keeps the old adopted source generation")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "missing-source-" + archiveID).firstMatch.exists)
        XCTAssertFalse(widget(app, title: "New arrival").exists)
        capture("ownership-generation-two-cancel-preserved")
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        try preview(app)
        try choose(app, picker: "import-ownership-mode", option: "Reimport, keep my changes")
        SessionPersistenceUITests.focusControl(app.buttons["import-ownership-cancel"])
        XCTAssertFalse(app.buttons["import-ownership-apply"].isEnabled, "Homepage group names never bypass explicit destination resolution")
        XCTAssertTrue(app.staticTexts["import-conflict-homepage-group-0"].label.contains("choose where"))
        capture("ownership-reimport-destination-conflict")
        try choose(app, picker: "import-section-choice-homepage-group-0", option: "Work")
        try choose(app, picker: "import-card-choice-addition-lab", option: "Add new card")
        XCTAssertTrue(app.buttons["import-ownership-apply"].isEnabled)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "import-reset-card-" + queueID).firstMatch.exists)
        capture("ownership-reimport-conflict-corrected")
        try SessionPersistenceUITests.select(app.buttons["import-ownership-apply"])
        XCTAssertTrue(app.buttons["configuration-saved-import"].waitForExistence(timeout: 5))
        app.terminate(); app.launchArguments = arguments; app.launch()
        XCTAssertTrue(card(app, id: queueID).waitForExistence(timeout: 15), "Stable explicit transport retains the original native card")
        XCTAssertTrue(widget(app, title: "New arrival").exists)
        XCTAssertTrue(card(app, id: "personal").exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "missing-source-" + archiveID).firstMatch.exists)
        capture("ownership-reimport-saved-and-relaunched")
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-layout"])
        let restoredQueue = app.buttons["layout-card-" + queueID]
        SessionPersistenceUITests.focusControl(restoredQueue)
        XCTAssertEqual(restoredQueue.frame.width, savedQueueSize.width, accuracy: 1)
        XCTAssertEqual(restoredQueue.frame.height, savedQueueSize.height, accuracy: 1)
        capture("ownership-preserved-size-after-reimport")
        try SessionPersistenceUITests.select(app.buttons["layout-cancel"])
        #else
        throw XCTSkip("Second-generation source journey requires a disposable DEBUG simulator with Release capabilities")
        #endif
    }

    @MainActor private func toggle(_ target: XCUIElement, app: XCUIApplication) throws {
        XCTAssertEqual(target.elementType, .switch)
        let rows = app.cells.containing(.switch, identifier: target.identifier)
        func focused() -> Bool { target.hasFocus || (rows.count == 1 && rows.firstMatch.hasFocus) }
        for _ in 0..<45 {
            if target.exists && focused() { break }
            // This removal row follows the initial mode/card choices. Offscreen
            // Switch frames do not provide a reliable direction for navigation.
            XCUIRemote.shared.press(.down)
        }
        if !target.exists || !focused() {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.name = "ownership-toggle-focus-hierarchy"; tree.lifetime = .keepAlways; add(tree)
            capture("ownership-toggle-focus-failure")
        }
        XCTAssertTrue(target.exists && focused(), "Select only the actual Toggle or its unique native row")
        guard target.exists && focused() else { throw NSError(domain: "OwnershipToggleFocus", code: 1) }
        let before = try XCTUnwrap(target.value as? String)
        XCUIRemote.shared.press(.select)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in target.exists && target.value as? String != before }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }

    @MainActor private func fixtureOrigin() throws -> String {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SOURCE_FIELDS_DISPOSABLE_SIMULATOR"] == "1",
              let origin = environment["SOURCE_FIELDS_FIXTURE_ORIGIN"], let parts = URLComponents(string: origin),
              parts.scheme == "http", parts.host == "127.0.0.1", parts.port != nil, parts.path.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw XCTSkip("Explicit disposable simulator and loopback ownership fixture required") }
        return origin
    }
    @MainActor private func generation(_ name: String, origin: String) async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(from: URL(string: origin + "/__fixture__/ownership/" + name)!)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let value = try JSONSerialization.jsonObject(with: data) as? [String: String]
        XCTAssertEqual(value?["fixture"], "ownership-two-generations-v1"); XCTAssertEqual(value?["generation"], name)
    }
    @MainActor private func card(_ app: XCUIApplication, id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "widget-" + id).firstMatch
    }
    @MainActor private func widget(_ app: XCUIApplication, title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'widget-' AND label CONTAINS %@", title)).firstMatch
    }
    @MainActor private func choose(_ app: XCUIApplication, picker: String, option: String) throws {
        try SessionPersistenceUITests.select(app.descendants(matching: .any).matching(identifier: picker).firstMatch)
        let button = app.buttons.matching(NSPredicate(format: "label == %@", option)).firstMatch
        if button.waitForExistence(timeout: 2) { try SessionPersistenceUITests.select(button) }
        else { try SessionPersistenceUITests.select(app.cells.matching(NSPredicate(format: "label == %@", option)).firstMatch) }
        let selected = app.buttons.matching(identifier: picker).firstMatch
        let predicate = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", option, option)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: selected)], timeout: 5), .completed, "The intended picker must retain the explicit choice")
    }

    @MainActor private func preview(_ app: XCUIApplication) throws {
        try SessionPersistenceUITests.select(app.buttons["configuration-homepage"])
        XCTAssertTrue(app.staticTexts["configuration-preview-title"].waitForExistence(timeout: 15))
        try SessionPersistenceUITests.select(app.buttons["configuration-use-preview"])
        XCTAssertTrue(app.buttons["import-ownership-cancel"].waitForExistence(timeout: 5))
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIApplication().screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
