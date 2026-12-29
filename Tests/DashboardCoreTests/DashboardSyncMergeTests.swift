import XCTest
@testable import DashboardCore

final class DashboardSyncMergeTests: XCTestCase {
    private func makeLayout(
        id: String,
        name: String,
        title: String? = nil,
        columns: Int = 2,
        visualDensity: DashboardConfiguration.VisualDensity? = .comfortable,
        screenPaging: Bool? = nil,
        cards: [DashboardConfiguration.Card] = [.init(id: "hosts", type: "hosts", binding: .init(source: "beszel"))]
    ) -> NamedDashboardLayout {
        NamedDashboardLayout(
            id: id,
            name: name,
            configuration: DashboardConfiguration(
                title: title ?? name,
                columns: columns,
                cards: cards,
                visualDensity: visualDensity,
                screenPaging: screenPaging
            )
        )
    }

    private func makeSource(
        id: String = "ops-api",
        title: String = "Operations API",
        endpoint: String = "https://status.example.com/api/summary",
        authID: String? = nil
    ) throws -> OperationalSource {
        let authRef: SourceAuthorizationReference?
        if let authID {
            authRef = try SourceAuthorizationReference(
                id: UUID(uuidString: authID)!,
                origin: URL(string: endpoint)!,
                method: .bearer
            )
        } else {
            authRef = nil
        }
        return OperationalSource(
            id: id,
            title: title,
            presentation: .statistics,
            endpoint: URL(string: endpoint)!,
            fields: [.init(key: "active_jobs", label: "Active jobs", kind: .count)],
            authorization: authRef
        )
    }

    func testSyncFingerprintIgnoresPresentationAndAuthorization() throws {
        let layoutA = makeLayout(id: "a", name: "Home", columns: 2, visualDensity: .comfortable, screenPaging: false)
        let layoutB = makeLayout(id: "b", name: "Home", columns: 4, visualDensity: .compact, screenPaging: true)
        XCTAssertEqual(try layoutA.syncFingerprint(), try layoutB.syncFingerprint())

        let sourceA = try makeSource(authID: "11111111-2222-3333-4444-555555555555")
        let sourceB = try makeSource(authID: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")
        XCTAssertEqual(try sourceA.syncFingerprint(), try sourceB.syncFingerprint())
    }

    func testKeepingPresentationAndAuthorizationPreserveDeviceSpecificFields() throws {
        let remoteLayout = makeLayout(id: "l1", name: "Remote Title", columns: 4, visualDensity: .compact, screenPaging: true)
        let localLayout = makeLayout(id: "l1", name: "Local Title", columns: 1, visualDensity: .comfortable, screenPaging: false)
        let mergedLayout = remoteLayout.keepingPresentation(of: localLayout)
        XCTAssertEqual(mergedLayout.name, "Remote Title")
        XCTAssertEqual(mergedLayout.configuration.columns, 1)
        XCTAssertEqual(mergedLayout.configuration.visualDensity, .comfortable)
        XCTAssertEqual(mergedLayout.configuration.screenPaging, false)

        let remoteSource = try makeSource(title: "Updated", endpoint: "https://status.example.com/v2", authID: nil)
        let localSource = try makeSource(
            title: "Old",
            endpoint: "https://status.example.com/v1",
            authID: "11111111-2222-3333-4444-555555555555"
        )
        let differentOriginSource = try makeSource(
            title: "Other",
            endpoint: "https://other.example.com/v1",
            authID: "22222222-2222-3333-4444-555555555555"
        )

        XCTAssertEqual(remoteSource.keepingAuthorization(of: localSource).authorization, localSource.authorization)
        XCTAssertNil(remoteSource.keepingAuthorization(of: differentOriginSource).authorization)
    }

    func testFirstMergeMatchesIdenticalLayoutsAndDropsUntouchedDefault() throws {
        let localHome = makeLayout(id: "local-home", name: "Home", columns: 1)
        let remoteHome = makeLayout(id: "remote-home", name: "Home", columns: 3)

        let firstMerge = try DashboardSyncMerge(
            localLayouts: [localHome],
            localDeployment: DeploymentConfiguration.empty,
            remoteLayouts: [remoteHome],
            remoteDeployment: DeploymentConfiguration.empty,
            base: .empty
        )
        XCTAssertEqual(firstMerge.renamedLayoutIDs, ["local-home": "remote-home"])
        XCTAssertEqual(firstMerge.sharedLayouts.map(\.id), ["remote-home"])
        XCTAssertFalse(firstMerge.displacesLocalContent)

        let untouchedLocal = NamedDashboardLayout(id: "default-local", name: "Everyday", configuration: .standard)
        XCTAssertTrue(untouchedLocal.isUntouchedDefault)
        let customRemote = makeLayout(id: "remote-custom", name: "Homelab")

        let defaultMerge = try DashboardSyncMerge(
            localLayouts: [untouchedLocal],
            localDeployment: DeploymentConfiguration.empty,
            remoteLayouts: [customRemote],
            remoteDeployment: DeploymentConfiguration.empty,
            base: .empty
        )
        XCTAssertEqual(defaultMerge.localLayouts.map(\.id), ["remote-custom"])
        XCTAssertTrue(defaultMerge.removals.isEmpty)
    }

    func testThreeWayMergeHandlesUniqueNamingConflictsRemovalsAndLastDashboardFallback() throws {
        let baseLayout = makeLayout(id: "shared-1", name: "Homelab", title: "Homelab")
        let baseSource = try makeSource(authID: "11111111-2222-3333-4444-555555555555")
        let baseDeployment = DeploymentConfiguration(
            boardURL: URL(string: "https://board.example.com"),
            sources: [baseSource]
        )
        let base = try DashboardSyncFingerprints(layouts: [baseLayout], deployment: baseDeployment)

        // Local adds a colliding name and edits boardURL; remote edits shared-1 concurrently.
        let localSharedEdit = makeLayout(id: "shared-1", name: "Homelab Local")
        let localAddition = makeLayout(id: "local-2", name: "Homelab Remote")
        let remoteSharedEdit = makeLayout(id: "shared-1", name: "Homelab Remote")

        let localDeployment = DeploymentConfiguration(
            boardURL: URL(string: "https://local-board.example.com"),
            sources: [baseSource]
        )
        let remoteDeployment = DeploymentConfiguration(
            boardURL: URL(string: "https://remote-board.example.com"),
            sources: [baseSource]
        )

        let merge = try DashboardSyncMerge(
            localLayouts: [localSharedEdit, localAddition],
            localDeployment: localDeployment,
            remoteLayouts: [remoteSharedEdit],
            remoteDeployment: remoteDeployment,
            base: base
        )
        XCTAssertTrue(merge.displacesLocalContent)
        XCTAssertEqual(merge.conflicts, ["Homelab Local", "Board endpoint"])
        XCTAssertEqual(merge.localLayouts.map(\.name), ["Homelab Remote", "Homelab Remote 2"])

        // Remote deletion records removal; deleting the last dashboard on both sides falls back to remote.
        let baseWithTwo = try DashboardSyncFingerprints(
            layouts: [baseLayout],
            deployment: baseDeployment
        )
        let removalMerge = try DashboardSyncMerge(
            localLayouts: [baseLayout],
            localDeployment: baseDeployment,
            remoteLayouts: [makeLayout(id: "other", name: "Other")],
            remoteDeployment: DeploymentConfiguration.empty,
            base: baseWithTwo
        )
        XCTAssertTrue(removalMerge.displacesLocalContent)
        XCTAssertEqual(removalMerge.removals, ["Homelab", "Operations API", "Board endpoint"])
    }

    func testAdoptingLayoutsAndDeploymentPreservesLocalPresentationAndCredentials() throws {
        let localLayout = makeLayout(id: "l1", name: "Local", columns: 1, visualDensity: .compact)
        let remoteLayout = makeLayout(id: "l1", name: "Remote", columns: 3, visualDensity: .comfortable)
        let adoptedLayouts = DashboardSyncMerge.adopting(layouts: [remoteLayout], over: [localLayout])
        XCTAssertEqual(adoptedLayouts.first?.name, "Remote")
        XCTAssertEqual(adoptedLayouts.first?.configuration.columns, 1)
        XCTAssertEqual(adoptedLayouts.first?.configuration.visualDensity, .compact)

        let localSource = try makeSource(authID: "11111111-2222-3333-4444-555555555555")
        let remoteSource = try makeSource(title: "New Title", authID: nil)
        let localAuth = try SourceAuthorizationReference(
            id: UUID(uuidString: "33333333-2222-3333-4444-555555555555")!,
            origin: URL(string: "https://board.example.com")!,
            method: .bearer
        )
        let localDep = DeploymentConfiguration(
            boardURL: URL(string: "https://board.example.com/a"),
            sources: [localSource],
            boardAuthorization: localAuth
        )
        let remoteDep = DeploymentConfiguration(
            boardURL: URL(string: "https://board.example.com/b"),
            sources: [remoteSource],
            boardAuthorization: nil
        )
        let adoptedDep = DashboardSyncMerge.adopting(deployment: remoteDep, over: localDep)
        XCTAssertEqual(adoptedDep.boardAuthorization, localAuth)
        XCTAssertEqual(adoptedDep.sources.first?.authorization, localSource.authorization)
        XCTAssertEqual(adoptedDep.sources.first?.title, "New Title")
    }
}
