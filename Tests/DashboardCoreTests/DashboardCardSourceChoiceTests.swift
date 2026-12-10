import Foundation
import XCTest
@testable import DashboardCore

final class DashboardCardSourceChoiceTests: XCTestCase {
    func testDuplicateTitlesIncludeServiceGroupAndWidgetIndex() {
        let sources = [source(id: "queue-a", service: "Service A"), source(id: "queue-b", service: "Service B")]
        let choices = DashboardCardSourceChoice.available(sources: sources, hosts: [], policy: .release, family: "statistics")
        XCTAssertEqual(choices.map(\.title), ["Queue · Service A · Work · Widget 1", "Queue · Service B · Work · Widget 1"])
        XCTAssertEqual(choices.map(\.bindingSource), sources.map(\.id))
        XCTAssertEqual(choices.map { DashboardCardSourceChoice.choiceID(for: .init(id: "selected", type: $0.family, binding: .init(source: $0.bindingSource))) }, choices.map(\.id))
        XCTAssertEqual(sources.map(\.homepage), [.init(group: "Work", service: "Service A"), .init(group: "Work", service: "Service B")])
    }

    func testOtherwiseIdenticalContextsUseStableSourceIDOnlyForCollisions() {
        let sources = [source(id: "first", service: "Same"), source(id: "second", service: "Same"), source(id: "third", service: "Different")]
        let choices = DashboardCardSourceChoice.available(sources: sources, hosts: [], policy: .release, family: nil)
        XCTAssertEqual(choices.map(\.title), ["Queue · Same · Work · Widget 1 · first", "Queue · Same · Work · Widget 1 · second", "Queue · Different · Work · Widget 1"])
        XCTAssertEqual(DashboardCardSourceChoice.available(sources: sources.reversed(), hosts: [], policy: .release, family: nil).map(\.title), choices.reversed().map(\.title))
    }

    func testConfiguredBeszelAndDirectHostsHaveDistinctChoiceIdentities() {
        let configured = source(id: "beszel", service: "Queue")
        let choices = DashboardCardSourceChoice.available(sources: [configured], hosts: [host], policy: .release, family: nil)
        XCTAssertEqual(choices.map(\.id), ["configured:beszel", "direct:beszel:hosts"])
        XCTAssertEqual(Set(choices.map(\.id)).count, 2)
        XCTAssertEqual(choices.map(\.family), ["statistics", "hosts"])
        XCTAssertEqual(choices.map(\.bindingSource), ["beszel", "beszel"])
        let statistics = DashboardConfiguration.Card(id: "statistics", type: "statistics", binding: .init(source: "beszel"))
        let hosts = DashboardConfiguration.Card(id: "hosts", type: "hosts", binding: .init(source: "beszel"))
        XCTAssertEqual(DashboardCardSourceChoice.choiceID(for: statistics), choices[0].id)
        XCTAssertEqual(DashboardCardSourceChoice.choiceID(for: hosts), choices[1].id)
        XCTAssertEqual(DashboardCardSourceChoice.available(sources: [configured], hosts: [host], policy: .release, family: statistics.type).map(\.id), [choices[0].id])
        XCTAssertEqual(DashboardCardSourceChoice.available(sources: [configured], hosts: [host], policy: .release, family: hosts.type).map(\.id), [choices[1].id])
    }

    func testExistingHostChartHasDirectChoiceWithoutAddingChartToNewCardChoices() {
        let charts = DashboardCardSourceChoice.available(sources: [], hosts: [host], policy: .release, family: "hostChart")
        XCTAssertEqual(charts.map(\.family), ["hostChart"])
        XCTAssertEqual(charts.map(\.id), ["direct:beszel:hostChart"])
        let card = DashboardConfiguration.Card(id: "chart", type: "hostChart", binding: .init(source: "beszel", hostId: host.id))
        XCTAssertEqual(DashboardCardSourceChoice.choiceID(for: card), charts.first?.id)
        XCTAssertEqual(charts.first?.bindingSource, card.binding.source)
        XCTAssertEqual(DashboardCardSourceChoice.available(sources: [], hosts: [host], policy: .release, family: nil).map(\.family), ["hosts"])
    }

    func testUnavailableCapabilitiesAndUnloadedHostsDoNotInventChoices() throws {
        let disabled = try CapabilityPolicy(enabled: [])
        XCTAssertTrue(DashboardCardSourceChoice.available(sources: [source(id: "queue", service: "Queue")], hosts: [host], policy: disabled, family: nil).isEmpty)
        XCTAssertTrue(DashboardCardSourceChoice.available(sources: [], hosts: [], policy: .release, family: "hosts").isEmpty)
        XCTAssertTrue(DashboardCardSourceChoice.available(sources: [], hosts: [], policy: .release, family: "hostChart").isEmpty)
        XCTAssertTrue(DashboardCardSourceChoice.available(sources: [source(id: "queue", service: "Queue")], hosts: [host], policy: .release, family: "list").isEmpty)
        let unavailable = DashboardConfiguration.Card(id: "saved", type: "future", binding: .init(source: "retained"))
        XCTAssertEqual(DashboardCardSourceChoice.choiceID(for: unavailable), "configured:retained")
    }

    private func source(id: String, service: String) -> OperationalSource {
        .init(id: id, title: "Queue", presentation: .statistics, endpoint: URL(string: "https://example.invalid/status")!, fields: [.init(key: "waiting", label: "Waiting")], homepage: .init(group: "Work", service: service))
    }

    private var host: HostSnapshot {
        .init(id: "loaded-host", name: "Loaded computer", status: "up", sampledAt: nil, cpu: nil, memory: nil, disk: nil, bytesPerSecond: nil, history: [])
    }
}
