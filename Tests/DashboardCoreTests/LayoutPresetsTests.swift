import XCTest
@testable import DashboardCore

final class LayoutPresetsTests: XCTestCase {
    @MainActor private func isolated(_ body: (UserDefaults) throws -> Void) rethrows {
        let suite = "LayoutPresetsTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    func testAllPresetsValidateAndExposeExpectedDensityDefaults() throws {
        for preset in DashboardLayoutPreset.allCases {
            let validated = try preset.configuration.validated()
            let roundTripped = try DashboardConfiguration.decode(validated.encoded())
            XCTAssertEqual(roundTripped, validated)
            XCTAssertFalse(preset.title.isEmpty)
            XCTAssertFalse(preset.subtitle.isEmpty)
            XCTAssertFalse(preset.systemImage.isEmpty)
        }

        XCTAssertEqual(DashboardLayoutPreset.kitchenSink.configuration.columns, 2)
        XCTAssertEqual(DashboardLayoutPreset.kitchenSink.configuration.resolvedVisualDensity, .standard)
        XCTAssertTrue(DashboardLayoutPreset.kitchenSink.requiresHealthyDemo)

        XCTAssertEqual(DashboardLayoutPreset.opsWall.configuration.columns, 3)
        XCTAssertEqual(DashboardLayoutPreset.opsWall.configuration.resolvedVisualDensity, .compact)
        XCTAssertEqual(DashboardLayoutPreset.opsWall.configuration.orderedSections.count, 2)
        XCTAssertFalse(DashboardLayoutPreset.opsWall.requiresHealthyDemo)

        XCTAssertEqual(DashboardLayoutPreset.compactGrid.configuration.columns, 4)
        XCTAssertEqual(DashboardLayoutPreset.compactGrid.configuration.resolvedVisualDensity, .compact)
        XCTAssertEqual(DashboardLayoutPreset.compactGrid.configuration.cards.first?.presentationDensity, .compact)
        XCTAssertFalse(DashboardLayoutPreset.compactGrid.requiresHealthyDemo)

        XCTAssertEqual(DashboardLayoutPreset.focus.configuration.columns, 1)
        XCTAssertEqual(DashboardLayoutPreset.focus.configuration.resolvedVisualDensity, .comfortable)
        XCTAssertEqual(DashboardLayoutPreset.focus.configuration.cards.first?.presentationDensity, .detailed)
        XCTAssertFalse(DashboardLayoutPreset.focus.requiresHealthyDemo)
    }

    @MainActor func testCreatePresetUsesUniqueNamingAndIsolatesExistingLayouts() throws {
        try isolated { defaults in
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .development)
            let everydayID = store.activeLayoutID
            let customEveryday = DashboardConfiguration(
                title: "My Everyday",
                columns: 2,
                cards: [.init(id: "custom", type: "statistics", binding: .init(source: "live-source"))]
            )
            XCTAssertTrue(store.apply(try customEveryday.encoded()))

            XCTAssertTrue(store.createLayout(from: .opsWall))
            XCTAssertEqual(store.layouts.map(\.name), ["Everyday", "Ops Wall"])
            XCTAssertEqual(store.configuration, DashboardLayoutPreset.opsWall.configuration)

            XCTAssertEqual(store.suggestedName(for: .opsWall), "Ops Wall 2")
            XCTAssertTrue(store.createLayout(from: .opsWall))
            XCTAssertEqual(store.layouts.map(\.name), ["Everyday", "Ops Wall", "Ops Wall 2"])

            // Case-insensitive collision avoidance for suggestedName
            XCTAssertTrue(store.createLayout(from: .focus, name: "focus"))
            XCTAssertEqual(store.suggestedName(for: .focus), "Focus 2")

            // Everyday remains untouched on disk and in memory
            XCTAssertTrue(store.selectLayout(id: everydayID))
            XCTAssertEqual(store.configuration, customEveryday)

            let restored = ConfigurationStore(defaults: defaults, arguments: [], policy: .development)
            XCTAssertEqual(restored.layouts.count, 4)
            XCTAssertEqual(restored.layouts.first { $0.id == everydayID }?.configuration, customEveryday)
        }
    }

    @MainActor func testKitchenSinkPresetRequiresHealthyDemoWhileNativePresetsRemainAvailable() throws {
        try isolated { defaults in
            let restrictedPolicy = try CapabilityPolicy(enabled: [.homepage, .beszel])
            let store = ConfigurationStore(defaults: defaults, arguments: [], policy: restrictedPolicy)
            let everydayID = store.activeLayoutID
            let before = defaults.dictionaryRepresentation() as NSDictionary

            XCTAssertFalse(store.createLayout(from: .kitchenSink))
            XCTAssertNotNil(store.error)
            XCTAssertEqual(store.activeLayoutID, everydayID)
            XCTAssertEqual(store.layouts.count, 1)
            XCTAssertEqual(defaults.dictionaryRepresentation() as NSDictionary, before)

            XCTAssertTrue(store.createLayout(from: .compactGrid))
            XCTAssertNil(store.error)
            XCTAssertEqual(store.layouts.map(\.name), ["Everyday", "Compact Grid"])
        }
    }
}
