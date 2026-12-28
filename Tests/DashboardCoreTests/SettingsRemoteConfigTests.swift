import Foundation
import XCTest
@testable import DashboardCore

final class SettingsRemoteConfigTests: XCTestCase {
    func testReleaseSettingsCatalogOwnsStandardGroupsAndExcludesDeveloperTools() {
        let expected: [DashboardSettingsRouteID] = [
            .connection,
            .sources,
            .fields,
            .metrics,
            .layouts,
            .layout,
            .demo,
            .syncHistory,
            .advanced,
            .about,
        ]
        XCTAssertEqual(
            DashboardSettingsCatalog.visibleRoutes(for: .release, includeDeveloperRoutes: false),
            expected
        )
        XCTAssertEqual(
            DashboardSettingsCatalog.visibleRoutes(for: .release, includeDeveloperRoutes: true),
            expected,
            "Release policy must gate developer tools out even if debug route flag is set"
        )
        XCTAssertTrue(DashboardSettingsCatalog.allowsExampleBoard(for: .release))
        XCTAssertTrue(DashboardSettingsCatalog.allowsHomepageConfiguration(for: .release))
    }

    func testDevelopmentSettingsCatalogGatesDeveloperRouteBehindDebugFlag() {
        let withDebug = DashboardSettingsCatalog.visibleRoutes(for: .development, includeDeveloperRoutes: true)
        XCTAssertTrue(withDebug.contains(.syncHistory))
        XCTAssertTrue(withDebug.contains(.developer))

        let withoutDebug = DashboardSettingsCatalog.visibleRoutes(for: .development, includeDeveloperRoutes: false)
        XCTAssertTrue(withoutDebug.contains(.syncHistory))
        XCTAssertFalse(withoutDebug.contains(.developer))
    }

    func testRestrictedPolicyHidesDisabledCapabilitySettingsAndConfigurationControls() throws {
        let beszelOnly = try CapabilityPolicy(enabled: [.beszel])
        let beszelRoutes = DashboardSettingsCatalog.visibleRoutes(for: beszelOnly, includeDeveloperRoutes: true)
        XCTAssertEqual(beszelRoutes, [.connection, .metrics, .layouts, .layout, .advanced, .about])
        XCTAssertFalse(DashboardSettingsCatalog.allowsHomepageConfiguration(for: beszelOnly))
        XCTAssertFalse(DashboardSettingsCatalog.allowsExampleBoard(for: beszelOnly))

        let homepageOnly = try CapabilityPolicy(enabled: [.homepage])
        let homepageRoutes = DashboardSettingsCatalog.visibleRoutes(for: homepageOnly, includeDeveloperRoutes: true)
        XCTAssertEqual(homepageRoutes, [.sources, .fields, .layouts, .layout, .advanced, .about])
        XCTAssertTrue(DashboardSettingsCatalog.allowsHomepageConfiguration(for: homepageOnly))
        XCTAssertFalse(DashboardSettingsCatalog.allowsExampleBoard(for: homepageOnly))
    }

    func testDashboardFailureRoutesStayEmptyWhenHealthyAndActionableOnConnectionOrConfigErrors() {
        XCTAssertNil(DashboardFailureRoute.hostFailureRoute(hasError: false, needsSignIn: false))
        XCTAssertNil(DashboardFailureRoute.hostFailureRoute(hasError: false, needsSignIn: true))
        XCTAssertEqual(
            DashboardFailureRoute.hostFailureRoute(hasError: true, needsSignIn: true),
            .signInAgain
        )
        XCTAssertEqual(
            DashboardFailureRoute.hostFailureRoute(hasError: true, needsSignIn: false),
            .openSettings,
            "Non-auth connection failures must still surface an actionable route to Settings"
        )
        XCTAssertNil(DashboardFailureRoute.storedConfigurationFailureRoute(hasError: false))
        XCTAssertEqual(
            DashboardFailureRoute.storedConfigurationFailureRoute(hasError: true),
            .openSettings
        )
    }

    @MainActor func testInvalidDeploymentJSONReportsValidationErrorAndPreservesSavedSourcesAndCredentials() async throws {
        let suite = "settings-remote-invalid-deployment-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let deployment = DeploymentStore(defaults: defaults, arguments: [])
        XCTAssertTrue(deployment.apply(try DeploymentConfiguration.sample.encoded()))
        let storage = MemorySourceCredentialStore()
        let coordinator = SourceConnectionCoordinator(store: storage)
        let origin = try XCTUnwrap(URL(string: "https://dashboard.example.invalid"))
        let created = await coordinator.create(
            try SourceCredential(method: .bearer, secret: "synthetic-token"),
            origin: origin,
            remember: true,
            deployment: deployment,
            board: true,
            sourceIDs: [OperationalSource.sampleStats.id],
            expectedGeneration: deployment.generation
        )
        let reference = try XCTUnwrap(created)
        let savedBytes = defaults.data(forKey: DeploymentStore.storageKey)
        let savedGeneration = deployment.generation

        for invalidPayload in [#"{"version":2,"sources":[]}"#, "{" ] {
            let replaced = await coordinator.replaceDeployment(
                Data(invalidPayload.utf8),
                deployment: deployment,
                expectedGeneration: savedGeneration
            )
            XCTAssertFalse(replaced)
            XCTAssertEqual(
                coordinator.error,
                "Invalid deployment configuration. Check the version, endpoints and field mappings."
            )
            XCTAssertEqual(defaults.data(forKey: DeploymentStore.storageKey), savedBytes)
            XCTAssertEqual(deployment.generation, savedGeneration)
            XCTAssertNotNil(storage.load(reference))
        }
    }
}
