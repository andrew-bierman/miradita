import XCTest
@testable import DashboardCore

/// One device's copy of the key-value store. Sharing an instance models two online devices;
/// `deliver` models iCloud replacing a copy later.
private final class RecordingSyncStore: KeyValueSyncStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    private var writes: [String] = []
    var writtenKeys: [String] { lock.withLock { writes } }
    var contents: [String: Data] { lock.withLock { values } }

    func data(forKey key: String) -> Data? { lock.withLock { values[key] } }
    func set(_ data: Data?, forKey key: String) { lock.withLock { values[key] = data; writes.append(key) } }
    @discardableResult func synchronize() -> Bool { true }
    func replaceContents(_ contents: [String: Data]) { lock.withLock { values = contents } }
}

@MainActor private final class ManualChangeObserver: DashboardSyncChangeObserving {
    private(set) var startCount = 0
    private var handler: (@MainActor (DashboardSyncChange) -> Void)?
    var isActive: Bool { handler != nil }
    func start(_ handler: @escaping @MainActor (DashboardSyncChange) -> Void) { startCount += 1; self.handler = handler }
    func stop() { handler = nil }
    func send(_ change: DashboardSyncChange) { handler?(change) }
}

@MainActor private final class Device {
    let suite = "DashboardSyncEngineTests-" + UUID().uuidString
    let defaults: UserDefaults
    let cloud: RecordingSyncStore
    let configuration: ConfigurationStore
    let deployment: DeploymentStore
    let changes = ManualChangeObserver()
    let engine: DashboardSyncEngine

    init(cloud: RecordingSyncStore, name: String = "Device", policy: CapabilityPolicy = .development,
         freshInstall: Bool = false, prepare: (UserDefaults) -> Void = { _ in }) {
        defaults = UserDefaults(suiteName: suite)!
        prepare(defaults)
        self.cloud = cloud
        configuration = ConfigurationStore(defaults: defaults, arguments: [], policy: policy)
        deployment = DeploymentStore(defaults: defaults, arguments: [])
        engine = Self.makeEngine(cloud, defaults, configuration, deployment, changes, name, policy)
        // Most scenarios begin with sync off and turn it on at a chosen moment.
        if !freshInstall { engine.setEnabled(false) }
    }

    static func makeEngine(_ cloud: RecordingSyncStore, _ defaults: UserDefaults, _ configuration: ConfigurationStore,
                           _ deployment: DeploymentStore, _ changes: ManualChangeObserver, _ name: String,
                           _ policy: CapabilityPolicy) -> DashboardSyncEngine {
        DashboardSyncEngine(policy: policy, configuration: configuration, deployment: deployment, cloudStore: cloud,
                            deviceStore: UserDefaultsKeyValueSyncStore(defaults: defaults, storageBudgetBytes: nil),
                            changes: changes, deviceName: { name }, now: { Date(timeIntervalSince1970: 1_760_000_000) })
    }

    func tearDown() { defaults.removePersistentDomain(forName: suite) }

    var names: [String] { configuration.layouts.map(\.name) }
    func layout(_ name: String) throws -> NamedDashboardLayout {
        try XCTUnwrap(configuration.layouts.first { $0.name == name }, "Missing layout \(name) in \(names)")
    }
    func edit(_ name: String, _ change: (inout DashboardConfiguration) -> Void) throws {
        let previous = configuration.activeLayoutID
        XCTAssertTrue(configuration.selectLayout(id: try layout(name).id))
        var edited = configuration.configuration
        change(&edited)
        XCTAssertTrue(configuration.apply(try edited.encoded()))
        XCTAssertTrue(configuration.selectLayout(id: previous))
        engine.localConfigurationDidChange()
    }
    func add(_ name: String, title: String? = nil) {
        XCTAssertTrue(configuration.createLayout(name: name, configuration: .init(title: title ?? name, cards: [])))
        engine.localConfigurationDidChange()
    }
    func delete(_ name: String) throws {
        XCTAssertTrue(configuration.deleteLayout(id: try layout(name).id))
        engine.localConfigurationDidChange()
    }
    func use(_ value: DeploymentConfiguration) throws {
        XCTAssertTrue(deployment.apply(try value.encoded()))
        engine.localConfigurationDidChange()
    }
}

final class DashboardSyncEngineTests: XCTestCase {
    private let payloadKey = DashboardSyncCoordinator.defaultPayloadKey
    @MainActor private var devices: [Device] = []

    @MainActor private func device(_ cloud: RecordingSyncStore, _ name: String = "Device", policy: CapabilityPolicy = .development,
                        freshInstall: Bool = false, prepare: (UserDefaults) -> Void = { _ in }) -> Device {
        let device = Device(cloud: cloud, name: name, policy: policy, freshInstall: freshInstall, prepare: prepare)
        devices.append(device)
        return device
    }

    @MainActor private func finish() {
        devices.forEach { $0.tearDown() }
        devices = []
    }

    @MainActor private func payload(_ cloud: RecordingSyncStore) throws -> DashboardSyncPayload {
        try DashboardSyncPayload.decode(XCTUnwrap(cloud.data(forKey: payloadKey)))
    }

    @MainActor private func source(_ id: String, title: String = "Source", host: String = "status.example.com",
                        authorization: SourceAuthorizationReference? = nil) -> OperationalSource {
        OperationalSource(id: id, title: title, presentation: .statistics, endpoint: URL(string: "https://\(host)/api")!,
                          fields: [.init(key: "jobs", label: "Jobs", kind: .count)], authorization: authorization)
    }

    /// Two devices that already share "Home", each with its own copy of the store.
    @MainActor private func linkedPair() throws -> (phone: Device, tv: Device) {
        let phone = device(RecordingSyncStore(), "iPhone")
        phone.add("Home")
        try phone.delete("Everyday")
        phone.engine.setEnabled(true)
        let tv = device(RecordingSyncStore(), "Apple TV")
        tv.cloud.replaceContents(phone.cloud.contents)
        tv.engine.setEnabled(true)
        XCTAssertEqual(tv.names, ["Home"])
        XCTAssertEqual(tv.engine.status, .current)
        return (phone, tv)
    }

    /// iCloud settles on `source`'s copy and replaces the other one.
    @MainActor private func deliver(from source: Device, to target: Device, as change: DashboardSyncChange = .serverChange) {
        target.cloud.replaceContents(source.cloud.contents)
        target.changes.send(change)
    }

    // MARK: Policy and opt-in

    @MainActor func testDisabledSyncPolicyNeverTouchesICloudAndLocalEditingWorks() throws {
        defer { finish() }
        XCTAssertTrue(CapabilityPolicy.release.allows(.iCloudSync))
        let disabledPolicy = try CapabilityPolicy(enabled: [.homepage, .beszel, .healthyDemo])
        let cloud = RecordingSyncStore()
        let tv = device(cloud, policy: disabledPolicy)
        tv.engine.start()
        tv.engine.setEnabled(true)
        tv.add("Local")
        tv.engine.refresh()
        tv.engine.resolve(.useICloud)
        tv.engine.removeICloudData()
        XCTAssertEqual(tv.engine.status, .unavailable)
        XCTAssertFalse(tv.engine.isEnabled)
        XCTAssertFalse(tv.changes.isActive)
        XCTAssertEqual(cloud.writtenKeys, [])
        XCTAssertNil(tv.defaults.data(forKey: DashboardSyncEngine.deviceRecordKey))
        XCTAssertEqual(tv.names, ["Everyday", "Local"])
    }

    @MainActor func testSyncIsOnByDefaultAndTurningItOffPersistsAcrossRelaunch() throws {
        defer { finish() }
        let cloud = RecordingSyncStore()
        let phone = device(cloud, freshInstall: true)
        XCTAssertTrue(phone.engine.isEnabled)
        phone.engine.start()
        phone.add("Home")
        XCTAssertEqual(phone.engine.status, .current)
        XCTAssertEqual(try payload(cloud).layouts.map(\.name), ["Everyday", "Home"])

        let writes = cloud.writtenKeys.count
        let changes = ManualChangeObserver()
        let relaunched = Device.makeEngine(cloud, phone.defaults, phone.configuration, phone.deployment, changes, "iPhone", .development)
        relaunched.start()
        relaunched.start()
        XCTAssertTrue(relaunched.isEnabled)
        XCTAssertEqual(relaunched.status, .current)
        XCTAssertEqual(changes.startCount, 1)
        XCTAssertEqual(cloud.writtenKeys.count, writes)

        relaunched.setEnabled(false)
        let off = Device.makeEngine(cloud, phone.defaults, phone.configuration, phone.deployment, ManualChangeObserver(), "iPhone", .development)
        XCTAssertFalse(off.isEnabled)
        XCTAssertEqual(off.status, .off)
        XCTAssertTrue(phone.configuration.createLayout(name: "Offline"))
        relaunched.localConfigurationDidChange()
        XCTAssertFalse(changes.isActive)
        XCTAssertFalse(try payload(cloud).layouts.contains { $0.name == "Offline" })
        relaunched.setEnabled(true)
        XCTAssertTrue(try payload(cloud).layouts.contains { $0.name == "Offline" })
    }

    // MARK: First launch

    @MainActor func testNewDeviceDoesNotUploadItsUntouchedBoardBeforeICloudArrives() throws {
        defer { finish() }
        let phone = device(RecordingSyncStore(), "iPhone", freshInstall: true)
        phone.engine.start()
        phone.add("Home")

        // The new device launches before iCloud has downloaded anything, then quits.
        let tv = device(RecordingSyncStore(), "Apple TV", freshInstall: true)
        tv.engine.start()
        XCTAssertEqual(tv.engine.status, .current)
        XCTAssertEqual(tv.cloud.writtenKeys, [])

        // On the next launch the account's data set is there: it is adopted, not treated as another account.
        tv.cloud.replaceContents(phone.cloud.contents)
        let changes = ManualChangeObserver()
        let relaunched = Device.makeEngine(tv.cloud, tv.defaults, tv.configuration, tv.deployment, changes, "Apple TV", .development)
        relaunched.start()
        XCTAssertEqual(relaunched.status, .current)
        XCTAssertEqual(tv.names, ["Everyday", "Home"])
        XCTAssertEqual(try payload(tv.cloud).layouts.map(\.name), ["Everyday", "Home"])
    }

    @MainActor func testAccountChangeBeforeTheFirstSyncDoesNotPause() throws {
        defer { finish() }
        let tv = device(RecordingSyncStore(), "Apple TV", freshInstall: true)
        tv.engine.start()
        tv.changes.send(.accountChange)
        XCTAssertEqual(tv.engine.status, .current)
        XCTAssertEqual(tv.cloud.writtenKeys, [])
    }

    // MARK: Initial merge

    @MainActor func testInitialMergeKeepsPersonalDashboardsFromBothDevices() throws {
        defer { finish() }
        let cloud = RecordingSyncStore()
        let phone = device(cloud)
        phone.add("Ops", title: "Phone ops")
        phone.engine.setEnabled(true)
        let tv = device(cloud)
        tv.add("ops", title: "TV ops")
        let tvActive = tv.configuration.activeLayoutID
        tv.engine.setEnabled(true)

        // Identical default boards collapse; a name collision renames only the arriving device's board.
        XCTAssertEqual(tv.names, ["Everyday", "Ops", "ops 2"])
        XCTAssertEqual(try tv.layout("Ops").configuration.title, "Phone ops")
        XCTAssertEqual(tv.configuration.activeLayoutID, tvActive)
        XCTAssertEqual(tv.configuration.configuration.title, "TV ops")
        XCTAssertNil(tv.engine.notice)
        phone.changes.send(.serverChange)
        XCTAssertEqual(phone.configuration.layouts.map(\.id), tv.configuration.layouts.map(\.id))
    }

    @MainActor func testUntouchedDefaultYieldsToCustomizedDashboardsInEitherDirection() throws {
        defer { finish() }
        for customizedFirst in [true, false] {
            let cloud = RecordingSyncStore()
            let custom = device(cloud), fresh = device(cloud)
            custom.add("Home")
            try custom.delete("Everyday")
            for item in customizedFirst ? [custom, fresh] : [fresh, custom] { item.engine.setEnabled(true) }
            fresh.changes.send(.serverChange)
            XCTAssertEqual(custom.names, ["Home"])
            XCTAssertEqual(fresh.names, ["Home"])
            XCTAssertEqual(fresh.configuration.configuration.title, "Home")
        }
    }

    // MARK: Device-local presentation

    @MainActor func testPhoneEditsKeepTelevisionDensityColumnsAndActiveLayout() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        try phone.edit("Home") { $0.columns = 1; $0.visualDensity = .compact }
        phone.add("Second")
        deliver(from: phone, to: tv)
        try tv.edit("Home") { $0.columns = 4; $0.visualDensity = .comfortable; $0.screenPaging = true }
        XCTAssertEqual(tv.cloud.writtenKeys, [], "Presentation choices including TV paging are not shared edits")
        let active = tv.configuration.activeLayoutID

        try phone.edit("Home") { $0.title = "Renamed"; $0.columns = 3; $0.screenPaging = false }
        XCTAssertTrue(phone.configuration.selectLayout(id: try phone.layout("Second").id))
        phone.engine.localConfigurationDidChange()
        deliver(from: phone, to: tv)

        let home = try tv.layout("Home").configuration
        XCTAssertEqual(home.title, "Renamed")
        XCTAssertEqual(home.columns, 4)
        XCTAssertEqual(home.visualDensity, .comfortable)
        XCTAssertEqual(home.screenPaging, true)
        XCTAssertEqual(tv.configuration.activeLayoutID, active)
        // The shared default stays as first published, for devices that have not chosen.
        XCTAssertEqual(try payload(phone.cloud).layouts.first { $0.name == "Home" }?.configuration.columns, 2)
    }

    func testKeychainSyncFollowsCapabilityPolicyAndOptInPreference() throws {
        let disabledPolicy = try CapabilityPolicy(enabled: [.homepage, .beszel, .healthyDemo])
        XCTAssertFalse(DashboardSyncPolicy.keychainSyncEnabled(policy: disabledPolicy, preferenceEnabled: true))
        XCTAssertFalse(DashboardSyncPolicy.keychainSyncEnabled(policy: disabledPolicy, preferenceEnabled: false))
        XCTAssertFalse(DashboardSyncPolicy.keychainSyncEnabled(policy: .release, preferenceEnabled: false))
        XCTAssertTrue(DashboardSyncPolicy.keychainSyncEnabled(policy: .release, preferenceEnabled: true))
        XCTAssertFalse(DashboardSyncPolicy.keychainSyncEnabled(policy: .development, preferenceEnabled: false))
        XCTAssertTrue(DashboardSyncPolicy.keychainSyncEnabled(policy: .development, preferenceEnabled: true))
    }

    @MainActor func testDeletingTheActiveLayoutElsewhereFallsBackAndKeepsABackup() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        phone.add("Second")
        deliver(from: phone, to: tv)
        XCTAssertTrue(tv.configuration.selectLayout(id: try tv.layout("Second").id))
        try phone.delete("Second")
        deliver(from: phone, to: tv)
        XCTAssertEqual(tv.names, ["Home"])
        XCTAssertEqual(tv.configuration.configuration.title, "Home")
        XCTAssertTrue(try XCTUnwrap(tv.engine.notice).contains("Second"))

        let backup = try XCTUnwrap(tv.engine.history.first)
        tv.engine.restore(snapshotID: backup.id)
        XCTAssertNil(tv.engine.actionError)
        XCTAssertEqual(tv.names, ["Home", "Second"])
        deliver(from: tv, to: phone)
        XCTAssertEqual(phone.names, ["Home", "Second"])
    }

    // MARK: Conflicts and offline catch-up

    @MainActor func testOfflineEditsOnDifferentDashboardsAreCombined() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        phone.add("Phone board")
        try tv.edit("Home") { $0.title = "Edited on TV" }
        // iCloud keeps the phone's write, discarding the TV's. The TV must notice and merge again.
        deliver(from: phone, to: tv)
        XCTAssertEqual(tv.names, ["Home", "Phone board"])
        XCTAssertEqual(try tv.layout("Home").configuration.title, "Edited on TV")
        XCTAssertNil(tv.engine.notice)
        deliver(from: tv, to: phone)
        XCTAssertEqual(try phone.layout("Home").configuration.title, "Edited on TV")
        XCTAssertEqual(phone.names, ["Home", "Phone board"])
    }

    @MainActor func testDiscardedWritesMergeFromTheLastWriteTheOtherDeviceSaw() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        tv.add("TV board")
        deliver(from: tv, to: phone)
        try phone.edit("Home") { $0.title = "Phone 1" }
        try phone.edit("Home") { $0.title = "Phone 2" }
        try tv.edit("TV board") { $0.title = "TV edit" }
        deliver(from: tv, to: phone)
        XCTAssertEqual(try phone.layout("Home").configuration.title, "Phone 2")
        XCTAssertEqual(try phone.layout("TV board").configuration.title, "TV edit")
        XCTAssertNil(phone.engine.notice)
    }

    @MainActor func testConcurrentEditKeepsICloudVersionAndStashesTheOther() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        try phone.edit("Home") { $0.title = "Phone title" }
        try tv.edit("Home") { $0.title = "TV title" }
        deliver(from: phone, to: tv)
        XCTAssertEqual(try tv.layout("Home").configuration.title, "Phone title")
        XCTAssertTrue(try XCTUnwrap(tv.engine.notice).contains("Home"))
        let stashed = try XCTUnwrap(tv.engine.history.first)
        XCTAssertEqual(stashed.deviceName, "Apple TV")
        XCTAssertEqual(stashed.layouts?.first?.configuration.title, "TV title")
        tv.engine.dismissNotice()
        XCTAssertNil(tv.engine.notice)
    }

    @MainActor func testEditOutlivesConcurrentDeletion() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        phone.add("Shared")
        deliver(from: phone, to: tv)
        try phone.delete("Shared")
        try tv.edit("Shared") { $0.title = "Still used" }
        deliver(from: phone, to: tv)
        XCTAssertEqual(try tv.layout("Shared").configuration.title, "Still used")
        deliver(from: tv, to: phone)
        XCTAssertEqual(try phone.layout("Shared").configuration.title, "Still used")
    }

    @MainActor func testCombinedLimitPausesWithoutChangingEitherSide() throws {
        defer { finish() }
        let cloud = RecordingSyncStore()
        let phone = device(cloud), tv = device(cloud)
        for index in 1...9 { phone.add("Phone \(index)"); tv.add("TV \(index)") }
        phone.engine.setEnabled(true)
        let before = cloud.contents, names = tv.names
        tv.engine.setEnabled(true)
        XCTAssertEqual(tv.engine.status, .paused(.cannotCombine))
        XCTAssertEqual(cloud.contents, before)
        XCTAssertEqual(tv.names, names)
        tv.engine.resolve(.useICloud)
        XCTAssertEqual(tv.engine.status, .current)
        XCTAssertEqual(tv.names, phone.names)
        XCTAssertTrue(tv.engine.hasDeviceBackup)
        XCTAssertEqual(tv.engine.history.first?.layouts?.map(\.name), names)
        tv.engine.deleteDeviceBackup()
        XCTAssertFalse(tv.engine.hasDeviceBackup)
    }

    // MARK: Loops

    @MainActor func testAppliedChangesAndRepeatedNotificationsDoNotWriteAgain() throws {
        defer { finish() }
        let cloud = RecordingSyncStore()
        let phone = device(cloud), tv = device(cloud)
        phone.add("Home")
        phone.engine.setEnabled(true)
        tv.engine.setEnabled(true)
        try phone.edit("Home") { $0.title = "Edited" }
        let writes = cloud.writtenKeys.count
        for _ in 0..<3 {
            for item in [phone, tv] {
                item.changes.send(.serverChange)
                // SwiftUI reports the applied change back to the engine.
                item.engine.localConfigurationDidChange()
                item.engine.refresh()
            }
        }
        XCTAssertEqual(cloud.writtenKeys.count, writes)
        XCTAssertEqual(try tv.layout("Home").configuration.title, "Edited")
    }

    // MARK: Accounts and resets

    @MainActor func testAccountSwitchPausesUntilTheUserChoosesAndResumesOnReturn() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        let ownAccount = tv.cloud.contents
        let other = device(RecordingSyncStore(), "Other")
        other.add("Someone else")
        other.engine.setEnabled(true)
        let otherAccount = other.cloud.contents

        tv.cloud.replaceContents(otherAccount)
        tv.changes.send(.accountChange)
        XCTAssertEqual(tv.engine.status, .paused(.accountChanged))
        XCTAssertEqual(tv.engine.history, [])
        tv.add("Private")
        tv.engine.refresh()
        XCTAssertEqual(tv.cloud.contents, otherAccount, "Nothing may be uploaded to an account the user has not chosen")
        XCTAssertEqual(tv.names, ["Home", "Private"])

        deliver(from: phone, to: tv, as: .accountChange)
        XCTAssertEqual(tv.engine.status, .current)
        XCTAssertNotEqual(tv.cloud.contents, ownAccount)
        XCTAssertEqual(try payload(tv.cloud).layouts.map(\.name), ["Home", "Private"])
    }

    @MainActor func testAccountSwitchWhileNotRunningIsDetectedFromTheDataSet() throws {
        defer { finish() }
        let (_, tv) = try linkedPair()
        let other = device(RecordingSyncStore())
        other.add("Someone else")
        other.engine.setEnabled(true)
        tv.cloud.replaceContents(other.cloud.contents)
        let relaunched = Device.makeEngine(tv.cloud, tv.defaults, tv.configuration, tv.deployment, tv.changes, "TV", .development)
        relaunched.start()
        XCTAssertEqual(relaunched.status, .paused(.accountChanged))
        XCTAssertEqual(tv.names, ["Home"])
    }

    @MainActor func testAdoptingAnotherAccountKeepsTheBackupOffThatAccount() throws {
        defer { finish() }
        let (_, tv) = try linkedPair()
        let other = device(RecordingSyncStore())
        other.add("Someone else")
        other.engine.setEnabled(true)
        deliver(from: other, to: tv, as: .accountChange)
        tv.engine.resolve(.useICloud)
        XCTAssertEqual(tv.engine.status, .current)
        XCTAssertEqual(tv.names, ["Everyday", "Someone else"])
        XCTAssertEqual(tv.cloud.contents, other.cloud.contents)
        XCTAssertEqual(tv.engine.history.first?.layouts?.map(\.name), ["Home"])
    }

    @MainActor func testCombiningAndReplacingAnotherAccountAreExplicit() throws {
        defer { finish() }
        let other = device(RecordingSyncStore())
        other.add("Theirs")
        other.engine.setEnabled(true)
        let (_, first) = try linkedPair()
        deliver(from: other, to: first, as: .accountChange)
        first.engine.resolve(.combine)
        XCTAssertEqual(first.names, ["Everyday", "Theirs", "Home"])
        XCTAssertEqual(try payload(first.cloud).layouts.map(\.name), first.names)

        let (_, second) = try linkedPair()
        deliver(from: other, to: second, as: .accountChange)
        second.engine.resolve(.useThisDevice)
        XCTAssertEqual(try payload(second.cloud).layouts.map(\.name), ["Home"])
        XCTAssertEqual(second.engine.history.first?.layouts?.map(\.name), ["Everyday", "Theirs"])
    }

    @MainActor func testExistingDataArrivingAfterFirstEnableMergesInsteadOfPausing() throws {
        defer { finish() }
        let phone = device(RecordingSyncStore())
        phone.add("Phone")
        phone.engine.setEnabled(true)
        let tv = device(RecordingSyncStore())
        tv.add("TV")
        tv.engine.setEnabled(true)
        deliver(from: phone, to: tv, as: .initialSync)
        XCTAssertEqual(tv.engine.status, .current)
        XCTAssertEqual(tv.names, ["Everyday", "Phone", "TV"])
    }

    @MainActor func testRemovingICloudDataLeavesEveryDeviceUntouched() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        phone.engine.removeICloudData()
        XCTAssertEqual(phone.engine.status, .off)
        XCTAssertEqual(phone.cloud.contents, [:])
        deliver(from: phone, to: tv)
        XCTAssertEqual(tv.engine.status, .paused(.cloudDataMissing))
        tv.engine.localConfigurationDidChange()
        XCTAssertEqual(tv.cloud.contents, [:])
        XCTAssertEqual(tv.names, ["Home"])
        XCTAssertEqual(phone.names, ["Home"])
        tv.engine.resolve(.useThisDevice)
        XCTAssertEqual(tv.engine.status, .current)
        XCTAssertEqual(try payload(tv.cloud).layouts.map(\.name), ["Home"])
    }

    // MARK: Sources and credentials

    @MainActor func testSourcesMergeAndDeletionsPropagate() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        try phone.use(.init(sources: [source("a"), source("b")]))
        deliver(from: phone, to: tv)
        XCTAssertEqual(tv.deployment.configuration.sources.map(\.id), ["a", "b"])
        try tv.use(.init(sources: [source("b"), source("c")]))
        deliver(from: tv, to: phone)
        XCTAssertEqual(Set(phone.deployment.configuration.sources.map(\.id)), ["b", "c"])
        phone.deployment.reset()
        phone.engine.localConfigurationDidChange()
        deliver(from: phone, to: tv)
        XCTAssertEqual(tv.deployment.configuration, .empty)
        XCTAssertNotNil(tv.engine.notice)
    }

    @MainActor func testCredentialReferencesStayWithTheirDeviceWhileTheServerIsUnchanged() throws {
        defer { finish() }
        let (phone, tv) = try linkedPair()
        let origin = URL(string: "https://status.example.com")!
        let phoneKey = try SourceAuthorizationReference(origin: origin, method: .bearer)
        let tvKey = try SourceAuthorizationReference(origin: origin, method: .bearer)
        try phone.use(.init(boardURL: origin, sources: [source("a", authorization: phoneKey)], boardAuthorization: phoneKey))
        deliver(from: phone, to: tv)
        XCTAssertEqual(tv.deployment.configuration.sources[0].authorization, phoneKey)
        let writes = tv.cloud.writtenKeys.count
        try tv.use(.init(boardURL: origin, sources: [source("a", authorization: tvKey)], boardAuthorization: tvKey))
        XCTAssertEqual(tv.cloud.writtenKeys.count, writes)
        try phone.use(.init(boardURL: origin, sources: [source("a", title: "New title", authorization: phoneKey)], boardAuthorization: phoneKey))
        deliver(from: phone, to: tv)
        XCTAssertEqual(tv.deployment.configuration.sources[0].title, "New title")
        XCTAssertEqual(tv.deployment.configuration.sources[0].authorization, tvKey)
        XCTAssertEqual(tv.deployment.configuration.boardAuthorization, tvKey)
        // A key is never carried to a different server.
        try phone.use(.init(sources: [source("a", host: "other.example.com")]))
        deliver(from: phone, to: tv)
        XCTAssertNil(tv.deployment.configuration.sources[0].authorization)
    }

    @MainActor func testNothingSecretOrDeviceSpecificReachesICloud() throws {
        defer { finish() }
        let secret = "synthetic-secret-token"
        let cloud = RecordingSyncStore()
        let phone = device(cloud) { $0.set(secret, forKey: "unrelated.token") }
        let reference = try SourceAuthorizationReference(origin: URL(string: "https://status.example.com")!, method: .bearer)
        try MemorySourceCredentialStore().save(SourceCredential(method: .bearer, secret: secret), for: reference)
        try phone.use(.init(sources: [source("a", authorization: reference)]))
        phone.add("Home")
        phone.engine.setEnabled(true)
        try phone.edit("Home") { $0.title = "Again" }
        phone.engine.removeICloudData()
        phone.engine.setEnabled(true)

        XCTAssertEqual(Set(cloud.contents.keys), [payloadKey])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(cloud.data(forKey: payloadKey))) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["version", "revision", "updatedAt", "originDeviceID", "collectionID", "clock", "layouts", "deployment"])
        for data in cloud.contents.values {
            let text = try XCTUnwrap(String(data: data, encoding: .utf8))
            XCTAssertFalse(text.contains(secret))
            XCTAssertFalse(text.contains("activeLayout"))
            XCTAssertFalse(text.contains("importEvidence"))
        }
    }

    // MARK: Failures

    @MainActor func testUnreadableLocalDataIsNeverTreatedAsDeletion() throws {
        defer { finish() }
        for key in [ConfigurationStore.collectionStorageKey, DeploymentStore.storageKey] {
            let cloud = RecordingSyncStore()
            let phone = device(cloud)
            phone.add("Home")
            phone.engine.setEnabled(true)
            let before = cloud.contents
            let tv = device(cloud) { $0.set(Data("damaged".utf8), forKey: key) }
            tv.engine.setEnabled(true)
            XCTAssertEqual(tv.engine.status, .failed(DashboardSyncError.localConfigurationUnreadable.localizedDescription))
            XCTAssertEqual(cloud.contents, before)
            XCTAssertEqual(tv.defaults.data(forKey: key), Data("damaged".utf8))
        }
    }

    @MainActor func testNewerFormatIsPreservedWithAnActionableError() throws {
        defer { finish() }
        let cloud = RecordingSyncStore()
        let newer = Data(#"{"version":2,"shape":"unknown"}"#.utf8)
        cloud.replaceContents([payloadKey: newer])
        let tv = device(cloud)
        tv.engine.setEnabled(true)
        XCTAssertEqual(tv.engine.status, .failed(DashboardSyncError.unsupportedVersion(2).localizedDescription))
        XCTAssertEqual(cloud.contents, [payloadKey: newer])
    }

    @MainActor func testQuotaViolationIsReported() throws {
        defer { finish() }
        let (phone, _) = try linkedPair()
        phone.changes.send(.quotaViolation)
        guard case .failed = phone.engine.status else { return XCTFail("Expected a visible failure") }
        XCTAssertEqual(phone.names, ["Home"])
    }

    @MainActor func testStashThatCannotFitThrowsAndKeepsExistingHistory() throws {
        func snapshot(_ title: String) -> ICloudSyncEnvelope {
            .init(revision: 1, updatedAt: Date(timeIntervalSince1970: 1), deviceName: "TV",
                  dashboard: .init(title: title, cards: []), deployment: .empty)
        }
        let history = ICloudSyncHistoryStore(store: InMemoryKeyValueHistoryStore(), byteBudget: 2_000)
        try history.stash(snapshot("First"))
        try history.stash(snapshot("First"))
        XCTAssertEqual(try history.loadHistory().count, 1)
        XCTAssertThrowsError(try history.stash(snapshot("Second"), reservedBytes: 1_990)) {
            XCTAssertEqual($0 as? ICloudSyncHistoryError, .budgetExceeded)
        }
        XCTAssertEqual(try history.loadHistory().map(\.dashboard.title), ["First"])
        try history.trimHistory(reservedBytes: 1_990)
        XCTAssertEqual(try history.loadHistory(), [])
    }
}
