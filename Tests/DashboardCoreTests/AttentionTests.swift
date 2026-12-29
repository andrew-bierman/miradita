import XCTest
@testable import DashboardCore

final class AttentionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func host(_ id: String, _ status: String = "up", age: TimeInterval = 30) -> HostSnapshot {
        HostSnapshot(id: id, name: "Computer \(id)", status: status, sampledAt: now.addingTimeInterval(-age),
                     cpu: 10, memory: 10, disk: 10, bytesPerSecond: 0, history: [])
    }
    private func alert(_ id: String, on host: String, _ name: String = "CPU", value: Double? = 88, age: TimeInterval = 600, endedAgo: TimeInterval? = nil) -> HubAlert {
        HubAlert(id: id, hostID: host, name: name, value: value, startedAt: now.addingTimeInterval(-age),
                 endedAt: endedAgo.map { now.addingTimeInterval(-$0) }, isActive: endedAgo == nil)
    }
    private func source(_ id: String, _ value: WidgetValue = .list([]), age: TimeInterval = 10, issue: WidgetIssue? = nil) -> AttentionSource {
        AttentionSource(id: id, title: "Source \(id)", snapshot: WidgetSnapshot(
            config: .init(id: id, title: id, family: value.family, source: "test"), value: value,
            sampledAt: now.addingTimeInterval(-age), issue: issue))
    }

    func testCurrentAndCompleteDataIsAllClear() {
        let report = Attention.evaluate(.init(hosts: [host("a"), host("b", "paused", age: 9_000)], sources: [source("s")]), now: now)
        XCTAssertTrue(report.isAllClear)
        XCTAssertFalse(report.hasAlertHistory)
    }
    func testOneFailedSourceIsNamedAndNeverAllClear() {
        let report = Attention.evaluate(.init(hosts: [host("a")], sources: [source("good"), source("bad", issue: .unavailable)]), now: now)
        XCTAssertFalse(report.isAllClear)
        XCTAssertEqual(report.active.map(\.title), ["Source bad"])
        XCTAssertEqual(report.gaps.map(\.subject), [.named("Source bad")])
    }
    func testIncompleteDataIsNeverAllClear() {
        let inputs: [AttentionInput] = [
            .init(hosts: [], hostsLoaded: false),
            .init(hosts: [host("a")], hostsInterrupted: true),
            .init(hosts: [host("a")], alertsUnavailable: true),
            .init(hosts: [host("a")], alertsLoaded: false),
            .init(hosts: [host("a", "pending")]),
            .init(hosts: [host("a", "new-state")]),
            .init(hosts: [], sources: [AttentionSource(id: "s", title: "S", snapshot: nil)]),
            .init(hosts: [], sources: [source("s", age: 900)]),
            .init(hosts: [], sources: [source("s", issue: .unsupported)]),
            .init(hosts: [], sources: [source("s", .health([.init(id: "x", title: "X", detail: "", state: .unknown)]))])
        ]
        for (index, input) in inputs.enumerated() {
            let report = Attention.evaluate(input, now: now)
            XCTAssertFalse(report.isAllClear, "Input \(index)")
            XCTAssertTrue(report.active.isEmpty, "Input \(index)")
            XCTAssertEqual(report.gaps.count, 1, "Input \(index)")
        }
    }
    func testMostSevereThenNewestFirst() {
        let checks = WidgetValue.health([.init(id: "w", title: "Backup", detail: "Late", state: .warning), .init(id: "c", title: "Array", detail: "Degraded", state: .critical)])
        let report = Attention.evaluate(.init(hosts: [host("a"), host("b", "down", age: 700), host("c", age: 400)],
            alerts: [alert("old", on: "a", age: 5_000), alert("new", on: "a", "Disk", age: 60)], sources: [source("s", checks)]), now: now)
        XCTAssertEqual(report.active.map(\.id), ["host-b", "source-s-c", "alert-new", "host-c", "alert-old", "source-s-w"])
        XCTAssertEqual(report.active[3].reason, .notReporting)
        XCTAssertEqual(report.active[1].reasonText(), "Array: Degraded")
    }
    func testStatusAlertAndDownComputerAreOneItem() {
        let report = Attention.evaluate(.init(hosts: [host("a", "down", age: 700)], alerts: [alert("s", on: "a", "Status", value: 0, age: 650)]), now: now)
        XCTAssertEqual(report.active.map(\.id), ["host-a"])
        XCTAssertEqual(report.active[0].startedAt, now.addingTimeInterval(-650), "Beszel knows when it started")
        // The alert can arrive just before the computer's own state changes.
        let early = Attention.evaluate(.init(hosts: [host("a")], alerts: [alert("s", on: "a", "Status")]), now: now)
        XCTAssertEqual(early.active.map(\.reason), [.down])
    }
    func testPausedComputerIsNeverAnItem() {
        let report = Attention.evaluate(.init(hosts: [host("a", "paused", age: 9_000)], alerts: [alert("s", on: "a", "Status"), alert("c", on: "a")]), now: now)
        XCTAssertTrue(report.active.isEmpty)
    }
    func testUnreachableHubIsOneGapAndKeepsWhatWasKnown() {
        let report = Attention.evaluate(.init(hosts: [host("a", age: 9_000), host("b", "down", age: 9_000)], hostsInterrupted: true,
                                              alerts: [alert("c", on: "a")], alertsUnavailable: true), now: now)
        XCTAssertEqual(report.active.map(\.id), ["host-b", "alert-c"])
        XCTAssertTrue(report.active.allSatisfy(\.isLastKnown))
        XCTAssertEqual(report.gaps.map(\.subject), [.computers, .alerts])
    }
    func testEndedAlertsAreRecentForAWeek() {
        let report = Attention.evaluate(.init(hosts: [host("a")], alerts: [
            alert("early", on: "a", age: 9_000, endedAgo: 8_000), alert("late", on: "a", age: 9_000, endedAgo: 100),
            alert("ancient", on: "a", age: 900_000, endedAgo: 800_000)]), now: now)
        XCTAssertEqual(report.recent.map(\.id), ["alert-late", "alert-early"])
        XCTAssertEqual(report.recent[0].endedAt, now.addingTimeInterval(-100))
        XCTAssertTrue(report.isAllClear)
    }
    func testAlertForAComputerNoLongerListedIsStillShown() {
        let report = Attention.evaluate(.init(hosts: [], alerts: [alert("x", on: "gone")]), now: now)
        XCTAssertEqual(report.active.map(\.id), ["alert-x"])
        XCTAssertNil(report.active[0].hostID)
    }
    func testReasonsUseBeszelsUnitsAndLeaveUnknownNamesAsSent() {
        let locale = Locale(identifier: "en_US")
        func text(_ name: String, _ value: Double?) -> String {
            Attention.evaluate(.init(hosts: [host("a")], alerts: [alert("x", on: "a", name, value: value)]), now: now).active[0].reasonText(locale: locale)
        }
        XCTAssertEqual(text("CPU", 88.25), "CPU 88.2%")
        XCTAssertEqual(text("Temperature", 71), "Temperature 71°C")
        XCTAssertEqual(text("LoadAvg5", 3.5), "LoadAvg5 3.5")
        XCTAssertEqual(text("Something new", 12), "Something new 12")
        XCTAssertEqual(text("CPU", nil), "CPU")
    }
    func testSampleComputersNeverGrowOld() async throws {
        for (scenario, count) in [(DemoScenario.healthy, 0), (.stale, 2), (.down, 1)] {
            let provider = FixtureProvider(scenario: scenario, now: now)
            let hosts = try await provider.fetch(), alerts = try await provider.alerts()
            let report = Attention.evaluate(.init(hosts: hosts, alerts: alerts, hostsAsOf: now), now: now.addingTimeInterval(3_600))
            XCTAssertEqual(report.active.count, count, scenario.rawValue)
            XCTAssertTrue(report.gaps.isEmpty)
        }
    }

    func testSourceThatNeedsSignInAndLastKnownChecksAreMarked() {
        let checks = WidgetValue.health([.init(id: "c", title: "Array", detail: "", state: .critical)])
        let report = Attention.evaluate(.init(hosts: [], sources: [source("s", checks, issue: .authentication), source("old", checks, age: 900)]), now: now)
        XCTAssertEqual(Set(report.active.map(\.id)), ["source-s", "source-s-c", "source-old-c"])
        XCTAssertEqual(report.active.first { $0.id == "source-s" }?.reason, .sourceSignIn)
        XCTAssertTrue(report.active.filter { $0.id != "source-s" }.allSatisfy(\.isLastKnown))
        XCTAssertEqual(report.gaps.map(\.cause), [.unreachable, .old])
    }
    func testStatusAlertFromAnEarlierReadIsLastKnown() {
        let report = Attention.evaluate(.init(hosts: [host("a")], alerts: [alert("s", on: "a", "Status")], alertsUnavailable: true), now: now)
        XCTAssertEqual(report.active.map(\.isLastKnown), [true])
    }

    private actor GatedAlerts: DashboardProvider {
        private var waiting: CheckedContinuation<Void, Never>?
        var isWaiting: Bool { waiting != nil }
        func answer() { waiting?.resume(); waiting = nil }
        func fetch() async throws -> [HostSnapshot] { try await FixtureProvider(now: Date()).fetch() }
        func alerts() async throws -> [HubAlert] {
            await withCheckedContinuation { waiting = $0 }
            return [HubAlert(id: "x", hostID: "fixture-0", name: "CPU", value: 90, startedAt: nil, isActive: true)]
        }
    }
    @MainActor func testComputersAloneNeverReadAllClearAndLateAlertsOfAnotherAccountAreDropped() async {
        let provider = GatedAlerts(), store = DashboardStore()
        func report() -> AttentionReport {
            Attention.evaluate(.init(hosts: store.hosts, hostsLoaded: store.lastSuccess != nil, alerts: store.alerts,
                                     alertsLoaded: store.alertsLoaded, alertsUnavailable: store.alertsUnavailable), now: Date())
        }
        store.use(provider, demo: false)
        let first = Task { await store.refresh() }
        while true { if store.hosts.count == 2, await provider.isWaiting { break }; await Task.yield() }
        XCTAssertEqual(store.hosts.count, 2)
        XCTAssertFalse(report().isAllClear, "The alerts have not been read yet")
        XCTAssertEqual(report().gaps.map(\.cause), [.notLoaded])
        await provider.answer(); await first.value
        XCTAssertEqual(report().active.map(\.id), ["alert-x"]); XCTAssertTrue(report().gaps.isEmpty)

        let second = Task { await store.refresh() }
        while !(await provider.isWaiting) { await Task.yield() }
        store.use(FixtureProvider(scenario: .empty), demo: false)
        await provider.answer(); await second.value
        XCTAssertTrue(store.alerts.isEmpty, "Another account must show none of the old alerts")
        XCTAssertFalse(store.alertsLoaded)
    }

    private actor AlertProvider: DashboardProvider {
        var fails = false
        func fail() { fails = true }
        func fetch() async throws -> [HostSnapshot] { try await FixtureProvider(now: Date()).fetch() }
        func alerts() async throws -> [HubAlert] {
            if fails { throw DashboardError.http(404) }
            return [HubAlert(id: "x", hostID: "fixture-0", name: "CPU", value: 90, startedAt: nil, isActive: true)]
        }
    }
    @MainActor func testFailedAlertReadKeepsEarlierAlertsAndNeverFailsTheRefresh() async {
        let provider = AlertProvider(), store = DashboardStore()
        store.use(provider, demo: false)
        await store.refresh()
        XCTAssertEqual(store.alerts.map(\.id), ["x"]); XCTAssertFalse(store.alertsUnavailable)
        await provider.fail()
        await store.refresh()
        XCTAssertNil(store.error); XCTAssertFalse(store.loading); XCTAssertEqual(store.hosts.count, 2)
        XCTAssertEqual(store.alerts.map(\.id), ["x"]); XCTAssertTrue(store.alertsUnavailable)
    }
    @MainActor func testRequiringSignInKeepsRealComputersAndDropsSampleOnes() async {
        let store = DashboardStore()
        await store.refresh()
        XCTAssertFalse(store.hosts.isEmpty)
        store.requireSignIn()
        XCTAssertTrue(store.hosts.isEmpty, "Sample computers must not stand in for real ones")
        XCTAssertTrue(store.needsSignIn); XCTAssertFalse(store.isDemo); XCTAssertNotNil(store.error)
        store.use(AlertProvider(), demo: false)
        await store.refresh()
        let seen = store.lastSuccess
        store.requireSignIn()
        XCTAssertEqual(store.hosts.count, 2); XCTAssertEqual(store.alerts.count, 1); XCTAssertEqual(store.lastSuccess, seen)
        await store.refresh()
        XCTAssertEqual(store.hosts.count, 2)
        store.use(FixtureProvider(scenario: .empty), demo: false)
        XCTAssertTrue(store.hosts.isEmpty, "Another account must show none of the old computers")
    }
}
