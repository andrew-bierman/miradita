import SwiftUI
import XCTest
@testable import DashboardCore

final class GlassAndConfigurationPerfTests: XCTestCase {
    @MainActor
    func testDashboardGlassSurfaceModifierSupportsDefaultAndTintedOptions() {
        let untinted = DashboardGlassSurfaceModifier(in: Capsule())
        XCTAssertNil(untinted.tint)
        XCTAssertFalse(untinted.isInteractive)

        let tinted = DashboardGlassSurfaceModifier(
            in: RoundedRectangle(cornerRadius: 16, style: .continuous),
            isInteractive: true,
            includeLegacyRim: true,
            darkRim: false,
            tint: .teal
        )
        XCTAssertNotNil(tinted.tint)
        XCTAssertTrue(tinted.isInteractive)
        XCTAssertTrue(tinted.includeLegacyRim)
        XCTAssertFalse(tinted.darkRim)

        _ = Text("Metric").dashboardGlassSurface(in: Capsule(), interactive: true, tint: .blue)
    }

    func testCardSelectStatisticsFastPathsAndIndexedSelection() {
        let stats: [Statistic] = [
            .init(id: "a", label: "Alpha", value: .number(10), unit: "%"),
            .init(id: "b", label: "Beta", value: .number(20), unit: "ms"),
        ]

        let identityCard = DashboardConfiguration.Card(id: "c1", type: "statistics", binding: .init(source: "ops"))
        XCTAssertEqual(identityCard.selectStatistics(stats).map(\.label), ["Alpha", "Beta"])

        let relabelCard = DashboardConfiguration.Card(
            id: "c2",
            type: "statistics",
            binding: .init(source: "ops", fieldLabels: ["a": "Custom A"])
        )
        XCTAssertEqual(relabelCard.selectStatistics(stats).map(\.label), ["Custom A", "Beta"])

        let subsetCard = DashboardConfiguration.Card(
            id: "c3",
            type: "statistics",
            binding: .init(source: "ops", fieldKeys: ["b", "missing"], fieldLabels: ["b": "Latency"])
        )
        let projected = subsetCard.selectStatistics(stats)
        XCTAssertEqual(projected.map(\.id), ["b", "missing"])
        XCTAssertEqual(projected.map(\.label), ["Latency", "missing"])
        XCTAssertEqual(projected[1].value, .missing)
    }

    func testSectionChoiceLabelAndSinglePassValidation() throws {
        let config = try DashboardConfiguration(
            title: "Lab",
            columns: 2,
            cards: [
                .init(id: "c1", type: "hosts", title: "Nodes", binding: .init(source: "beszel")),
                .init(id: "c2", type: "list", title: "Jobs", binding: .init(source: "ops")),
                .init(id: "c3", type: "health", title: "Checks", binding: .init(source: "ops")),
            ],
            sections: [
                .init(id: "s1", title: "Unique", cardIDs: ["c1"]),
                .init(id: "s2", title: "Ops", cardIDs: ["c2"]),
                .init(id: "s3", title: "Ops", cardIDs: ["c3"]),
            ]
        ).validated()

        let sections = try XCTUnwrap(config.sections)
        XCTAssertEqual(config.sectionChoiceLabel(sections[0], locale: Locale(identifier: "en_US")), "Unique")
        XCTAssertEqual(config.sectionChoiceLabel(sections[1], locale: Locale(identifier: "en_US")), "Ops • Jobs")
        XCTAssertEqual(config.sectionChoiceLabel(sections[2], locale: Locale(identifier: "en_US")), "Ops • Checks")

        // Rejects duplicate section card references and fieldLabels outside fieldKeys
        let badSections = DashboardConfiguration(
            title: "Lab",
            columns: 2,
            cards: [.init(id: "c1", type: "hosts", binding: .init(source: "beszel"))],
            sections: [
                .init(id: "s1", title: "A", cardIDs: ["c1"]),
                .init(id: "s2", title: "B", cardIDs: ["c1"]),
            ]
        )
        XCTAssertThrowsError(try badSections.validated())

        let badLabels = DashboardConfiguration(
            title: "Lab",
            columns: 2,
            cards: [.init(id: "c1", type: "statistics", binding: .init(source: "ops", fieldKeys: ["a"], fieldLabels: ["b": "B"]))]
        )
        XCTAssertThrowsError(try badLabels.validated())
    }
}
