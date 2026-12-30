import XCTest
@testable import DashboardCore

final class HostSearchTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")

    private func host(_ name: String, status: String = "up") -> HostSnapshot {
        HostSnapshot(id: name, name: name, status: status, sampledAt: nil, cpu: nil, memory: nil, disk: nil, bytesPerSecond: nil, history: [])
    }

    private func names(_ hosts: [HostSnapshot], query: String = "", needsAttentionOnly: Bool = false) -> [String] {
        hosts.filtered(searchQuery: query, needsAttentionOnly: needsAttentionOnly, locale: locale).map(\.name)
    }

    func testEmptyOrBlankQueryMatchesEverything() {
        let hosts = [host("Server"), host("Workstation", status: "down")]
        for query in ["", "   ", "\n\t"] {
            XCTAssertEqual(names(hosts, query: query), ["Server", "Workstation"], "query: \(query.debugDescription)")
        }
    }

    func testSearchIgnoresCaseAccentsAndSurroundingSpace() {
        XCTAssertTrue(host("Mac MINI").matches(searchQuery: "mini", locale: locale))
        XCTAssertTrue(host("mac mini").matches(searchQuery: "  MINI ", locale: locale))
        XCTAssertTrue(host("Café").matches(searchQuery: "cafe", locale: locale))
        XCTAssertTrue(host("cafe").matches(searchQuery: "CAFÉ", locale: locale))
    }

    func testTurkishLocaleStillFindsPlainLetterI() {
        XCTAssertTrue(host("MINI").matches(searchQuery: "mini", locale: Locale(identifier: "tr_TR")))
    }

    func testEveryWordMustMatchInAnyOrder() {
        let hosts = [host("Studio Mac"), host("Studio NAS"), host("Office Mac")]
        XCTAssertEqual(names(hosts, query: "mac  studio"), ["Studio Mac"])
        XCTAssertEqual(names(hosts, query: "studio"), ["Studio Mac", "Studio NAS"])
        XCTAssertEqual(names(hosts, query: "studio office"), [])
    }

    func testStateWordMatchesAloneAndWithAName() {
        let hosts = [host("NAS", status: "paused"), host("Router", status: "paused"), host("Server"), host("Printer", status: "down")]
        XCTAssertEqual(names(hosts, query: "paused"), ["NAS", "Router"])
        XCTAssertEqual(names(hosts, query: "PAUS router"), ["Router"])
        XCTAssertEqual(names(hosts, query: "down"), ["Printer"])
    }

    func testStateMatchesOnlyFromItsStart() {
        let hosts = [host("Server"), host("Proxmox")]
        XCTAssertEqual(names(hosts, query: "p"), ["Proxmox"], "The p in Up must not match every healthy computer")
        XCTAssertEqual(names(hosts, query: "up"), ["Server", "Proxmox"])
    }

    func testNameMatchesAnywhereInsideAWord() {
        let hosts = [host("Server"), host("Workstation", status: "down")]
        XCTAssertEqual(names(hosts, query: "erv"), ["Server"])
        XCTAssertEqual(names(hosts, query: "station"), ["Workstation"])
        XCTAssertEqual(names(hosts, query: "own"), [], "The state only matches from its start")
    }

    func testNeedsAttentionKeepsEveryStateButUp() {
        let hosts = [
            host("a", status: "up"), host("b", status: "down"), host("c", status: "paused"),
            host("d", status: "pending"), host("e", status: "something new")
        ]
        XCTAssertEqual(names(hosts, needsAttentionOnly: true), ["b", "c", "d", "e"])
        XCTAssertEqual(names([host("a")], needsAttentionOnly: true), [])
    }

    func testNeedsAttentionCombinesWithTheQuery() {
        let hosts = [host("Studio Mac"), host("Studio NAS", status: "down"), host("Office NAS", status: "down")]
        XCTAssertEqual(names(hosts, query: "studio", needsAttentionOnly: true), ["Studio NAS"])
    }

    func testResultsKeepHubOrder() {
        let hosts = [host("node-3"), host("node-1", status: "down"), host("other"), host("node-2")]
        XCTAssertEqual(names(hosts, query: "node"), ["node-3", "node-1", "node-2"])
    }

    func testNoMatchReturnsNothing() {
        XCTAssertEqual(names([host("Server"), host("Workstation")], query: "printer"), [])
    }
}
