import XCTest
@testable import DashboardCore

final class SnapshotDiffTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_792_065_600)

    private func makeSnapshot(
        id: String,
        title: String = "Card",
        source: String = "demo:source",
        provenance: SourceProvenance = .fixture,
        value: WidgetValue = .statistics([Statistic(id: "s1", label: "Count", value: .number(1), unit: "")]),
        sampledAt: Date? = nil,
        issue: WidgetIssue? = nil,
        sourceIsStale: Bool = false
    ) -> WidgetSnapshot {
        WidgetSnapshot(
            config: WidgetConfig(id: id, title: title, family: value.family, source: source, provenance: provenance),
            value: value,
            sampledAt: sampledAt ?? baseDate,
            issue: issue,
            sourceIsStale: sourceIsStale
        )
    }

    func testEmptySnapshotDiffs() {
        let bothEmpty = SnapshotDiff.compute(from: [], to: [])
        XCTAssertFalse(bothEmpty.hasChanges)
        XCTAssertTrue(bothEmpty.inserted.isEmpty)
        XCTAssertTrue(bothEmpty.removed.isEmpty)
        XCTAssertTrue(bothEmpty.updated.isEmpty)
        XCTAssertTrue(bothEmpty.unchanged.isEmpty)

        let items = [makeSnapshot(id: "a"), makeSnapshot(id: "b")]
        let allInserted = SnapshotDiff.compute(from: [], to: items)
        XCTAssertTrue(allInserted.hasChanges)
        XCTAssertEqual(allInserted.inserted, ["a", "b"])
        XCTAssertTrue(allInserted.removed.isEmpty)
        XCTAssertTrue(allInserted.updated.isEmpty)
        XCTAssertTrue(allInserted.unchanged.isEmpty)

        let allRemoved = SnapshotDiff.compute(from: items, to: [])
        XCTAssertTrue(allRemoved.hasChanges)
        XCTAssertTrue(allRemoved.inserted.isEmpty)
        XCTAssertEqual(allRemoved.removed, ["a", "b"])
        XCTAssertTrue(allRemoved.updated.isEmpty)
        XCTAssertTrue(allRemoved.unchanged.isEmpty)
    }

    func testInsertionsRemovalsUpdatesAndUnchanged() {
        let previous = [
            makeSnapshot(id: "same"),
            makeSnapshot(id: "val-changed", value: .statistics([.init(id: "k", label: "K", value: .number(1), unit: "")])),
            makeSnapshot(id: "issue-changed", issue: nil),
            makeSnapshot(id: "prov-changed", provenance: .fixture),
            makeSnapshot(id: "time-changed", sampledAt: baseDate),
            makeSnapshot(id: "removed")
        ]

        let current = [
            makeSnapshot(id: "same"),
            makeSnapshot(id: "val-changed", value: .statistics([.init(id: "k", label: "K", value: .number(2), unit: "")])),
            makeSnapshot(id: "issue-changed", issue: .unavailable),
            makeSnapshot(id: "prov-changed", provenance: .live),
            makeSnapshot(id: "time-changed", sampledAt: baseDate.addingTimeInterval(60)),
            makeSnapshot(id: "inserted")
        ]

        let diff = SnapshotDiff.compute(from: previous, to: current)
        XCTAssertTrue(diff.hasChanges)
        XCTAssertEqual(diff.inserted, ["inserted"])
        XCTAssertEqual(diff.removed, ["removed"])
        XCTAssertEqual(diff.updated, ["val-changed", "issue-changed", "prov-changed", "time-changed"])
        XCTAssertEqual(diff.unchanged, ["same"])
    }

    func testDuplicateIDsResolveDeterministically() {
        let previous = [
            makeSnapshot(id: "dup", value: .unsupported("first")),
            makeSnapshot(id: "other"),
            makeSnapshot(id: "dup", value: .unsupported("latest"))
        ]
        let current = [
            makeSnapshot(id: "dup", value: .unsupported("stale")),
            makeSnapshot(id: "dup", value: .unsupported("latest")),
            makeSnapshot(id: "other")
        ]

        let diff = SnapshotDiff.compute(from: previous, to: current)
        XCTAssertFalse(diff.hasChanges)
        XCTAssertEqual(diff.unchanged, ["dup", "other"])

        let changedCurrent = [
            makeSnapshot(id: "dup", value: .unsupported("latest")),
            makeSnapshot(id: "dup", value: .unsupported("mutated")),
            makeSnapshot(id: "other")
        ]
        let changedDiff = SnapshotDiff.compute(from: previous, to: changedCurrent)
        XCTAssertTrue(changedDiff.hasChanges)
        XCTAssertEqual(changedDiff.updated, ["dup"])
        XCTAssertEqual(changedDiff.unchanged, ["other"])
    }

    func testLargeSnapshotDiffIsLinearAndAccurate() {
        let count = 2_000
        let previous = (0..<count).map { idx in
            makeSnapshot(
                id: "card-\(idx)",
                value: .statistics([.init(id: "m", label: "M", value: .number(Double(idx)), unit: "")])
            )
        }
        // Remove 0..<100, update 100..<200, keep 200..<2000, insert 2000..<2100.
        var current: [WidgetSnapshot] = []
        current.reserveCapacity(count)
        for idx in 100..<200 {
            current.append(makeSnapshot(
                id: "card-\(idx)",
                value: .statistics([.init(id: "m", label: "M", value: .number(Double(idx + 1)), unit: "")])
            ))
        }
        for idx in 200..<count {
            current.append(previous[idx])
        }
        for idx in count..<(count + 100) {
            current.append(makeSnapshot(id: "card-\(idx)"))
        }

        let start = DispatchTime.now().uptimeNanoseconds
        let diff = SnapshotDiff.compute(from: previous, to: current)
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0

        XCTAssertEqual(diff.removed.count, 100)
        XCTAssertEqual(diff.updated.count, 100)
        XCTAssertEqual(diff.unchanged.count, 1_800)
        XCTAssertEqual(diff.inserted.count, 100)
        XCTAssertLessThan(elapsedMs, 2_000.0, "O(N) diff of 2,000 snapshots should complete well under 2s")
    }

    func testConfigurationDiffTracksCardsAndSections() {
        let cardA = DashboardConfiguration.Card(id: "a", type: "statistics", binding: .init(source: "demo:a"))
        let cardB = DashboardConfiguration.Card(id: "b", type: "list", binding: .init(source: "demo:b"))
        let cardBUpdated = DashboardConfiguration.Card(id: "b", type: "list", title: "Updated B", binding: .init(source: "demo:b"))
        let cardC = DashboardConfiguration.Card(id: "c", type: "health", binding: .init(source: "demo:c"))

        let prev = DashboardConfiguration(
            title: "Board",
            columns: 2,
            cards: [cardA, cardB],
            sections: [.init(id: "s1", title: "First", cardIDs: ["a", "b"])]
        )
        let next = DashboardConfiguration(
            title: "Board",
            columns: 2,
            cards: [cardBUpdated, cardC],
            sections: [
                .init(id: "s1", title: "First", cardIDs: ["b"]),
                .init(id: "s2", title: "Second", cardIDs: ["c"])
            ]
        )

        let diff = DashboardConfigurationDiff.compute(from: prev, to: next)
        XCTAssertTrue(diff.hasChanges)
        XCTAssertEqual(diff.removedCards, ["a"])
        XCTAssertEqual(diff.updatedCards, ["b"])
        XCTAssertEqual(diff.insertedCards, ["c"])
        XCTAssertTrue(diff.unchangedCards.isEmpty)
        XCTAssertEqual(diff.updatedSections, ["s1"])
        XCTAssertEqual(diff.insertedSections, ["s2"])
        XCTAssertTrue(diff.removedSections.isEmpty)
    }

    func testPresetExportImportRoundTrip() throws {
        let config = DashboardConfiguration(
            title: "Ops Overview",
            columns: 3,
            cards: [
                .init(id: "c1", type: "statistics", title: "Queue", binding: .init(source: "demo:queue")),
                .init(id: "c2", type: "health", title: "Services", binding: .init(source: "demo:health"))
            ],
            sections: [
                .init(id: "main", title: "Main", cardIDs: ["c1", "c2"])
            ],
            visualDensity: .compact,
            screenPaging: true
        )
        let export = try MiraditaPresetExport(
            presetName: "Ops 3-Column",
            configuration: config,
            exportedAt: baseDate
        )
        let data = try export.encoded()
        let decoded = try MiraditaPresetExport.decode(data)

        XCTAssertEqual(decoded.schemaVersion, MiraditaPresetExport.currentSchemaVersion)
        XCTAssertEqual(decoded.presetName, "Ops 3-Column")
        XCTAssertEqual(decoded.exportedAt, baseDate)
        XCTAssertNil(decoded.configuration.importEvidence)
        XCTAssertEqual(decoded.configuration.title, "Ops Overview")
        XCTAssertEqual(decoded.configuration.columns, 3)
        XCTAssertEqual(decoded.configuration.cards.count, 2)
        XCTAssertEqual(decoded.configuration.sections?.count, 1)
    }

    func testPresetExportRejectsInvalidSchemasBoundsAndCredentials() throws {
        // Unsupported schema version
        XCTAssertThrowsError(try MiraditaPresetExport(presetName: "Bad", configuration: .standard, schemaVersion: 2)) { error in
            XCTAssertEqual(error as? PresetExportError, .unsupportedSchemaVersion(2))
        }

        // Empty preset name
        XCTAssertThrowsError(try MiraditaPresetExport(presetName: "   ", configuration: .standard)) { error in
            XCTAssertEqual(error as? PresetExportError, .emptyPresetName)
        }

        // Invalid column count
        let badColumns = DashboardConfiguration(title: "Bad", columns: 5, cards: DashboardConfiguration.standard.cards)
        XCTAssertThrowsError(try MiraditaPresetExport(presetName: "Bad Cols", configuration: badColumns)) { error in
            XCTAssertEqual(error as? PresetExportError, .invalidConfiguration)
        }

        // Too many cards (> 32)
        let tooManyCards = (0..<33).map {
            DashboardConfiguration.Card(id: "c-\($0)", type: "statistics", binding: .init(source: "demo:s"))
        }
        let overCardLimit = DashboardConfiguration(title: "Too Many", columns: 2, cards: tooManyCards)
        XCTAssertThrowsError(try MiraditaPresetExport(presetName: "Over Limit", configuration: overCardLimit)) { error in
            XCTAssertEqual(error as? PresetExportError, .invalidConfiguration)
        }

        // Credential-bearing URL userinfo
        let userInfoConfig = DashboardConfiguration(
            title: "Leak",
            columns: 2,
            cards: [.init(id: "c1", type: "statistics", binding: .init(source: "https://admin:hunter2@example.invalid/api"))]
        )
        XCTAssertThrowsError(try MiraditaPresetExport(presetName: "Userinfo", configuration: userInfoConfig)) { error in
            XCTAssertEqual(error as? PresetExportError, .containsCredentials)
        }

        // Token query parameter
        let tokenConfig = DashboardConfiguration(
            title: "Leak",
            columns: 2,
            cards: [.init(id: "c1", type: "statistics", binding: .init(source: "https://example.invalid/api?token=secret123"))]
        )
        XCTAssertThrowsError(try MiraditaPresetExport(presetName: "Token", configuration: tokenConfig)) { error in
            XCTAssertEqual(error as? PresetExportError, .containsCredentials)
        }

        // Decode invalid JSON & unsupported schemaVersion in JSON
        let badVersionJSON = Data(#"{"schemaVersion":99,"exportedAt":"2026-01-01T00:00:00Z","presetName":"Future","configuration":{"version":1,"title":"T","columns":2,"cards":[]}}"#.utf8)
        XCTAssertThrowsError(try MiraditaPresetExport.decode(badVersionJSON)) { error in
            XCTAssertEqual(error as? PresetExportError, .unsupportedSchemaVersion(99))
        }

        let malformedJSON = Data("not-json".utf8)
        XCTAssertThrowsError(try MiraditaPresetExport.decode(malformedJSON)) { error in
            XCTAssertEqual(error as? PresetExportError, .invalidConfiguration)
        }
    }
}
