import XCTest
@testable import DashboardCore

final class DashboardSyncTests: XCTestCase {
    private func makeLayouts() -> [NamedDashboardLayout] {
        [
            NamedDashboardLayout(
                id: "layout-home",
                name: "Home",
                configuration: DashboardConfiguration(
                    title: "Home",
                    columns: 2,
                    cards: [
                        .init(id: "hosts", type: "hosts", binding: .init(source: "beszel"))
                    ],
                    visualDensity: .comfortable
                )
            ),
            NamedDashboardLayout(
                id: "layout-ops",
                name: "Operations",
                configuration: DashboardConfiguration(
                    title: "Operations",
                    columns: 3,
                    cards: [
                        .init(id: "queue", type: "statistics", binding: .init(source: "ops-api"))
                    ],
                    visualDensity: .compact
                )
            )
        ]
    }

    private func makeDeployment() throws -> DeploymentConfiguration {
        let authRef = try SourceAuthorizationReference(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            origin: URL(string: "https://status.example.com")!,
            method: .bearer
        )
        let source = OperationalSource(
            id: "ops-api",
            title: "Operations API",
            presentation: .statistics,
            endpoint: URL(string: "https://status.example.com/api/summary")!,
            fields: [.init(key: "active_jobs", label: "Active jobs", kind: .count)],
            authorization: authRef
        )
        return DeploymentConfiguration(
            boardURL: URL(string: "https://status.example.com")!,
            sources: [source],
            boardAuthorization: authRef
        )
    }

    func testCapabilityPolicyEnablesSyncInReleaseAndGatesDisabledPolicy() throws {
        XCTAssertTrue(CapabilityPolicy.release.allows(.iCloudSync))
        XCTAssertTrue(CapabilityPolicy.development.allows(.iCloudSync))
        XCTAssertTrue(DashboardSyncCoordinator(policy: .release, store: InMemoryKeyValueSyncStore()).isEnabled)

        let disabledPolicy = try CapabilityPolicy(enabled: [.homepage, .beszel, .healthyDemo])
        XCTAssertFalse(disabledPolicy.allows(.iCloudSync))

        let store = InMemoryKeyValueSyncStore()
        let coordinator = DashboardSyncCoordinator(policy: disabledPolicy, store: store)
        XCTAssertFalse(coordinator.isEnabled)

        let payload = DashboardSyncPayload(
            revision: 1,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            originDeviceID: "apple-tv-living-room",
            layouts: makeLayouts(),
            deployment: try makeDeployment()
        )
        let localState = DashboardSyncLocalState(activeLayoutID: "layout-home", visualDensity: .comfortable)

        XCTAssertThrowsError(try coordinator.push(payload)) { error in
            guard case DashboardSyncError.featureUnavailable = error else {
                return XCTFail("Expected featureUnavailable, got \(error)")
            }
        }
        XCTAssertThrowsError(try coordinator.pull()) { error in
            guard case DashboardSyncError.featureUnavailable = error else {
                return XCTFail("Expected featureUnavailable, got \(error)")
            }
        }
        XCTAssertThrowsError(try coordinator.sync(local: payload, localState: localState)) { error in
            guard case DashboardSyncError.featureUnavailable = error else {
                return XCTFail("Expected featureUnavailable, got \(error)")
            }
        }
        XCTAssertNil(store.data(forKey: DashboardSyncCoordinator.defaultPayloadKey))
        XCTAssertEqual(store.synchronizeCount, 0)
    }

    func testPayloadRoundTripAndValidation() throws {
        let payload = DashboardSyncPayload(
            revision: 4,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_123.5),
            originDeviceID: "ipad-pro",
            layouts: makeLayouts(),
            deployment: try makeDeployment()
        )

        let encoded = try payload.encoded()
        let decoded = try DashboardSyncPayload.decode(encoded)
        XCTAssertEqual(decoded, payload)

        var badVersion = payload
        badVersion.version = 2
        XCTAssertThrowsError(try badVersion.validated()) { error in
            XCTAssertEqual(error as? DashboardSyncError, .unsupportedVersion(2))
        }

        var badRevision = payload
        badRevision.revision = -1
        XCTAssertThrowsError(try badRevision.validated()) { error in
            XCTAssertEqual(error as? DashboardSyncError, .invalid)
        }

        var emptyOrigin = payload
        emptyOrigin.originDeviceID = "   "
        XCTAssertThrowsError(try emptyOrigin.validated()) { error in
            XCTAssertEqual(error as? DashboardSyncError, .invalid)
        }
    }

    func testCredentialExclusionFromSyncPayload() throws {
        let deployment = try makeDeployment()
        let credStore = MemorySourceCredentialStore()
        let authRef = try XCTUnwrap(deployment.boardAuthorization)
        let secretToken = "super-secret-bearer-token-999"
        try credStore.save(SourceCredential(method: .bearer, secret: secretToken), for: authRef)

        let payload = DashboardSyncPayload(
            revision: 1,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            originDeviceID: "iphone-16",
            layouts: makeLayouts(),
            deployment: deployment
        )
        let data = try payload.encoded()
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains(secretToken))
        XCTAssertFalse(json.contains("activeLayoutID"))
        XCTAssertFalse(json.contains("columnsOverride"))

        let unsafeSource = OperationalSource(
            id: "unsafe",
            title: "Unsafe",
            presentation: .statistics,
            endpoint: URL(string: "https://admin:hunter2@status.example.com/api")!,
            fields: [.init(key: "count", label: "Count", kind: .count)]
        )
        let unsafePayload = DashboardSyncPayload(
            revision: 1,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            originDeviceID: "iphone-16",
            layouts: makeLayouts(),
            deployment: DeploymentConfiguration(sources: [unsafeSource])
        )
        XCTAssertThrowsError(try unsafePayload.validated())
    }

    func testDeviceLocalStateIsolationAcrossSync() throws {
        let store = InMemoryKeyValueSyncStore()
        let coordinator = DashboardSyncCoordinator(policy: .development, store: store)

        let layouts = makeLayouts()
        let localPayload = DashboardSyncPayload(
            revision: 1,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            originDeviceID: "apple-tv",
            layouts: layouts
        )
        let remotePayload = DashboardSyncPayload(
            revision: 2,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_050),
            originDeviceID: "iphone",
            layouts: layouts
        )
        store.set(try remotePayload.encoded(), forKey: DashboardSyncCoordinator.defaultPayloadKey)

        // Apple TV keeps its own active layout ("layout-ops") and density (.comfortable) even when iPhone's payload wins.
        let tvLocalState = DashboardSyncLocalState(
            activeLayoutID: "layout-ops",
            visualDensity: .comfortable,
            columnsOverride: 4
        )
        let outcome = try XCTUnwrap(try coordinator.sync(local: localPayload, localState: tvLocalState))
        XCTAssertEqual(outcome.source, .remote)
        XCTAssertEqual(outcome.payload, remotePayload)
        XCTAssertEqual(outcome.localState, tvLocalState)

        // If the active layout was deleted remotely, fall back to the first available layout while keeping density/columns.
        let prunedRemote = DashboardSyncPayload(
            revision: 3,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100),
            originDeviceID: "iphone",
            layouts: [layouts[0]]
        )
        store.set(try prunedRemote.encoded(), forKey: DashboardSyncCoordinator.defaultPayloadKey)
        let prunedOutcome = try XCTUnwrap(try coordinator.sync(local: localPayload, localState: tvLocalState))
        XCTAssertEqual(prunedOutcome.localState.activeLayoutID, "layout-home")
        XCTAssertEqual(prunedOutcome.localState.visualDensity, .comfortable)
        XCTAssertEqual(prunedOutcome.localState.columnsOverride, 4)
    }

    func testDeterministicConflictMerge() throws {
        let layouts = makeLayouts()
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        let olderRev = DashboardSyncPayload(
            revision: 1,
            updatedAt: baseDate.addingTimeInterval(500),
            originDeviceID: "device-z",
            layouts: layouts
        )
        let newerRev = DashboardSyncPayload(
            revision: 2,
            updatedAt: baseDate,
            originDeviceID: "device-a",
            layouts: [layouts[0]]
        )

        // Higher revision wins regardless of timestamp or device ID.
        XCTAssertEqual(olderRev.merged(with: newerRev), DashboardSyncMergeResult(payload: newerRev, source: .remote))
        XCTAssertEqual(newerRev.merged(with: olderRev), DashboardSyncMergeResult(payload: newerRev, source: .local))

        // Equal revision -> later timestamp wins.
        let earlierTime = DashboardSyncPayload(
            revision: 2,
            updatedAt: baseDate,
            originDeviceID: "device-z",
            layouts: layouts
        )
        let laterTime = DashboardSyncPayload(
            revision: 2,
            updatedAt: baseDate.addingTimeInterval(10),
            originDeviceID: "device-a",
            layouts: [layouts[1]]
        )
        XCTAssertEqual(earlierTime.merged(with: laterTime), DashboardSyncMergeResult(payload: laterTime, source: .remote))
        XCTAssertEqual(laterTime.merged(with: earlierTime), DashboardSyncMergeResult(payload: laterTime, source: .local))

        // Equal revision and timestamp -> deterministic originDeviceID tie-breaker.
        let deviceA = DashboardSyncPayload(
            revision: 2,
            updatedAt: baseDate,
            originDeviceID: "device-a",
            layouts: [layouts[0]]
        )
        let deviceB = DashboardSyncPayload(
            revision: 2,
            updatedAt: baseDate,
            originDeviceID: "device-b",
            layouts: [layouts[1]]
        )
        XCTAssertEqual(deviceA.merged(with: deviceB), DashboardSyncMergeResult(payload: deviceB, source: .remote))
        XCTAssertEqual(deviceB.merged(with: deviceA), DashboardSyncMergeResult(payload: deviceB, source: .local))

        // Identical payloads -> unchanged.
        XCTAssertEqual(deviceA.merged(with: deviceA), DashboardSyncMergeResult(payload: deviceA, source: .unchanged))

        // Coordinator pushes local when local wins.
        let store = InMemoryKeyValueSyncStore()
        let coordinator = DashboardSyncCoordinator(policy: .development, store: store)
        store.set(try olderRev.encoded(), forKey: DashboardSyncCoordinator.defaultPayloadKey)
        let outcome = try XCTUnwrap(try coordinator.sync(
            local: newerRev,
            localState: DashboardSyncLocalState(activeLayoutID: "layout-home")
        ))
        XCTAssertEqual(outcome.source, .local)
        XCTAssertEqual(try coordinator.pull(), newerRev)
        XCTAssertEqual(store.synchronizeCount, 1)
    }
}
