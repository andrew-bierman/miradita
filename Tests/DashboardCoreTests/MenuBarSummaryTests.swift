import XCTest
@testable import DashboardCore

final class MenuBarSummaryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let english = Locale(identifier: "en_US")
    private func host(_ id: String, _ status: String = "up", age: TimeInterval = 30) -> HostSnapshot {
        HostSnapshot(id: id, name: "Computer \(id)", status: status, sampledAt: now.addingTimeInterval(-age),
                     cpu: 23, memory: 10, disk: 10, bytesPerSecond: 0, history: [])
    }
    private func summary(_ hosts: [HostSnapshot], _ sources: [AttentionSource] = [], needsSignIn: Bool = false, limit: Int = 8) -> MenuBarSummary {
        MenuBarSummary(report: Attention.evaluate(.init(hosts: hosts, sources: sources), now: now), hosts: hosts,
                       sources: sources, needsSignIn: needsSignIn, limit: limit, now: now, locale: english)
    }
    func testAllClearListsEveryComputer() {
        let result = summary([host("a")])
        XCTAssertEqual(result.headline, "All clear")
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertEqual(result.computers.map(\.detail), ["CPU 23%"])
    }
    func testProblemsComeFirstAndSourcesSayWhy() {
        let failed = AttentionSource(id: "s", title: "NAS", snapshot: WidgetSnapshot(
            config: .init(id: "s", title: "NAS", family: .list, source: "test"), value: .list([]), sampledAt: now, issue: .authentication))
        let result = summary([host("a"), host("b", "down")], [failed])
        XCTAssertEqual(result.headline, "Needs attention: 2")
        XCTAssertEqual(result.alerts.first?.title, "Computer b")
        XCTAssertEqual(result.sources.map(\.detail), ["Needs sign-in"])
    }
    func testLongListsAreCutAndCounted() {
        let result = summary((0..<11).map { host("\($0)") }, limit: 4)
        XCTAssertEqual(result.computers.count, 4)
        XCTAssertEqual(result.hiddenComputers, 7)
    }
    func testAnExpiredSignInNeverReadsAsCurrentOrClear() {
        let result = summary([host("a")], needsSignIn: true)
        XCTAssertEqual(result.headline, "Sign in to see your computers")
        XCTAssertEqual(result.computers.map(\.detail), ["Last known"])
    }
}
