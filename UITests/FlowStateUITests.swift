import XCTest

final class FlowStateUITests: XCTestCase {
    @MainActor func testLoadingOfflineAndRecovery() async throws {
        #if targetEnvironment(simulator) && DEBUG
        continueAfterFailure = false
        guard let origin = ProcessInfo.processInfo.environment["FLOW_FIXTURE_ORIGIN"],
              let url = URL(string: origin), url.scheme == "http", url.host == "127.0.0.1", url.port != nil else {
            throw XCTSkip("Requires the isolated loopback flow fixture")
        }
        let app = XCUIApplication()
        let source: [String: Any] = ["id": "recovery", "title": "Sample queue", "presentation": "statistics",
            "endpoint": origin + "/summary", "staleAfter": 180, "provenance": "fixture",
            "fields": [["key": "pending", "label": "Pending", "kind": "count", "unit": "jobs", "detail": ""]],
            "freshness": ["stateKey": "state", "ageKey": "age", "freshValue": "Fresh", "staleValue": "Stale", "authenticationValue": "Credential required"]]
        let deployment = try JSONSerialization.data(withJSONObject: ["version": 1, "sources": [source]])
        app.launchArguments = ["--deployment-json", String(decoding: deployment, as: UTF8.self), "--dashboard-json",
            #"{"version":1,"title":"Recovery lab","columns":1,"cards":[{"id":"queue","type":"statistics","title":"Sample queue","binding":{"source":"recovery"}}]}"#]
        app.launch()
        XCTAssertTrue(app.staticTexts["Recovery lab"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Refreshing Homepage sources…"].waitForExistence(timeout: 3))
        capture("flow-loading")
        let card = app.buttons["widget-queue"]
        XCTAssertTrue(card.waitForExistence(timeout: 15))
        let loaded = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: pendingCount(12), object: card)], timeout: 15)
        XCTAssertEqual(loaded, .completed)
        capture("flow-loaded")
        try await setPhase("offline", origin: origin)
        refresh(app)
        let failure = NSPredicate(format: "label CONTAINS %@", "Source unavailable")
        let failed = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: failure, object: card)], timeout: 10)
        XCTAssertEqual(failed, .completed)
        XCTAssertTrue(pendingCount(12).evaluate(with: card), "Last known Pending count remains visible")
        capture("flow-offline-last-good")
        try await setPhase("recover", origin: origin)
        refresh(app)
        let recovered = NSCompoundPredicate(andPredicateWithSubpredicates: [pendingCount(9), NSPredicate(format: "NOT label CONTAINS %@", "Source unavailable")])
        let recoveredResult = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: recovered, object: card)], timeout: 10)
        XCTAssertEqual(recoveredResult, .completed)
        capture("flow-recovered")
        #else
        throw XCTSkip("Synthetic transport flow runs only on an isolated DEBUG simulator")
        #endif
    }
    private func pendingCount(_ count: Int) -> NSPredicate {
        NSPredicate(format: "label MATCHES %@", "(?s).*Pending[^0-9]*\(count)[^0-9]*jobs.*")
    }
    @MainActor private func setPhase(_ phase: String, origin: String) async throws {
        let (data, response) = try await URLSession.shared.data(from: URL(string: origin + "/__fixture__/" + phase)!)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("flow-states-v1"))
    }
    @MainActor private func refresh(_ app: XCUIApplication) {
        let button = app.buttons["Refresh"]
        for _ in 0..<12 where !button.hasFocus { XCUIRemote.shared.press(.up) }
        for _ in 0..<4 where !button.hasFocus { XCUIRemote.shared.press(.right) }
        XCTAssertTrue(button.hasFocus)
        XCUIRemote.shared.press(.select)
    }
    @MainActor private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name; item.lifetime = .keepAlways; add(item)
    }
}
