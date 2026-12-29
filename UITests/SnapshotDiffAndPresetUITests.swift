import XCTest

/// E2E UI test coverage for saved layout preset selection/switching and layout stability.
final class SnapshotDiffAndPresetUITests: XCTestCase {
    @MainActor func testSavedLayoutPresetSwitchingAndStability() throws {
        #if DEBUG && targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        let board = try JSONSerialization.data(withJSONObject: [
            "version": 1,
            "title": "Preset Stability Board",
            "columns": 2,
            "cards": [
                [
                    "id": "preset-queue",
                    "title": "Job queue",
                    "type": "statistics",
                    "binding": ["source": "demo:showcase:demo-queue"],
                    "capability": "healthyDemo"
                ],
                [
                    "id": "preset-health",
                    "title": "Service health",
                    "type": "health",
                    "binding": ["source": "demo:showcase:demo-health"],
                    "capability": "healthyDemo"
                ]
            ]
        ])
        app.launchArguments = [
            "--release-capabilities",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "--screenshot-appearance", "dark",
            "--dashboard-json", String(decoding: board, as: UTF8.self),
            "--deployment-json", #"{"version":1,"sources":[]}"#
        ]
        app.launch()

        let passiveSurface = app.descendants(matching: .any).matching(identifier: "dashboard-passive-surface").firstMatch
        XCTAssertTrue(passiveSurface.waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-preset-queue").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-preset-health").firstMatch.waitForExistence(timeout: 10))

        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-layouts"])

        let layoutRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-layout-select-'"))
        XCTAssertTrue(layoutRows.firstMatch.waitForExistence(timeout: 10))
        let initialIDs = Set(layoutRows.allElementsBoundByIndex.map(\.identifier))
        let original = layoutRows.matching(NSPredicate(format: "value == 'Active'")).firstMatch
        XCTAssertTrue(original.exists, "An active layout preset must be selected")
        let originalIdentifier = original.identifier
        let originalID = String(originalIdentifier.dropFirst("saved-layout-select-".count))

        // Duplicate current layout into a disposable preset, switch to it, and verify stability.
        try SessionPersistenceUITests.select(app.buttons["saved-layout-duplicate-" + originalID])
        try SessionPersistenceUITests.select(app.buttons["saved-layout-name-save"])
        XCTAssertTrue(app.buttons["saved-layout-name-save"].wait(for: \.exists, toEqual: false, timeout: 5))

        let afterSaveIDs = Set(layoutRows.allElementsBoundByIndex.map(\.identifier))
        let additions = afterSaveIDs.subtracting(initialIDs)
        XCTAssertEqual(additions.count, 1, "Duplicating should create exactly one disposable preset")
        let createdIdentifier = try XCTUnwrap(additions.first)
        let createdID = String(createdIdentifier.dropFirst("saved-layout-select-".count))
        XCTAssertEqual(app.buttons[createdIdentifier].value as? String, "Active")

        // Switch back to the original preset, then back to the disposable preset.
        try SessionPersistenceUITests.select(app.buttons[originalIdentifier])
        XCTAssertEqual(app.buttons[originalIdentifier].value as? String, "Active")
        try SessionPersistenceUITests.select(app.buttons[createdIdentifier])
        XCTAssertEqual(app.buttons[createdIdentifier].value as? String, "Active")

        // Return to the dashboard and verify cards remain stable after preset switching.
        XCUIRemote.shared.press(.menu)
        try SessionPersistenceUITests.select(app.buttons["settings-close"])
        try SessionPersistenceUITests.select(app.buttons["dashboard-edit-done"])
        XCTAssertTrue(passiveSurface.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-preset-queue").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "widget-preset-health").firstMatch.waitForExistence(timeout: 10))

        // Clean up the disposable preset and restore original selection.
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-layouts"])
        try SessionPersistenceUITests.select(app.buttons[originalIdentifier])
        XCTAssertEqual(app.buttons[originalIdentifier].value as? String, "Active")
        try SessionPersistenceUITests.select(app.buttons["saved-layout-delete-" + createdID])
        let confirmDelete = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH 'Delete ' AND NOT identifier BEGINSWITH 'saved-layout-'"
        )).firstMatch
        try SessionPersistenceUITests.select(confirmDelete)
        XCTAssertTrue(app.buttons[createdIdentifier].wait(for: \.exists, toEqual: false, timeout: 5))
        #else
        throw XCTSkip("Preset UI tests require an explicitly disposable DEBUG tvOS simulator")
        #endif
    }
}
