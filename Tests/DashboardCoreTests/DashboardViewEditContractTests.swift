import Foundation
import XCTest
@testable import DashboardCore

final class DashboardViewEditContractTests: XCTestCase {
    @MainActor func testIdleTimerLeaseOnlyActiveInPassiveViewAndRestoresOnEditOrBackground() {
        var idleDisabled = false
        let lease = DashboardIdleTimerLease(read: { idleDisabled }, write: { idleDisabled = $0 })

        // Launch in .view + .active
        lease.update(active: true)
        XCTAssertTrue(idleDisabled)

        // Enter .edit -> releases idle timer lease
        lease.update(active: false)
        XCTAssertFalse(idleDisabled)

        // Return to .view + .active -> acquires again
        lease.update(active: true)
        XCTAssertTrue(idleDisabled)

        // Backgrounded -> releases
        lease.update(active: false)
        XCTAssertFalse(idleDisabled)
    }

    @MainActor func testSavedBoardAndDensitySurviveConfigurationRoundTripWithoutAdminDefaults() throws {
        let name = "ViewEditContract-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let store = ConfigurationStore(defaults: defaults, arguments: [])
        let custom = try DashboardConfiguration(
            title: "Living Room",
            columns: 3,
            cards: [
                .init(id: "hosts", type: "hosts", title: "Servers", binding: .init(source: "beszel")),
                .init(id: "stats", type: "statistics", title: "Queue", binding: .init(source: "custom:queue")),
            ],
            visualDensity: .comfortable
        ).validated()
        XCTAssertTrue(store.apply(try custom.encoded()))

        let relaunched = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertEqual(relaunched.configuration.title, "Living Room")
        XCTAssertEqual(relaunched.configuration.columns, 3)
        XCTAssertEqual(relaunched.configuration.visualDensity, .comfortable)
        XCTAssertEqual(relaunched.configuration.cards.map(\.id), ["hosts", "stats"])
    }
}
