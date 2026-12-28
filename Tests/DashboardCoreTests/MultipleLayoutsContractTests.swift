import Foundation
import XCTest
@testable import DashboardCore

final class MultipleLayoutsContractTests: XCTestCase {
    @MainActor func testEverydayAndKitchenSinkRemainIsolatedAcrossEditsSwitchesAndRelaunch() throws {
        let suite = "MultipleLayouts-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        let everyday = try DashboardConfiguration(
            title: "Everyday",
            columns: 2,
            cards: [.init(id: "hosts", type: "hosts", title: "Computers", binding: .init(source: "beszel"))],
            visualDensity: .comfortable
        ).validated()
        XCTAssertTrue(store.apply(try everyday.encoded()))
        let everydayID = store.activeLayoutID

        // Add Kitchen Sink preset as a separate named layout
        let kitchenSinkConfig = DashboardLayoutPreset.kitchenSink.configuration
        XCTAssertTrue(store.createLayout(name: "Kitchen Sink", configuration: kitchenSinkConfig))
        let kitchenSinkID = store.activeLayoutID
        XCTAssertNotEqual(kitchenSinkID, everydayID)
        XCTAssertEqual(store.layouts.count, 2)

        // Mutate Kitchen Sink without affecting Everyday
        var editedSink = store.configuration
        editedSink.title = "Kitchen Sink Modified"
        editedSink.columns = 4
        XCTAssertTrue(store.apply(try editedSink.encoded()))

        // Switch back to Everyday and verify it is untouched
        XCTAssertTrue(store.selectLayout(id: everydayID))
        XCTAssertEqual(store.configuration.title, "Everyday")
        XCTAssertEqual(store.configuration.columns, 2)
        XCTAssertEqual(store.configuration.resolvedVisualDensity, .comfortable)

        // Relaunch and verify both layouts and active selection persisted independently
        let relaunched = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        XCTAssertEqual(relaunched.activeLayoutID, everydayID)
        XCTAssertEqual(relaunched.configuration.title, "Everyday")
        XCTAssertEqual(relaunched.layouts.first(where: { $0.id == kitchenSinkID })?.configuration.columns, 4)

        // Switch to Kitchen Sink and delete it -> falls back cleanly to Everyday
        XCTAssertTrue(relaunched.selectLayout(id: kitchenSinkID))
        XCTAssertTrue(relaunched.deleteLayout(id: kitchenSinkID))
        XCTAssertEqual(relaunched.activeLayoutID, everydayID)
        XCTAssertEqual(relaunched.layouts.count, 1)
        XCTAssertEqual(relaunched.configuration.title, "Everyday")
    }
}
