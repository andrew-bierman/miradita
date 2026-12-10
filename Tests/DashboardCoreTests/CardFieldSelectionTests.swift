import Foundation
import XCTest
@testable import DashboardCore

final class CardFieldSelectionTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    private func card(_ type: String = "statistics", keys: [String]? = nil, labels: [String: String]? = nil) -> DashboardConfiguration.Card {
        .init(id: "card", type: type, title: "Mine", binding: .init(source: "configured", fieldKeys: keys, fieldLabels: labels), density: .detailed, size: .large)
    }
    private func snapshot(_ value: WidgetValue) -> WidgetSnapshot {
        .init(config: .init(id: "configured", title: "Source", family: value.family, source: "fixture", provenance: .fixture), value: value, sampledAt: Date(timeIntervalSince1970: 50))
    }
    private func source(_ type: OperationalSource.Presentation = .statistics) -> OperationalSource {
        .init(id: "configured", title: "Source", presentation: type, endpoint: URL(string: "https://example.invalid/data")!, fields: [
            .init(key: "waiting", label: "Waiting", kind: .number), .init(key: "running", label: "Running", kind: .number)
        ])
    }

    func testCatalogUsesConfiguredObservedAndRetainedIdentitiesWithoutInventingRows() throws {
        let saved = card(keys: ["gone", "waiting"], labels: ["gone": "My absent row"])
        let beforeSnapshot = try XCTUnwrap(CardFieldSelection.catalog(card: saved, source: source(), snapshot: nil))
        XCTAssertEqual(beforeSnapshot, [
            .init(id: "waiting", label: "Waiting", isAvailable: true),
            .init(id: "running", label: "Running", isAvailable: true),
            .init(id: "gone", label: "gone", isAvailable: false)
        ])
        let actual = try XCTUnwrap(CardFieldSelection.catalog(card: saved, source: source(), snapshot: snapshot(.statistics([
            .init(id: "waiting", label: "Observed waiting", value: .number(0), unit: "jobs"),
            .init(id: "dynamic", label: "Dynamic", value: .text("actual"), unit: "")
        ]))))
        XCTAssertEqual(actual.map(\.id), ["waiting", "running", "dynamic", "gone"])
        XCTAssertEqual(actual.map(\.isAvailable), [true, true, true, false])
        XCTAssertEqual(actual.map(\.label), ["Waiting", "Running", "Dynamic", "gone"])
        let labelOnly = card(labels: ["offline": "My label"])
        XCTAssertEqual(CardFieldSelection.catalog(card: labelOnly, source: nil, snapshot: nil), [.init(id: "offline", label: "offline", isAvailable: false)])
        XCTAssertEqual(saved.binding.fieldLabels, ["gone": "My absent row"])
    }

    func testObservedCatalogSupportsAllFiveFamiliesAndRejectsAmbiguousOrUnusableIDs() throws {
        let values: [WidgetValue] = [
            .statistics([.init(id: "row", label: "Row", value: .number(0), unit: "")]),
            .list([.init(id: "row", title: "Row", detail: "detail", state: "ready")]),
            .health([.init(id: "row", title: "Row", detail: "detail", state: .healthy)]),
            .gauges([.init(id: "row", title: "Row", value: 0, unit: "", minimum: -1, maximum: 1)]),
            .timeSeries([.init(id: "row", title: "Row", unit: "", points: [])])
        ]
        for value in values {
            XCTAssertEqual(CardFieldSelection.catalog(card: card(value.family.rawValue), source: nil, snapshot: snapshot(value)), [.init(id: "row", label: "Row", isAvailable: true)])
        }
        let duplicate: WidgetValue = .list([
            .init(id: "same", title: "First", detail: "", state: ""),
            .init(id: "same", title: "Second", detail: "", state: "")
        ])
        XCTAssertNil(CardFieldSelection.catalog(card: card("list"), source: nil, snapshot: snapshot(duplicate)))
        var duplicateSource = source(); duplicateSource.fields[1].key = "waiting"
        XCTAssertNil(CardFieldSelection.catalog(card: card(), source: duplicateSource, snapshot: nil))
        for id in ["", "  ", String(repeating: "x", count: 121)] {
            XCTAssertNil(CardFieldSelection.catalog(card: card("health"), source: nil, snapshot: snapshot(.health([.init(id: id, title: "Row", detail: "", state: .healthy)]))))
        }
        XCTAssertNil(CardFieldSelection.catalog(card: card("hosts"), source: nil, snapshot: nil))
        XCTAssertNil(CardFieldSelection.catalog(card: card("future"), source: nil, snapshot: nil))
        XCTAssertNil(CardFieldSelection.catalog(card: card(), source: source(.list), snapshot: nil))
        XCTAssertNil(CardFieldSelection.catalog(card: card(), source: nil, snapshot: snapshot(.unsupported("No provider"))))
        XCTAssertNil(CardFieldSelection.catalog(card: card(keys: ["same", "same"]), source: nil, snapshot: nil))
    }

    func testInheritedLabelEditAndResetKeepFutureRowsAndSourceLabelsIndependent() throws {
        let saved = card()
        let originalSource = source()
        let options = try XCTUnwrap(CardFieldSelection.catalog(card: saved, source: originalSource, snapshot: nil))
        var selection = CardFieldSelection(binding: saved.binding)
        XCTAssertFalse(selection.move(key: "waiting", by: 1))
        XCTAssertFalse(selection.remove(key: "waiting"))
        XCTAssertTrue(selection.setLabel("My queue", for: "waiting", options: options))
        XCTAssertNil(selection.fieldKeys)
        let changed = try selection.applying(to: saved)
        XCTAssertNil(changed.binding.fieldKeys)
        XCTAssertEqual(changed.binding.fieldLabels, ["waiting": "My queue"])
        XCTAssertEqual(changed.id, "card")
        XCTAssertEqual(changed.title, "Mine")
        XCTAssertEqual(changed.size, .large)
        XCTAssertEqual(changed.density, .detailed)
        XCTAssertEqual(originalSource.fields.map(\.label), ["Waiting", "Running"])
        XCTAssertNil(saved.binding.fieldLabels)
        let refreshed: WidgetValue = .statistics([
            .init(id: "waiting", label: "Upstream waiting", value: .number(0), unit: "jobs"),
            .init(id: "new", label: "New observation", value: .number(8), unit: "jobs")
        ])
        guard case .statistics(let edited) = selection.project(refreshed, locale: locale) else { return XCTFail("Expected statistics") }
        XCTAssertEqual(edited.map(\.id), ["waiting", "new"])
        XCTAssertEqual(edited.map(\.label), ["My queue", "New observation"])
        XCTAssertEqual(edited.map(\.value), [.number(0), .number(8)])
        XCTAssertTrue(selection.setLabel(nil, for: "waiting", options: options))
        XCTAssertNil(selection.fieldLabels)
        XCTAssertNil(selection.fieldKeys)
        guard case .statistics(let reset) = selection.project(refreshed, locale: locale) else { return XCTFail("Expected statistics") }
        XCTAssertEqual(reset.map(\.label), ["Upstream waiting", "New observation"])
    }

    func testExplicitSelectionReordersRemovesAddsAndRetainsUnavailableLabelsUntilRemoval() throws {
        let saved = card(keys: ["gone", "waiting"], labels: ["gone": "Offline", "waiting": "Queue"])
        let options = try XCTUnwrap(CardFieldSelection.catalog(card: saved, source: source(), snapshot: nil))
        var selection = CardFieldSelection(binding: saved.binding)
        XCTAssertTrue(selection.move(key: "waiting", by: -1))
        XCTAssertEqual(selection.fieldKeys, ["waiting", "gone"])
        XCTAssertEqual(selection.fieldLabels, ["gone": "Offline", "waiting": "Queue"])
        XCTAssertFalse(selection.move(key: "waiting", by: -1))
        XCTAssertFalse(selection.move(key: "gone", by: Int.max))
        XCTAssertFalse(selection.add(key: "unknown", options: options))
        XCTAssertFalse(selection.add(key: "waiting", options: options))
        XCTAssertTrue(selection.add(key: "running", options: options))
        XCTAssertTrue(selection.remove(key: "gone"))
        XCTAssertEqual(selection.fieldKeys, ["waiting", "running"])
        XCTAssertEqual(selection.fieldLabels, ["waiting": "Queue"])
        XCTAssertFalse(selection.setLabel("Detached", for: "gone", options: options))
        XCTAssertTrue(selection.setLabel(nil, for: "waiting", options: options))
        XCTAssertNil(selection.fieldLabels)
        XCTAssertEqual(selection.fieldKeys, ["waiting", "running"])
        XCTAssertTrue(selection.remove(key: "waiting"))
        XCTAssertTrue(selection.remove(key: "running"))
        XCTAssertEqual(selection.fieldKeys, [])
        XCTAssertFalse(selection.remove(key: "running"))
        selection.useAllFields()
        XCTAssertNil(selection.fieldKeys)
        selection.useExplicitSelection(options: options)
        XCTAssertEqual(selection.fieldKeys, ["waiting", "running", "gone"])
        selection.useExplicitSelection(options: [])
        XCTAssertEqual(selection.fieldKeys, ["waiting", "running", "gone"], "A repeated transition cannot reset an existing custom order")
    }

    func testSelectionBoundsRejectInvalidEditsWithoutPartialChanges() throws {
        let options = (0..<33).map { CardFieldSelection.Option(id: "f\($0)", label: "F\($0)", isAvailable: true) }
        var selection = CardFieldSelection(binding: card().binding)
        selection.useExplicitSelection(options: Array(options.prefix(32)))
        XCTAssertEqual(selection.fieldKeys?.count, 32)
        XCTAssertFalse(selection.add(key: "f32", options: options))
        XCTAssertFalse(selection.setLabel(String(repeating: "x", count: 121), for: "f0", options: options))
        XCTAssertNil(selection.fieldLabels)
        let duplicate = [options[0], options[0]]
        XCTAssertFalse(selection.setLabel("Invalid choice", for: "f0", options: duplicate))
        for option in options.prefix(32) { XCTAssertTrue(selection.setLabel("Mine", for: option.id, options: options)) }
        selection.useAllFields()
        XCTAssertFalse(selection.setLabel("Overflow", for: "f32", options: options))
        XCTAssertNil(selection.fieldKeys)
        XCTAssertEqual(selection.fieldLabels?.count, 32)
        let invalid = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["duplicate", "duplicate"]))
        XCTAssertThrowsError(try invalid.applying(to: card()))
        let tooLong = CardFieldSelection(binding: .init(source: "configured", fieldLabels: ["a": String(repeating: "x", count: 121)]))
        XCTAssertThrowsError(try tooLong.applying(to: card()))
    }

    func testThirtyThreeObservedFieldsStayVisibleUntilUserChoosesWhichOneToRemove() throws {
        let observed = snapshot(.list((0..<33).map { .init(id: "row-\($0)", title: "Row \($0)", detail: "Observed", state: "Ready") }))
        let saved = card("list", labels: ["row-32": "My last row"])
        let options = try XCTUnwrap(CardFieldSelection.catalog(card: saved, source: nil, snapshot: observed))
        XCTAssertEqual(options.count, 33)
        var selection = CardFieldSelection(binding: saved.binding)
        selection.useExplicitSelection(options: options)
        XCTAssertEqual(selection.fieldKeys, (0..<33).map { "row-\($0)" })
        XCTAssertEqual(selection.fieldLabels, ["row-32": "My last row"])
        XCTAssertThrowsError(try selection.applying(to: saved))
        var editingCard = saved
        editingCard.binding.fieldKeys = selection.fieldKeys
        let refreshed = snapshot(.list([.init(id: "row-0", title: "Row 0", detail: "Refreshed", state: "Ready")]))
        let refreshedOptions = try XCTUnwrap(CardFieldSelection.catalog(card: editingCard, source: nil, snapshot: refreshed))
        XCTAssertEqual(refreshedOptions.count, 33)
        XCTAssertEqual(refreshedOptions.first?.id, "row-0")
        XCTAssertEqual(refreshedOptions.last?.id, "row-32")
        XCTAssertEqual(refreshedOptions.filter(\.isAvailable).map(\.id), ["row-0"])
        XCTAssertTrue(selection.remove(key: "row-4"))
        let result = try selection.applying(to: saved)
        XCTAssertEqual(result.binding.fieldKeys, (0..<33).filter { $0 != 4 }.map { "row-\($0)" })
        XCTAssertEqual(result.binding.fieldLabels, ["row-32": "My last row"])
        let restored = try DashboardConfiguration.decode(DashboardConfiguration(title: "Selected", cards: [result]).encoded())
        XCTAssertEqual(restored.cards[0].binding.fieldKeys?.count, 32)
        XCTAssertEqual(restored.cards[0].binding.fieldKeys?.last, "row-32")
    }

    func testStatisticsProjectionPreservesZeroMissingBooleanTextAndUnits() {
        let selection = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["missing", "zero", "flag", "text"], fieldLabels: ["missing": "Offline", "zero": "My zero"]))
        let value: WidgetValue = .statistics([
            .init(id: "zero", label: "Zero", value: .number(0), unit: "jobs"),
            .init(id: "text", label: "Text", value: .text("retained"), unit: ""),
            .init(id: "flag", label: "Flag", value: .boolean(false), unit: ""),
            .init(id: "hidden", label: "Hidden", value: .number(99), unit: "%")
        ])
        guard case .statistics(let rows) = selection.project(value, locale: locale) else { return XCTFail("Expected statistics") }
        XCTAssertEqual(rows.map(\.id), ["missing", "zero", "flag", "text"])
        XCTAssertEqual(rows.map(\.label), ["Offline", "My zero", "Flag", "Text"])
        XCTAssertEqual(rows.map(\.value), [.missing, .number(0), .boolean(false), .text("retained")])
        XCTAssertEqual(rows.map(\.unit), ["", "jobs", "", ""])
    }

    func testListProjectionPreservesStatesDetailsAndUnavailableIdentity() {
        let selection = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["missing", "live"], fieldLabels: ["live": "My task"]))
        guard case .list(let rows) = selection.project(.list([.init(id: "live", title: "Source task", detail: "Last observed detail", state: "Paused")]), locale: locale) else { return XCTFail("Expected list") }
        XCTAssertEqual(rows.map(\.id), ["missing", "live"])
        XCTAssertEqual(rows.map(\.title), ["missing", "My task"])
        XCTAssertEqual(rows.map(\.detail), ["Field unavailable", "Last observed detail"])
        XCTAssertEqual(rows.map(\.state), ["Unknown", "Paused"])
    }

    func testHealthProjectionPreservesCriticalStateAndMissingIsUnknown() {
        let selection = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["live", "missing"], fieldLabels: ["missing": "Offline check"]))
        guard case .health(let rows) = selection.project(.health([.init(id: "live", title: "Actual check", detail: "Explicit failure", state: .critical)]), locale: locale) else { return XCTFail("Expected health") }
        XCTAssertEqual(rows.map(\.id), ["live", "missing"])
        XCTAssertEqual(rows.map(\.title), ["Actual check", "Offline check"])
        XCTAssertEqual(rows.map(\.detail), ["Explicit failure", "Field unavailable"])
        XCTAssertEqual(rows.map(\.state), [.critical, .unknown])
    }

    func testGaugeProjectionPreservesRangeOutOfRangeValuesZeroAndMissing() {
        let selection = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["over", "zero", "missing"], fieldLabels: ["over": "My reading"]))
        let value: WidgetValue = .gauges([
            .init(id: "zero", title: "Zero", value: 0, unit: "V", minimum: -10, maximum: 10),
            .init(id: "over", title: "Over", value: 150, unit: "%", minimum: 0, maximum: 100)
        ])
        guard case .gauges(let rows) = selection.project(value, locale: locale) else { return XCTFail("Expected gauges") }
        XCTAssertEqual(rows.map(\.id), ["over", "zero", "missing"])
        XCTAssertEqual(rows.map(\.title), ["My reading", "Zero", "missing"])
        XCTAssertEqual(rows.map(\.value), [150, 0, nil])
        XCTAssertEqual(rows.map(\.unit), ["%", "V", ""])
        XCTAssertEqual(rows.map(\.minimum), [0, -10, 0])
        XCTAssertEqual(rows.map(\.maximum), [100, 10, 1])
    }

    func testTimeSeriesProjectionPreservesActualPointDatesSegmentsAndGaps() {
        let selection = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["missing", "live"], fieldLabels: ["live": "My history"]))
        let value: WidgetValue = .timeSeries([.init(id: "live", title: "Source history", unit: "jobs/min", points: [
            .init(date: Date(timeIntervalSince1970: 10), value: 0, segment: 0),
            .init(date: Date(timeIntervalSince1970: 30), value: 6, segment: 2)
        ])])
        guard case .timeSeries(let rows) = selection.project(value, locale: locale) else { return XCTFail("Expected history") }
        XCTAssertEqual(rows.map(\.id), ["missing", "live"])
        XCTAssertEqual(rows.map(\.title), ["missing", "My history"])
        XCTAssertEqual(rows.map(\.unit), ["", "jobs/min"])
        XCTAssertTrue(rows[0].points.isEmpty)
        XCTAssertEqual(rows[1].points.map { $0.date.timeIntervalSince1970 }, [10, 30])
        XCTAssertEqual(rows[1].points.map(\.value), [0, 6])
        XCTAssertEqual(rows[1].points.map(\.segment), [0, 2])
    }

    func testEveryFamilyInheritsNewRowsWhileExplicitEmptyStaysEmpty() {
        let values: [WidgetValue] = [
            .statistics([.init(id: "old", label: "Old", value: .missing, unit: ""), .init(id: "new", label: "New", value: .number(0), unit: "")]),
            .list([.init(id: "old", title: "Old", detail: "", state: "unknown"), .init(id: "new", title: "New", detail: "actual", state: "ready")]),
            .health([.init(id: "old", title: "Old", detail: "", state: .unknown), .init(id: "new", title: "New", detail: "actual", state: .healthy)]),
            .gauges([.init(id: "old", title: "Old", value: nil, unit: "", minimum: 0, maximum: 1), .init(id: "new", title: "New", value: 0, unit: "", minimum: 0, maximum: 1)]),
            .timeSeries([.init(id: "old", title: "Old", unit: "", points: []), .init(id: "new", title: "New", unit: "", points: [.init(date: Date(timeIntervalSince1970: 1), value: 0)])])
        ]
        let inherited = CardFieldSelection(binding: .init(source: "configured", fieldLabels: ["old": "My old"]))
        let none = CardFieldSelection(binding: .init(source: "configured", fieldKeys: []))
        for value in values {
            let inheritedSnapshot = snapshot(inherited.project(value, locale: locale))
            let inheritedCatalog = CardFieldSelection.catalog(card: card(value.family.rawValue), source: nil, snapshot: inheritedSnapshot)
            XCTAssertEqual(inheritedCatalog?.map(\.id), ["old", "new"])
            XCTAssertEqual(inheritedCatalog?.map(\.label), ["My old", "New"])
            let emptySnapshot = snapshot(none.project(value, locale: locale))
            XCTAssertEqual(CardFieldSelection.catalog(card: card(value.family.rawValue), source: nil, snapshot: emptySnapshot), [])
        }
    }

    func testMissingRowReappearsWithItsValuesWithoutResettingSelectionOrLabel() {
        let selection = CardFieldSelection(binding: .init(source: "configured", fieldKeys: ["waiting"], fieldLabels: ["waiting": "My queue"]))
        guard case .statistics(let missing) = selection.project(.statistics([]), locale: locale) else { return XCTFail("Expected statistics") }
        XCTAssertEqual(missing.map(\.value), [.missing])
        XCTAssertEqual(missing.map(\.label), ["My queue"])
        let fresh: WidgetValue = .statistics([.init(id: "waiting", label: "Renamed source", value: .number(7), unit: "jobs")])
        guard case .statistics(let returned) = selection.project(fresh, locale: locale) else { return XCTFail("Expected statistics") }
        XCTAssertEqual(returned.map(\.id), ["waiting"])
        XCTAssertEqual(returned.map(\.label), ["My queue"])
        XCTAssertEqual(returned.map(\.value), [.number(7)])
        XCTAssertEqual(returned.map(\.unit), ["jobs"])
        XCTAssertEqual(selection.fieldKeys, ["waiting"])
    }

    func testMetricsAndUnsupportedValuesPassThrough() {
        let selection = CardFieldSelection(binding: .init(source: "configured", fieldKeys: []))
        guard case .unsupported(let message) = selection.project(.unsupported("Retained provider reason"), locale: locale) else { return XCTFail("Expected unsupported") }
        XCTAssertEqual(message, "Retained provider reason")
        let now = Date(timeIntervalSince1970: 50)
        let host = HostSnapshot(id: "host", name: "Actual host", status: "up", sampledAt: now, cpu: 0, memory: 5, disk: 8, bytesPerSecond: 12, history: [])
        guard case .metrics(let hosts) = selection.project(.metrics([host]), locale: locale) else { return XCTFail("Expected metrics") }
        XCTAssertEqual(hosts.map(\.id), ["host"])
        XCTAssertEqual(hosts.first?.cpu, 0)
        XCTAssertEqual(hosts.first?.sampledAt, now)
    }
}
