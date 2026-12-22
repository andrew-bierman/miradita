import XCTest
@testable import DashboardCore

final class OperationalSnapshotTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000)
    func decode(_ json: String, source: OperationalSource = .sampleStats) -> WidgetSnapshot {
        OperationalSnapshots.decode(Data(json.utf8), source: source, now: now)
    }
    func values(_ snapshot: WidgetSnapshot) -> [StatisticValue] {
        guard case .statistics(let values) = snapshot.value else { XCTFail("Expected statistics"); return [] }
        return values.map(\.value)
    }
    func testCountsPreserveZeroMissingAndConfiguredOrder() {
        let snapshot = decode(#"{"state":"Fresh","age":"3s","pending":0,"claimed":2,"blocked":null,"completed":4}"#)
        XCTAssertEqual(values(snapshot), [.number(0), .number(2), .missing, .number(4)])
        XCTAssertEqual(snapshot.sampledAt, now.addingTimeInterval(-3))
        XCTAssertFalse(snapshot.isStale(at: now))
    }
    func testInvalidCountsAreMissingNotZero() {
        XCTAssertEqual(values(decode(#"{"state":"Fresh","age":"0s","pending":true,"claimed":-1,"blocked":1.5,"completed":"4"}"#)), Array(repeating: .missing, count: 4))
    }
    func testFailuresSuppressSuppliedValuesAndTimestamps() {
        for state in ["Credential required", "Unavailable", "Starting", "secret response"] {
            let snapshot = decode("{\"state\":\"\(state)\",\"age\":\"0s\",\"pending\":3}")
            XCTAssertEqual(values(snapshot), Array(repeating: .missing, count: 4))
            XCTAssertNil(snapshot.sampledAt)
            XCTAssertTrue(snapshot.isStale(at: now))
            XCTAssertEqual(snapshot.issue, state == "Credential required" ? .authentication : .unavailable)
        }
    }
    func testExplicitStalenessMalformedAgeAndMalformedPayload() {
        XCTAssertTrue(decode(#"{"state":"Stale","age":"1s","pending":2}"#).isStale(at: now))
        XCTAssertTrue(decode(#"{"state":"Fresh","age":"91s"}"#).isStale(at: now))
        for age in ["Never", "-1s", "NaNs", "1.2s", "1e3s", "", "s", "18446744073709551616s"] {
            XCTAssertNil(decode("{\"state\":\"Fresh\",\"age\":\"\(age)\"}").sampledAt)
        }
        XCTAssertEqual(decode("not JSON secret").issue, .unavailable)
        XCTAssertEqual(OperationalSnapshots.decode(Data(repeating: 32, count: 262145), source: .sampleStats, now: now).issue, .unavailable)
    }
    func testGenericTypedProjectionAndAllowlist() {
        var source = OperationalSource.sampleStats
        source.fields = [.init(key: "temperature", label: "Temperature", kind: .number), .init(key: "online", label: "Online", kind: .boolean), .init(key: "name", label: "Name", kind: .text)]
        source.freshness = nil
        let snapshot = decode(#"{"temperature":-2.5,"online":true,"name":"Example","private":"not projected"}"#, source: source)
        XCTAssertEqual(values(snapshot), [.number(-2.5), .boolean(true), .text("Example")])
        XCTAssertNil(snapshot.sampledAt, "No source timestamp must never become a download-time sample")
        XCTAssertTrue(snapshot.isStale(at: now))
        XCTAssertNil(snapshot.issue)
    }
    func testNestedValuesDoNotDiscardUsableScalars() {
        let snapshot = decode(#"{"state":"Fresh","age":"0s","pending":3,"claimed":{"nested":2},"blocked":[1],"completed":4,"unrelated":{"secret":"not projected"}}"#)
        XCTAssertEqual(values(snapshot), [.number(3), .missing, .missing, .number(4)])
        XCTAssertNil(snapshot.issue)
        XCTAssertEqual(snapshot.sampledAt, now)
    }
    func testListProjectionAndFailure() {
        let snapshot = decode(#"{"state":"Fresh","age":"4s","gateway":"Stopped","active_agents":0,"heartbeat":"Stale","private":"secret"}"#, source: .sampleList)
        guard case .list(let rows) = snapshot.value else { return XCTFail() }
        XCTAssertEqual(rows.map(\.state), ["Stopped", "0", "Stale"])
        XCTAssertEqual(snapshot.sampledAt, now.addingTimeInterval(-4))
        let failed = decode(#"{"state":"Unavailable","gateway":"secret"}"#, source: .sampleList)
        guard case .list(let unavailable) = failed.value else { return XCTFail() }
        XCTAssertTrue(unavailable.allSatisfy { $0.state == "Unavailable" })
    }
    func testCustomFreshnessMapping() {
        var source = OperationalSource.sampleStats
        var freshness = OperationalSource.Freshness()
        freshness.stateKey = "health"; freshness.ageKey = "elapsed"; freshness.freshValue = "ok"; freshness.staleValue = "old"; freshness.authenticationValue = "login"
        source.freshness = freshness
        XCTAssertEqual(decode(#"{"health":"ok","elapsed":"5s","pending":1}"#, source: source).sampledAt, now.addingTimeInterval(-5))
        XCTAssertEqual(decode(#"{"health":"login"}"#, source: source).issue, .authentication)
    }

    func testTimestampKeyFallsBackToAgeKeyWhenMissingOrUnparseable() {
        var source = OperationalSource.sampleStats
        var freshness = OperationalSource.Freshness()
        freshness.timestampKey = "sampledAt"
        source.freshness = freshness

        let explicitTimestamp = decode(#"{"state":"Fresh","sampledAt":"1970-01-01T00:16:10Z","age":"5s","pending":2}"#, source: source)
        XCTAssertEqual(explicitTimestamp.sampledAt, now.addingTimeInterval(-30))

        let fallbackAge = decode(#"{"state":"Fresh","sampledAt":"not-a-date","age":"5s","pending":2}"#, source: source)
        XCTAssertEqual(fallbackAge.sampledAt, now.addingTimeInterval(-5))

        let missingTimestamp = decode(#"{"state":"Fresh","age":"5s","pending":2}"#, source: source)
        XCTAssertEqual(missingTimestamp.sampledAt, now.addingTimeInterval(-5))
    }

    func testNoFreshnessAllMissingFieldsKeepNilIssueAndDoNotFabricateZero() {
        var source = OperationalSource.sampleStats
        source.freshness = nil
        let snapshot = decode(#"{"error":"Credential required"}"#, source: source)
        XCTAssertNil(snapshot.issue)
        XCTAssertNil(snapshot.sampledAt)
        XCTAssertEqual(values(snapshot), [.missing, .missing, .missing, .missing])
        XCTAssertEqual(snapshot.fieldNotices.count, 4)
    }
}
