import XCTest
@testable import DashboardCore

final class UserDefaultsStorageBudgetTests: XCTestCase {
    func testAggregateBudgetIncludesOtherKeysAndReplacesOldValuesBeforeSizing() throws {
        let current: [String: Any] = ["other": Data(repeating: 1, count: 1_024), "replaced": Data(repeating: 2, count: 4_096)]
        XCTAssertThrowsError(try UserDefaultsStorageBudget.validate(current: current, setting: ["new": Data(repeating: 3, count: 1_024)], maximumBytes: 3_072))
        XCTAssertNoThrow(try UserDefaultsStorageBudget.validate(current: current, setting: ["replaced": "small"], maximumBytes: 3_072))
        XCTAssertNoThrow(try UserDefaultsStorageBudget.validate(current: current, setting: [:], removing: ["replaced"], maximumBytes: 3_072))
        XCTAssertEqual((current["replaced"] as? Data)?.count, 4_096)
    }

    func testExactSerializedBoundaryAndUnlimitedPlatformPolicy() throws {
        let values: [String: Any] = ["value": Data(repeating: 5, count: 1_024)]
        let count = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).count
        XCTAssertNoThrow(try UserDefaultsStorageBudget.validate(current: [:], setting: values, maximumBytes: count))
        XCTAssertThrowsError(try UserDefaultsStorageBudget.validate(current: [:], setting: values, maximumBytes: count - 1))
        XCTAssertNoThrow(try UserDefaultsStorageBudget.validate(current: [:], setting: ["large": Data(count: 2 * 1_024 * 1_024)], maximumBytes: nil))
        XCTAssertEqual(DashboardLayoutCollection.maximumLayouts, 16)
        XCTAssertEqual(DashboardLayoutCollection.maximumBytes, 8 * 1_024 * 1_024)
    }
}
