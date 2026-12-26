import XCTest

final class FlowStateUITests: XCTestCase {
    @MainActor func testLoadingOfflineAndRecovery() async throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        guard ProcessInfo.processInfo.environment["MIRADITA_DISPOSABLE_SIMULATOR"] == "1",
              let origin = ProcessInfo.processInfo.environment["FLOW_FIXTURE_ORIGIN"],
              let url = URL(string: origin), url.scheme == "http", url.host == "127.0.0.1", url.port != nil else {
            throw XCTSkip("Requires an explicitly opted-in disposable simulator and isolated loopback flow fixture")
        }
        // A fresh server is required: its first summary response is deliberately delayed.
        try await setPhase("status", origin: origin, expectedPhase: "loading")
        let app = XCUIApplication()
        let source: [String: Any] = ["id": "recovery", "title": "Sample queue", "presentation": "statistics",
            "endpoint": origin + "/summary", "staleAfter": 180, "provenance": "fixture",
            "fields": [["key": "pending", "label": "Pending", "kind": "count", "unit": "jobs", "detail": ""]],
            "freshness": ["stateKey": "state", "ageKey": "age", "freshValue": "Fresh", "staleValue": "Stale", "authenticationValue": "Credential required"]]
        let deployment = try JSONSerialization.data(withJSONObject: ["version": 1, "sources": [source]])
        app.launchArguments = ["--release-capabilities", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--deployment-json", String(decoding: deployment, as: UTF8.self), "--dashboard-json",
            #"{"version":1,"title":"Recovery lab","columns":1,"cards":[{"id":"sized-queue","type":"statistics","title":"Fixed queue","size":"small","density":"compact","binding":{"source":"recovery"}},{"id":"queue","type":"statistics","title":"Sample queue","binding":{"source":"recovery"}}]}"#]
        app.launch()
        let card = app.descendants(matching: .any).matching(identifier: "widget-queue").firstMatch
        let sized = app.descendants(matching: .any).matching(identifier: "widget-sized-queue").firstMatch
        let waiting = NSPredicate(format: "label CONTAINS %@", "Waiting for first sample")
        XCTAssertTrue(card.waitForExistence(timeout: 5) && sized.exists, "Initial loading retains each card's stable identity")
        XCTAssertTrue(waiting.evaluate(with: card))
        let initialLegacy = card.frame, initialSized = sized.frame
        assertPassive(app)

        XCTAssertFalse(app.buttons["settings-refresh"].exists, "Passive View must not expose admin controls")
        capture("flow-loading")
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        let loaded = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: pendingCount(12), object: card)], timeout: 15)
        XCTAssertEqual(loaded, .completed)
        XCTAssertFalse(waiting.evaluate(with: card), "The first real sample replaces the placeholder")
        assertGeometry(card.frame, equals: initialLegacy, includesHeight: false)
        assertGeometry(sized.frame, equals: initialSized, includesHeight: true)
        assertPassive(app)
        capture("flow-loaded")
        try await setPhase("offline", origin: origin, expectedPhase: "offline")
        try refresh(app)
        let failure = NSPredicate(format: "label CONTAINS %@", "Source unavailable")
        let failed = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: failure, object: card)], timeout: 10)
        XCTAssertEqual(failed, .completed)
        XCTAssertTrue(pendingCount(12).evaluate(with: card), "Last known Pending count remains visible")
        XCTAssertTrue(card.label.contains("Last known sample"), "Failed refresh must identify retained data")
        // The failing source needs attention, so one line appears above and moves every card down equally.
        let strip = app.descendants(matching: .any).matching(identifier: "attention-strip").firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 5))
        XCTAssertTrue(strip.label.contains("Needs attention: 1") && strip.label.contains("Sample queue"), strip.label)
        let shift = sized.frame.minY - initialSized.minY
        XCTAssertGreaterThanOrEqual(shift, strip.frame.height)
        XCTAssertLessThanOrEqual(strip.frame.maxY, sized.frame.minY + 1, "The strip must not cover a card")
        assertGeometry(card.frame, equals: initialLegacy.offsetBy(dx: 0, dy: shift), includesHeight: false)
        assertGeometry(sized.frame, equals: initialSized.offsetBy(dx: 0, dy: shift), includesHeight: true)
        assertPassive(app)
        capture("flow-offline-last-good")
        try await setPhase("recover", origin: origin, expectedPhase: "recovered")
        try refresh(app)
        let recovered = NSCompoundPredicate(andPredicateWithSubpredicates: [pendingCount(9), NSPredicate(format: "NOT label CONTAINS %@ AND NOT label CONTAINS %@", "Source unavailable", "Last known sample")])
        let recoveredResult = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: recovered, object: card)], timeout: 10)
        XCTAssertEqual(recoveredResult, .completed)
        XCTAssertFalse(app.buttons["dashboard-edit-done"].exists, "Retry returns to calm View")
        XCTAssertTrue(strip.wait(for: \.exists, toEqual: false, timeout: 5), "Nothing needs attention after recovery")
        assertGeometry(card.frame, equals: initialLegacy, includesHeight: false)
        assertGeometry(sized.frame, equals: initialSized, includesHeight: true)
        assertPassive(app)
        capture("flow-recovered")
        #else
        throw XCTSkip("Synthetic transport flow runs only on an isolated DEBUG simulator")
        #endif
    }
    @MainActor private func assertPassive(_ app: XCUIApplication) {
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "hasFocus == true")).count, 0, "View comparisons must have no focus scaling")
        XCTAssertFalse(app.buttons["dashboard-edit-done"].exists)
    }
    private func assertGeometry(_ frame: CGRect, equals baseline: CGRect, includesHeight: Bool, line: UInt = #line) {
        XCTAssertEqual(frame.minX, baseline.minX, accuracy: 1, line: line)
        XCTAssertEqual(frame.minY, baseline.minY, accuracy: 1, line: line)
        XCTAssertEqual(frame.width, baseline.width, accuracy: 1, line: line)
        if includesHeight { XCTAssertEqual(frame.height, baseline.height, accuracy: 1, line: line) }
    }
    private func pendingCount(_ count: Int) -> NSPredicate {
        NSPredicate(format: "label MATCHES %@", "(?s).*Pending[^0-9]*\(count)[^0-9]*jobs.*")
    }
    @MainActor private func setPhase(_ phase: String, origin: String, expectedPhase: String) async throws {
        let (data, response) = try await URLSession.shared.data(from: URL(string: origin + "/__fixture__/" + phase)!)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertEqual(payload["fixture"], "flow-states-v1")
        XCTAssertEqual(payload["phase"], expectedPhase)
    }
    @MainActor private func refresh(_ app: XCUIApplication) throws {
        // Exercise the same discoverable retry path as a user; no direct action injection.
        XCUIRemote.shared.press(.menu)
        try select(app.buttons["dashboard-settings-open"], in: app)
        try select(app.buttons["settings-refresh"], in: app)
        try select(app.buttons["settings-close"], in: app)
        try select(app.buttons["dashboard-edit-done"], in: app)
        XCTAssertTrue(app.buttons["dashboard-edit-done"].wait(for: \.exists, toEqual: false, timeout: 5))
    }

    @MainActor private func select(_ target: XCUIElement, in app: XCUIApplication) throws {
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        func focused() -> Bool {
            guard target.exists else { return false }
            if target.hasFocus { return true }
            let rows = app.cells.containing(.button, identifier: target.identifier)
            return rows.count == 1 && rows.firstMatch.hasFocus
        }
        for direction in [XCUIRemote.Button.up, .right, .left, .down, .right, .up] {
            for _ in 0..<(direction == .down ? 40 : 8) {
                if focused() { break }
                XCUIRemote.shared.press(direction)
            }
            if focused() { break }
        }
        guard focused() else {
            XCTFail("Remote could not reach recovery control: \(target.identifier)")
            throw NSError(domain: "FlowStateRemoteFocus", code: 1)
        }
        XCUIRemote.shared.press(.select)
    }
    @MainActor private func capture(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name; item.lifetime = .keepAlways; add(item)
    }
}
