import XCTest

/// Synthetic-only text entry may appear in XCTest activities. Never supply real credentials.
final class SourceAuthorizationUITests: XCTestCase {
    @MainActor func testSourceDraftSurvivesNestedCredentialsBack() async throws {
        #if DEBUG && targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["MIRADITA_SOURCE_AUTH_UI"] == "1" else {
            throw XCTSkip("Requires the explicitly enabled disposable synthetic simulator")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        try await openConnections(app)
        let origins = app.buttons.matching(identifier: "source-connection-add")
        for index in 0..<origins.count {
            guard let origin = URLComponents(string: origins.element(boundBy: index).label), origin.host == "127.0.0.1" else {
                throw XCTSkip("Source draft navigation is limited to disposable loopback configuration")
            }
        }
        XCUIRemote.shared.press(.menu)
        let board = app.textFields["deployment-board-url"]
        try require(board.waitForExistence(timeout: 5), app: app)
        let savedBoard = try XCTUnwrap(board.value as? String)
        try enter("unsaved-board-draft", field: board, app: app)
        let boardDraft = try XCTUnwrap(board.value as? String)
        try require(boardDraft.contains("unsaved-board-draft"), app: app)
        try SessionPersistenceUITests.select(app.buttons["deployment-advanced"])
        let json = app.textFields["deployment-json"]
        let savedJSON = try XCTUnwrap(json.value as? String)
        try enter("unsaved-json-draft", field: json, app: app)
        let jsonDraft = try XCTUnwrap(json.value as? String)
        try require(jsonDraft.contains("unsaved-json-draft"), app: app)
        try SessionPersistenceUITests.select(app.buttons["deployment-apply"])
        let error = app.staticTexts["deployment-save-error"]
        try require(error.waitForExistence(timeout: 10) && !error.label.isEmpty, app: app)
        let saveFailure = error.label
        try require(board.value as? String == boardDraft && json.value as? String == jsonDraft, app: app)
        capture(app, "08-invalid-source-save-retains-drafts")
        try SessionPersistenceUITests.select(app.buttons["deployment-source-credentials"])
        try require(app.buttons["source-connection-add"].firstMatch.exists || app.staticTexts["Sources currently use anonymous access."].exists, app: app)
        try require(!app.staticTexts[saveFailure].exists && !app.staticTexts["source-connection-cleanup-error"].exists, app: app)
        if origins.firstMatch.exists {
            try SessionPersistenceUITests.select(origins.firstMatch)
            try require(app.secureTextFields["source-auth-secret"].waitForExistence(timeout: 5), app: app)
            let cancel = app.buttons["source-auth-cancel"]
            SessionPersistenceUITests.focusControl(cancel)
            try stablePresentation(cancel, app: app)
            try require(!app.staticTexts["source-auth-error"].exists && !app.staticTexts[saveFailure].exists, app: app)
            capture(app, "09-source-credential-editor-empty-secret")
            try SessionPersistenceUITests.select(app.buttons["source-auth-cancel"])
        }
        XCUIRemote.shared.press(.menu)
        try require(board.waitForExistence(timeout: 5), app: app)
        try require(board.value as? String == boardDraft && json.value as? String == jsonDraft, app: app)
        try require(error.exists && error.label == saveFailure, app: app)
        capture(app, "10-source-drafts-preserved-after-back")
        // Close discards these unsaved public fixture entries; no source is saved or removed.
        try SessionPersistenceUITests.select(app.buttons["deployment-close"])
        relaunch(app)
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-sources"])
        try require(board.waitForExistence(timeout: 5) && board.value as? String == savedBoard, app: app)
        try SessionPersistenceUITests.select(app.buttons["deployment-advanced"])
        try require(json.waitForExistence(timeout: 5), app: app)
        let restoredJSON = try XCTUnwrap(json.value as? String)
        let before = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(savedJSON.utf8)) as? NSDictionary)
        let after = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(restoredJSON.utf8)) as? NSDictionary)
        try require(before.isEqual(after), app: app)
        capture(app, "11-source-close-keeps-saved-values")
        try SessionPersistenceUITests.select(app.buttons["deployment-close"])
        #else
        throw XCTSkip("Source draft navigation runs only on an isolated Debug simulator")
        #endif
    }
    @MainActor func testSourceEditorsSettledLightAndDark() async throws {
        #if DEBUG && targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["MIRADITA_SOURCE_AUTH_UI"] == "1" else {
            throw XCTSkip("Requires the explicitly enabled disposable synthetic simulator")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        let base = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments = base
        app.launch()
        try await openConnections(app)
        let origins = app.buttons.matching(identifier: "source-connection-add")
        guard origins.count > 0 else { throw XCTSkip("Read-only gallery needs a saved loopback source") }
        for index in 0..<origins.count {
            guard let origin = URLComponents(string: origins.element(boundBy: index).label), origin.host == "127.0.0.1" else {
                throw XCTSkip("Read-only gallery is limited to disposable loopback configuration")
            }
        }
        for theme in ["light", "dark"] {
            app.terminate(); app.launchArguments = base + ["--screenshot-appearance", theme]; app.launch()
            try SessionPersistenceUITests.openSettings(app)
            let sources = app.buttons["settings-sources"]
            SessionPersistenceUITests.focusControl(sources)
            try stablePresentation(sources, app: app)
            capture(app, "gallery-" + theme + "-settings")
            if theme == "light" {
                try SessionPersistenceUITests.select(app.buttons["settings-layouts"])
                let newLayout = app.buttons["saved-layout-new"]
                SessionPersistenceUITests.focusControl(newLayout)
                try stablePresentation(newLayout, app: app)
                capture(app, "gallery-light-saved-layouts")
                XCUIRemote.shared.press(.menu)
                try SessionPersistenceUITests.select(app.buttons["settings-layout"])
                try SessionPersistenceUITests.select(app.buttons["layout-grid-options"])
                try SessionPersistenceUITests.select(app.buttons["layout-appearance"])
                let background = app.buttons["appearance-background-system"]
                SessionPersistenceUITests.focusControl(background)
                try stablePresentation(background, app: app)
                capture(app, "gallery-light-appearance")
                XCUIRemote.shared.press(.menu)
                try SessionPersistenceUITests.select(app.buttons["layout-grid-close"])
                try SessionPersistenceUITests.select(app.buttons["layout-cancel"])
                try SessionPersistenceUITests.select(app.buttons["settings-fields"])
                let fieldCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-fields-open-'")).firstMatch
                try require(fieldCard.waitForExistence(timeout: 5), app: app)
                try SessionPersistenceUITests.select(fieldCard)
                let fieldCancel = app.buttons["card-fields-cancel"]
                SessionPersistenceUITests.focusControl(fieldCancel)
                try stablePresentation(fieldCancel, app: app)
                capture(app, "gallery-light-settled-card-fields")
                try SessionPersistenceUITests.select(fieldCancel)
                XCUIRemote.shared.press(.menu)
            }
            try SessionPersistenceUITests.select(sources)
            let credentials = app.buttons["deployment-source-credentials"]
            SessionPersistenceUITests.focusControl(credentials)
            try stablePresentation(credentials, app: app)
            capture(app, "gallery-" + theme + "-source-configuration")
            try SessionPersistenceUITests.select(credentials)
            let addConnection = app.buttons["source-connection-add"].firstMatch
            SessionPersistenceUITests.focusControl(addConnection)
            try stablePresentation(addConnection, app: app)
            capture(app, "gallery-" + theme + "-source-credentials")
            try SessionPersistenceUITests.select(addConnection)
            let username = app.textFields["source-auth-username"]
            try focusFormControl(username, app: app)
            try stablePresentation(username, app: app, requiresFocus: false)
            try require(!app.staticTexts["source-auth-error"].exists, app: app)
            capture(app, "gallery-" + theme + "-empty-connection-top")
            let cancel = app.buttons["source-auth-cancel"]
            SessionPersistenceUITests.focusControl(cancel)
            try stablePresentation(cancel, app: app)
            capture(app, "gallery-" + theme + "-empty-connection-scrolled")
            try SessionPersistenceUITests.select(cancel)
            XCUIRemote.shared.press(.menu)
            try SessionPersistenceUITests.select(app.buttons["deployment-close"])
            try SessionPersistenceUITests.select(app.buttons["settings-close"])
            try SessionPersistenceUITests.select(app.buttons["dashboard-edit-done"])
        }
        // Restore the normal system appearance; no source/layout/credential was saved.
        app.terminate(); app.launchArguments = base; app.launch()
        #else
        throw XCTSkip("Read-only native gallery runs only on an isolated Debug simulator")
        #endif
    }
    @MainActor func testBasicSetupImportRememberAndForget() async throws {
        #if DEBUG && targetEnvironment(simulator)
        let environment = ProcessInfo.processInfo.environment
        guard environment["MIRADITA_SOURCE_AUTH_UI"] == "1",
              let origin = environment["MIRADITA_SOURCE_AUTH_ORIGIN"],
              let parts = URLComponents(string: origin), parts.scheme == "http", parts.host == "127.0.0.1", parts.port != nil,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let deployment = environment["MIRADITA_SOURCE_AUTH_DEPLOYMENT"],
              let object = try JSONSerialization.jsonObject(with: Data(deployment.utf8)) as? [String: Any],
              object["boardURL"] as? String == origin + "/api/services",
              let sources = object["sources"] as? [[String: Any]], !sources.isEmpty,
              sources.allSatisfy({ source in
                  guard let endpoint = source["endpoint"] as? String, let url = URLComponents(string: endpoint) else { return false }
                  return url.scheme == parts.scheme && url.host == parts.host && url.port == parts.port && url.user == nil && url.password == nil
              })
        else { throw XCTSkip("Requires an explicitly enabled disposable loopback Worker simulator profile") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        try await openConnections(app)
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'source-connection-' AND identifier != 'source-connection-add'"))
        guard saved.count == 0 else { throw XCTSkip("Disposable simulator has preexisting source credentials; not changing them") }
        let existingOrigins = app.buttons.matching(identifier: "source-connection-add")
        for index in 0..<existingOrigins.count {
            guard let existing = URLComponents(string: existingOrigins.element(boundBy: index).label), existing.host == "127.0.0.1" else { throw XCTSkip("Simulator has a non-loopback source configuration; not replacing it") }
        }
        // Configure the real saved deployment through the same native editor as a user.
        relaunch(app)
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-sources"])
        try SessionPersistenceUITests.select(app.buttons["deployment-advanced"])
        try replace(deployment, field: app.textFields["deployment-json"], app: app)
        try SessionPersistenceUITests.select(app.buttons["deployment-apply"])
        relaunch(app)
        try await openConnections(app)
        try require(app.buttons["source-connection-add"].firstMatch.label == origin, app: app)
        // A normal process relaunch must retain the source editor save.
        relaunch(app)
        try await openConnections(app)
        try require(app.buttons["source-connection-add"].firstMatch.label == origin && saved.count == 0, app: app)
        relaunch(app)
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        try SessionPersistenceUITests.select(app.buttons["configuration-homepage"])
        // XCTest limits identifier subscripts to 128 UTF-16 units; match the complete label instead.
        let credentialGuidance = app.staticTexts.matching(NSPredicate(format: "label == %@",
            "This Homepage requires credentials. Open Settings → Homepage sources → Source credentials, assign this board endpoint, and retry.")).firstMatch
        try require(credentialGuidance.waitForExistence(timeout: 15), app: app)
        capture(app, "00-anonymous-credential-guidance")
        relaunch(app)
        try await openConnections(app)
        try SessionPersistenceUITests.select(app.buttons["source-connection-add"].firstMatch)
        try enter("synthetic@example.invalid", field: app.textFields["source-auth-username"], app: app)
        try enter("wrong-synthetic-password", field: app.secureTextFields["source-auth-secret"], app: app)
        try selectToggle("source-auth-board", app: app)
        for id in ["synthetic-overview", "synthetic-host", "synthetic-queue"] {
            try selectToggle("source-auth-target-" + id, app: app)
        }
        try SessionPersistenceUITests.select(app.buttons["source-auth-create"])
        guard saved.firstMatch.waitForExistence(timeout: 10) else {
            capture(app, "creation-not-observed")
            print("SOURCE_AUTH_CREATE savedButtons=\(saved.count) editorVisible=\(app.buttons["source-auth-create"].exists) secureStorageError=\(app.staticTexts["Secure source storage is unavailable. Your saved settings were not changed."].exists)")
            throw NSError(domain: "SourceAuthCreationNotObserved", code: 1)
        }
        relaunch(app)
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        try SessionPersistenceUITests.select(app.buttons["configuration-homepage"])
        try require(app.staticTexts["The server rejected these credentials. Open the source connection in Settings to correct them."].waitForExistence(timeout: 15), app: app)
        capture(app, "01-rejected-source-credentials")
        relaunch(app)
        try await openConnections(app)
        try SessionPersistenceUITests.select(saved.firstMatch)
        try enter("synthetic@example.invalid", field: app.textFields["source-auth-username"], app: app)
        try enter("synthetic-local-integration-password", field: app.secureTextFields["source-auth-secret"], app: app)
        try SessionPersistenceUITests.select(app.buttons["source-auth-save-credential"])
        try require(app.staticTexts["Credentials saved."].waitForExistence(timeout: 10), app: app)
        capture(app, "02-corrected-secret-cleared")
        // A cancelled draft must not replace the saved credential.
        try enter("cancelled-synthetic-draft", field: app.secureTextFields["source-auth-secret"], app: app)
        try SessionPersistenceUITests.select(app.buttons["source-auth-cancel"])
        relaunch(app)
        try await openConnections(app)
        try SessionPersistenceUITests.select(saved.firstMatch)
        try selectToggle("source-auth-remember", app: app)
        try SessionPersistenceUITests.select(app.buttons["source-auth-save-remember"])
        try require(app.staticTexts["Available for this app session"].waitForExistence(timeout: 10), app: app)
        capture(app, "03-session-only")
        relaunch(app)
        try await openConnections(app)
        try SessionPersistenceUITests.select(saved.firstMatch)
        try require(app.staticTexts["Credentials needed"].waitForExistence(timeout: 10), app: app)
        try enter("synthetic@example.invalid", field: app.textFields["source-auth-username"], app: app)
        try enter("synthetic-local-integration-password", field: app.secureTextFields["source-auth-secret"], app: app)
        try selectToggle("source-auth-remember", app: app)
        try SessionPersistenceUITests.select(app.buttons["source-auth-save-credential"])
        relaunch(app)
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        try SessionPersistenceUITests.select(app.buttons["configuration-homepage"])
        try require(app.staticTexts["configuration-preview-title"].waitForExistence(timeout: 15), app: app)
        capture(app, "04-protected-import-preview")
        try SessionPersistenceUITests.select(app.buttons["configuration-cancel-preview"])
        try require(!app.staticTexts["configuration-preview-title"].exists, app: app)
        try SessionPersistenceUITests.select(app.buttons["configuration-homepage"])
        try require(app.staticTexts["configuration-preview-title"].waitForExistence(timeout: 15), app: app)
        try SessionPersistenceUITests.select(app.buttons["configuration-use-preview"])
        for id in ["synthetic-overview", "synthetic-host", "synthetic-queue"] {
            try SessionPersistenceUITests.select(app.descendants(matching: .any).matching(identifier: "import-card-choice-" + id).firstMatch)
            try SessionPersistenceUITests.select(app.buttons["Add new card"].firstMatch)
        }
        try require(app.staticTexts["import-ownership-counts"].label.contains("Selected: 3"), app: app)
        try SessionPersistenceUITests.select(app.buttons["import-ownership-apply"])
        try require(app.buttons["configuration-saved-import"].waitForExistence(timeout: 5), app: app)
        relaunch(app)
        let queue = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'widget-' AND label CONTAINS %@", "DEMO queue")).firstMatch
        try require(queue.waitForExistence(timeout: 15), app: app)
        let queueID = String(queue.identifier.dropFirst("widget-".count))
        try require(!queueID.isEmpty && queueID != "synthetic-queue", app: app)
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-fields"])
        try SessionPersistenceUITests.select(app.buttons["card-fields-open-" + queueID])
        try selectToggle("card-fields-all", app: app)
        try SessionPersistenceUITests.select(app.buttons["card-fields-save"])
        relaunch(app)
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-fields"])
        try SessionPersistenceUITests.select(app.buttons["card-fields-open-" + queueID])
        let allFields = app.descendants(matching: .any).matching(identifier: "card-fields-all").firstMatch
        try require(["1", "On"].contains(allFields.value as? String ?? ""), app: app)
        capture(app, "05-field-selection-restored")
        app.terminate(); app.launchArguments = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]; app.launch()
        try await openConnections(app)
        try SessionPersistenceUITests.select(saved.firstMatch)
        try require(app.staticTexts["Remembered on this device"].waitForExistence(timeout: 10), app: app)
        try SessionPersistenceUITests.select(app.buttons["source-auth-forget"])
        try require(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Credentials forgotten'")).firstMatch.waitForExistence(timeout: 10), app: app)
        app.terminate(); app.launch()
        try await openConnections(app)
        try SessionPersistenceUITests.select(saved.firstMatch)
        try require(app.staticTexts["Credentials needed"].waitForExistence(timeout: 10), app: app)
        capture(app, "06-forget-restored")
        try SessionPersistenceUITests.select(app.buttons["source-auth-anonymous"])
        try require(saved.count == 0, app: app)
        // The token is explicitly obtained for this synthetic reference, never borrowed from app sign-in.
        var login = URLRequest(url: URL(string: origin + "/api/collections/users/auth-with-password")!)
        login.httpMethod = "POST"; login.setValue("application/json", forHTTPHeaderField: "Content-Type")
        login.httpBody = try JSONSerialization.data(withJSONObject: ["identity": "synthetic@example.invalid", "password": "synthetic-local-integration-password"])
        let (loginBytes, response) = try await URLSession.shared.data(for: login)
        try require((response as? HTTPURLResponse)?.statusCode == 200, app: app)
        let token = try XCTUnwrap((JSONSerialization.jsonObject(with: loginBytes) as? [String: Any])?["token"] as? String)
        try SessionPersistenceUITests.select(app.buttons["source-connection-add"].firstMatch)
        try SessionPersistenceUITests.select(app.buttons["source-auth-method"])
        try SessionPersistenceUITests.select(app.buttons["Bearer token"].firstMatch)
        try enter(token, field: app.secureTextFields["source-auth-secret"], app: app)
        try selectToggle("source-auth-board", app: app)
        for id in ["synthetic-overview", "synthetic-host", "synthetic-queue"] { try selectToggle("source-auth-target-" + id, app: app) }
        try SessionPersistenceUITests.select(app.buttons["source-auth-create"])
        relaunch(app)
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-advanced"])
        try SessionPersistenceUITests.select(app.buttons["configuration-homepage"])
        try require(app.staticTexts["configuration-preview-title"].waitForExistence(timeout: 15), app: app)
        capture(app, "07-explicit-bearer-preview")
        relaunch(app)
        try await openConnections(app)
        try SessionPersistenceUITests.select(saved.firstMatch)
        try SessionPersistenceUITests.select(app.buttons["source-auth-forget"])
        try SessionPersistenceUITests.select(app.buttons["source-auth-anonymous"])
        try require(saved.count == 0, app: app)
        #else
        throw XCTSkip("Source authorization UI fixture runs only in an isolated Debug simulator with Release capabilities")
        #endif
    }
    @MainActor private func require(_ condition: Bool, app: XCUIApplication, line: UInt = #line) throws {
        guard condition else {
            capture(app, "phase-failed-line-\(line)")
            throw NSError(domain: "SourceAuthSyntheticPhase", code: Int(line))
        }
    }
    @MainActor private func selectToggle(_ identifier: String, app: XCUIApplication) throws {
        try focusFormControl(app.switches[identifier], app: app)
        XCUIRemote.shared.press(.select)
    }
    @MainActor private func focusFormControl(_ target: XCUIElement, app: XCUIApplication) throws {
        let identifier = target.identifier
        let rows = app.cells.containing(target.elementType, identifier: identifier)
        for _ in 0..<45 {
            if target.exists && (target.hasFocus || (rows.count == 1 && rows.firstMatch.hasFocus)) { return }
            let focused = app.cells.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            if focused.exists, target.exists {
                XCUIRemote.shared.press(target.frame.midY < focused.frame.midY ? .up : .down)
            } else { XCUIRemote.shared.press(.down) }
        }
        XCTFail("Remote could not focus form control " + identifier)
        throw NSError(domain: "SourceAuthSyntheticToggle", code: 1)
    }
    @MainActor private func relaunch(_ app: XCUIApplication) {
        if app.state == .runningForeground { XCUIRemote.shared.press(.home); _ = app.wait(for: .runningBackground, timeout: 2) }
        app.terminate(); app.launchArguments = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]; app.launch()
    }
    @MainActor private func stablePresentation(_ anchor: XCUIElement, app: XCUIApplication, requiresFocus: Bool = true) throws {
        var previous: CGRect?
        var stableSamples = 0
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard anchor.exists, anchor.isHittable, !requiresFocus || SessionPersistenceUITests.isFocused(anchor) else { return false }
            let frame = anchor.frame
            stableSamples = previous == frame ? stableSamples + 1 : 0
            previous = frame
            return stableSamples >= 3
        }, object: nil)
        try require(XCTWaiter.wait(for: [ready], timeout: 5) == .completed, app: app)
    }
    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor private func openConnections(_ app: XCUIApplication) async throws {
        try SessionPersistenceUITests.openSettings(app)
        try SessionPersistenceUITests.select(app.buttons["settings-sources"])
        try SessionPersistenceUITests.select(app.buttons["deployment-source-credentials"])
    }
    @MainActor private func replace(_ text: String, field: XCUIElement, app: XCUIApplication) throws {
        try focusFormControl(field, app: app)
        let existing = field.value as? String ?? ""
        // The guard above has already rejected private or non-loopback configurations.
        try require(existing.count <= 32_768, app: app)
        XCUIRemote.shared.press(.select)
        try require(app.keyboards.firstMatch.waitForExistence(timeout: 10), app: app)
        if !existing.isEmpty { app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count)) }
        app.typeText(text)
        XCUIRemote.shared.press(.menu)
        try require(app.keyboards.firstMatch.wait(for: \.exists, toEqual: false, timeout: 5), app: app)
        try require(field.value as? String == text, app: app)
    }
    @MainActor private func enter(_ text: String, field: XCUIElement, app: XCUIApplication) throws {
        try focusFormControl(field, app: app)
        XCUIRemote.shared.press(.select)
        guard app.keyboards.firstMatch.waitForExistence(timeout: 10) else { throw NSError(domain: "SourceAuthSyntheticKeyboard", code: 1) }
        app.typeText(text)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.keyboards.firstMatch.wait(for: \.exists, toEqual: false, timeout: 5))
    }
}
