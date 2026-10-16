import XCTest
@testable import DashboardCore

final class DashboardLaunchConfigurationTests: XCTestCase {
    #if DEBUG
    @MainActor func testValidatedLaunchLayoutPersistsWithoutArgumentsAndPreservesOtherPreferences() throws {
        let suite = "dashboard-launch-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("preserve", forKey: "unrelated-preference")
        let json = String(decoding: try DashboardConfiguration.showcase.encoded(), as: UTF8.self)
        let store = ConfigurationStore(defaults: defaults, arguments: ["app", "--dashboard-json", json])
        XCTAssertEqual(store.configuration, .showcase)
        XCTAssertNil(store.error)
        XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).configuration, .showcase)
        XCTAssertEqual(defaults.string(forKey: "unrelated-preference"), "preserve")
    }
    @MainActor func testMalformedAndMissingLaunchJSONPreserveSavedBoardAndReportError() throws {
        let suite = "dashboard-launch-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = ConfigurationStore(defaults: defaults, arguments: [])
        XCTAssertTrue(original.apply(try DashboardConfiguration.showcase.encoded()))
        let saved = defaults.data(forKey: ConfigurationStore.storageKey)
        for arguments in [["app", "--dashboard-json", "private malformed data"],
                          ["app", "--dashboard-json"],
                          ["app", "--dashboard-json", #"{"version":1,"title":"Invalid","columns":99,"cards":[]}"#]] {
            let rejected = ConfigurationStore(defaults: defaults, arguments: arguments)
            XCTAssertEqual(rejected.configuration, .showcase)
            XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), saved)
            XCTAssertNotNil(rejected.error)
            XCTAssertFalse(rejected.error?.contains("private malformed data") ?? true)
        }
        XCTAssertEqual(ConfigurationStore(defaults: defaults, arguments: []).configuration, .showcase)
    }
    #else
    @MainActor func testReleaseIgnoresDashboardLaunchArgument() throws {
        let suite = "dashboard-launch-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let json = String(decoding: try DashboardConfiguration.showcase.encoded(), as: UTF8.self)
        let store = ConfigurationStore(defaults: defaults, arguments: ["app", "--dashboard-json", json])
        XCTAssertEqual(store.configuration, .standard)
        XCTAssertNil(defaults.data(forKey: ConfigurationStore.storageKey))
        XCTAssertNil(store.error)
    }
    #endif
}
