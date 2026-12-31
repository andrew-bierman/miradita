import Foundation
import Observation

/// Why the synced copy may have changed outside this app.
public enum DashboardSyncChange: Equatable, Sendable {
    case serverChange, initialSync, accountChange, quotaViolation
}

/// Delivers external changes. Tests send them directly; Apple platforms use the iCloud notification.
@MainActor public protocol DashboardSyncChangeObserving: AnyObject {
    func start(_ handler: @escaping @MainActor (DashboardSyncChange) -> Void)
    func stop()
}

#if !os(Linux)
@MainActor public final class UbiquitousDashboardSyncChangeObserver: DashboardSyncChangeObserving {
    private var token: (any NSObjectProtocol)?

    public init() {}

    public func start(_ handler: @escaping @MainActor (DashboardSyncChange) -> Void) {
        stop()
        token = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main
        ) { notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            let change: DashboardSyncChange = switch reason {
            case NSUbiquitousKeyValueStoreAccountChange: .accountChange
            case NSUbiquitousKeyValueStoreInitialSyncChange: .initialSync
            case NSUbiquitousKeyValueStoreQuotaViolationChange: .quotaViolation
            default: .serverChange
            }
            MainActor.assumeIsolated { handler(change) }
        }
    }

    public func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
    }
}
#endif

/// Sync never guesses in these situations. Local dashboards stay as they are until the user chooses.
public enum DashboardSyncPause: Equatable, Sendable {
    /// iCloud holds a data set this device was not syncing with.
    case accountChanged
    /// The data set is gone: signed out, a new account, or removed from another device.
    case cloudDataMissing
    /// Both copies are valid, but merging them would break a limit or leave no room to back up a replaced version.
    case cannotCombine
}

public enum DashboardSyncStatus: Equatable, Sendable {
    /// Disabled by the build's capability policy.
    case unavailable
    case off
    case current
    case paused(DashboardSyncPause)
    case failed(String)
}

public enum DashboardSyncChoice: Equatable, Sendable {
    case combine, useICloud, useThisDevice
}

/// Keeps saved layouts and source definitions in step with iCloud.
///
/// Local stores remain the source of truth for the app: with sync off, unavailable or offline nothing
/// here writes to them. Active layout, density, columns, import evidence and Keychain references
/// belong to each device. Telemetry and credentials are never part of the payload.
@MainActor @Observable public final class DashboardSyncEngine {
    public static let deviceRecordKey = "dashboard.sync.device.v1"

    public private(set) var status: DashboardSyncStatus
    public private(set) var isEnabled = false
    public private(set) var lastSyncedAt: Date?
    public private(set) var revision = 0
    /// Nil until something has synced.
    public private(set) var lastChangeWasLocal: Bool?
    public private(set) var hasICloudData = false
    /// What the last merge replaced on this device; the replaced version is in `history`.
    public private(set) var notice: String?
    public private(set) var history: [ICloudSyncEnvelope] = []
    public private(set) var hasDeviceBackup = false
    public private(set) var byteUsage = 0
    /// Failure of an explicit action, separate from the sync state.
    public private(set) var actionError: String?

    @ObservationIgnored private let configuration: ConfigurationStore
    @ObservationIgnored private let deployment: DeploymentStore
    @ObservationIgnored private let coordinator: DashboardSyncCoordinator
    @ObservationIgnored private let deviceStore: any KeyValueSyncStore
    @ObservationIgnored private let cloudHistory: ICloudSyncHistoryStore
    /// One local version kept outside iCloud, so choosing another account's data never uploads this device's.
    @ObservationIgnored private let deviceBackup: ICloudSyncHistoryStore
    @ObservationIgnored private let changes: any DashboardSyncChangeObserving
    @ObservationIgnored private let deviceName: @MainActor () -> String
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var record: Record
    @ObservationIgnored private var isObserving = false
    /// Set while this process created the data set and iCloud has not yet shown an existing one.
    @ObservationIgnored private var createdCollectionThisSession = false

    private struct Record: Codable, Equatable {
        static let maximumAncestors = 8
        var deviceID = UUID().uuidString
        /// On until the user turns it off; a saved record keeps their choice.
        var isEnabled = true
        var collectionID: String?
        var needsAccountReview = false
        var revision = 0
        var lastSyncedAt: Date?
        var lastChangeWasLocal: Bool?
        /// Number of this device's latest write.
        var sequence = 0
        /// Shared state after each recent write, used as the merge ancestor for a payload that includes it.
        var ancestors: [Int: DashboardSyncFingerprints] = [:]

        func ancestor(for payload: DashboardSyncPayload) -> DashboardSyncFingerprints {
            let included = payload.clock[deviceID] ?? 0
            return ancestors.filter { $0.key <= included }.max { $0.key < $1.key }?.value ?? .empty
        }

        mutating func remember(_ state: DashboardSyncFingerprints) {
            ancestors[sequence] = state
            while ancestors.count > Self.maximumAncestors, let oldest = ancestors.keys.min() { ancestors[oldest] = nil }
        }
    }

    private enum Trigger { case local, external }

    public init(policy: CapabilityPolicy, configuration: ConfigurationStore, deployment: DeploymentStore,
                cloudStore: any KeyValueSyncStore, deviceStore: any KeyValueSyncStore,
                changes: any DashboardSyncChangeObserving, deviceName: @escaping @MainActor () -> String,
                now: @escaping @MainActor () -> Date = { Date() }) {
        self.configuration = configuration
        self.deployment = deployment
        coordinator = DashboardSyncCoordinator(policy: policy, store: cloudStore)
        self.deviceStore = deviceStore
        cloudHistory = ICloudSyncHistoryStore(store: cloudStore)
        deviceBackup = ICloudSyncHistoryStore(store: deviceStore, maxHistoryCount: 1,
                                              byteBudget: DashboardLayoutCollection.maximumBytes)
        self.changes = changes
        self.deviceName = deviceName
        self.now = now
        let allowed = policy.allows(.iCloudSync)
        let saved = allowed ? deviceStore.data(forKey: Self.deviceRecordKey) : nil
        if let saved {
            // An unreadable record may have said "off", so it never turns sync back on.
            record = (try? DashboardJSONCoders.decoder.decode(Record.self, from: saved)) ?? Record(isEnabled: false)
        } else {
            record = Record()
        }
        status = allowed ? .off : .unavailable
        guard allowed else { return }
        publishRecord()
        if record.isEnabled { status = .current }
    }

    // MARK: Lifecycle

    /// Safe to call from every window.
    public func start() {
        guard coordinator.isEnabled else { return }
        if record.isEnabled { observeAndRefresh() } else { reloadHistory() }
    }

    /// Asks iCloud for its latest known state and merges it. Also the explicit "Sync now".
    public func refresh() {
        guard coordinator.isEnabled, record.isEnabled else { return }
        coordinator.store.synchronize()
        reconcile(.local)
    }

    /// Call after any saved layout or source change. Changes applied by sync itself end here without a write.
    public func localConfigurationDidChange() {
        reconcile(.local)
    }

    public func setEnabled(_ enabled: Bool) {
        guard coordinator.isEnabled, enabled != record.isEnabled else { return }
        actionError = nil
        let previous = record
        record.isEnabled = enabled
        do { try saveRecord() } catch {
            record = previous
            publishRecord()
            actionError = error.localizedDescription
            return
        }
        if enabled {
            observeAndRefresh()
        } else {
            changes.stop()
            isObserving = false
            notice = nil
            status = .off
            reloadHistory()
        }
    }

    public func dismissNotice() { notice = nil }

    private func observeAndRefresh() {
        if !isObserving {
            isObserving = true
            changes.start { [weak self] change in self?.receive(change) }
        }
        refresh()
    }

    private func receive(_ change: DashboardSyncChange) {
        guard coordinator.isEnabled, record.isEnabled else { return }
        switch change {
        case .serverChange, .initialSync:
            reconcile(.external)
        case .accountChange:
            createdCollectionThisSession = false
            // A device that never synced holds nothing from another account to protect.
            if record.collectionID != nil {
                record.needsAccountReview = true
                // The in-memory flag still pauses this session if the record cannot be saved.
                try? saveRecord()
            }
            reconcile(.external)
        case .quotaViolation:
            status = .failed("iCloud storage for this app is full. Dashboards on this device are saved, but may not reach your other devices.")
        }
    }

    // MARK: Explicit actions

    /// Resolves a pause. Whichever copy is replaced is saved first.
    public func resolve(_ choice: DashboardSyncChoice) {
        guard coordinator.isEnabled, record.isEnabled, case .paused = status else { return }
        let previous = record
        perform {
            // A failed choice must not leave this device linked to data the user has not adopted.
            var succeeded = false
            defer { if !succeeded { record = previous } }
            try requireReadableLocalState()
            let remote = try coordinator.pull()
            switch (choice, remote) {
            case (.useThisDevice, _), (_, nil):
                try replaceICloud(remote)
            case (.combine, let remote?):
                // The backup stays on the device: `remote` may belong to a different account.
                link(to: remote)
                try merge(remote, base: .empty, backup: deviceBackup)
            case (.useICloud, let remote?):
                try deviceBackup.stash(localSnapshot())
                let layouts = DashboardSyncMerge.adopting(layouts: remote.layouts, over: configuration.layouts)
                let sources = DashboardSyncMerge.adopting(deployment: remote.deployment, over: deployment.configuration)
                try applyLocally(layouts: layouts, deployment: sources, activeLayoutID: configuration.activeLayoutID)
                link(to: remote)
                try finish(with: remote, state: .init(layouts: remote.layouts, deployment: remote.deployment))
            }
            succeeded = true
        }
    }

    /// Replaces this device's dashboards and sources with a saved version, after saving the current one.
    public func restore(snapshotID: UUID) {
        guard coordinator.isEnabled else { return }
        perform {
            try requireReadableLocalState()
            guard let snapshot = history.first(where: { $0.id == snapshotID }) else {
                throw ICloudSyncHistoryError.snapshotNotFound(snapshotID)
            }
            var layouts = configuration.layouts
            if let saved = snapshot.layouts {
                layouts = DashboardSyncMerge.adopting(layouts: saved, over: layouts)
            } else if let index = layouts.firstIndex(where: { $0.id == configuration.activeLayoutID }) {
                // Earlier builds saved one board without its import ownership.
                layouts[index].configuration = snapshot.dashboard
                layouts[index].ownership = nil
            }
            let sources = DashboardSyncMerge.adopting(deployment: snapshot.deployment, over: deployment.configuration)
            let isLinked = status == .current
            let reserved = coordinator.store.data(forKey: coordinator.payloadKey)?.count ?? 0
            try (isLinked ? cloudHistory : deviceBackup).stash(localSnapshot(), reservedBytes: isLinked ? reserved : 0)
            try applyLocally(layouts: layouts, deployment: sources, activeLayoutID: configuration.activeLayoutID)
            reconcile(.local)
        }
    }

    /// Deletes the synced copy and its history, and turns sync off here. Other devices pause and keep their dashboards.
    public func removeICloudData() {
        guard coordinator.isEnabled, record.isEnabled else { return }
        cloudHistory.removeAll()
        coordinator.store.set(nil, forKey: coordinator.payloadKey)
        coordinator.store.synchronize()
        createdCollectionThisSession = false
        record.collectionID = nil
        record.needsAccountReview = false
        record.sequence = 0
        record.ancestors = [:]
        record.revision = 0
        record.lastSyncedAt = nil
        record.lastChangeWasLocal = nil
        setEnabled(false)
    }

    /// Frees the space used by the version saved on this device, which counts toward the tvOS settings limit.
    public func deleteDeviceBackup() {
        guard coordinator.isEnabled else { return }
        deviceBackup.removeAll()
        reloadHistory()
    }

    private func perform(_ action: () throws -> Void) {
        actionError = nil
        do { try action() } catch { actionError = error.localizedDescription }
        reloadHistory()
    }

    // MARK: Reconciliation

    private func reconcile(_ trigger: Trigger) {
        guard coordinator.isEnabled, record.isEnabled else { return }
        do {
            try requireReadableLocalState()
            let remote = try coordinator.pull()
            if let remote, let id = remote.collectionID, id == record.collectionID {
                record.needsAccountReview = false
                try merge(remote, base: record.ancestor(for: remote), backup: cloudHistory)
            } else if record.needsAccountReview {
                status = .paused(remote == nil ? .cloudDataMissing : .accountChanged)
            } else if let remote {
                // A data set created moments ago can meet the account's existing one once iCloud finishes loading.
                let isLateArrival = trigger == .external && createdCollectionThisSession
                if record.collectionID == nil || isLateArrival {
                    createdCollectionThisSession = false
                    link(to: remote)
                    try merge(remote, base: .empty, backup: cloudHistory)
                } else {
                    status = .paused(.accountChanged)
                }
            } else if record.collectionID == nil {
                // A new installation can run before iCloud has downloaded the account's data set.
                // Uploading its untouched board would compete with that copy, so it waits for a real change.
                if hasLocalContentToShare { try replaceICloud(nil) } else { status = .current }
            } else {
                status = .paused(.cloudDataMissing)
            }
        } catch let error as DashboardSyncError {
            status = .failed(error.localizedDescription)
        } catch CombineFailure.limits {
            status = .paused(.cannotCombine)
        } catch ICloudSyncHistoryError.budgetExceeded {
            status = .paused(.cannotCombine)
        } catch {
            status = .failed(error.localizedDescription)
        }
        reloadHistory()
    }

    private enum CombineFailure: Error, LocalizedError {
        case limits
        var errorDescription: String? {
            "These dashboards cannot be combined: together they exceed 16 layouts or 32 sources, or bind the same service twice. Nothing was changed."
        }
    }

    private func merge(_ remote: DashboardSyncPayload, base: DashboardSyncFingerprints,
                       backup: ICloudSyncHistoryStore) throws {
        let merged = try DashboardSyncMerge(
            localLayouts: configuration.layouts, localDeployment: deployment.configuration,
            remoteLayouts: remote.layouts, remoteDeployment: remote.deployment, base: base
        )
        do {
            _ = try DashboardLayoutCollection(layouts: merged.sharedLayouts).validated()
            _ = try merged.sharedDeployment.validated()
        } catch { throw CombineFailure.limits }

        let state = try DashboardSyncFingerprints(layouts: merged.sharedLayouts, deployment: merged.sharedDeployment)
        let remoteState = try DashboardSyncFingerprints(layouts: remote.layouts, deployment: remote.deployment)
        let needsWrite = state != remoteState || remote.collectionID == nil
        let payload = needsWrite
            ? makePayload(layouts: merged.sharedLayouts, deployment: merged.sharedDeployment, replacing: remote)
            : remote
        // Every check that can fail runs before the first write.
        let size = try encodedSize(of: payload)
        if merged.displacesLocalContent {
            try backup.stash(localSnapshot(), reservedBytes: backup === cloudHistory ? size : 0)
        }
        let active = configuration.activeLayoutID
        try applyLocally(layouts: merged.localLayouts, deployment: merged.localDeployment,
                         activeLayoutID: merged.renamedLayoutIDs[active] ?? active)
        if needsWrite { try write(payload, size: size) }
        if merged.displacesLocalContent { notice = Self.notice(for: merged) }
        try finish(with: payload, state: state)
    }

    /// Makes this device's configuration the synced copy, starting a data set when there is none.
    private func replaceICloud(_ remote: DashboardSyncPayload?) throws {
        if let remote { link(to: remote) } else { record.collectionID = nil; record.sequence = 0; record.ancestors = [:] }
        let layouts = configuration.layouts.map(\.sharedForSync)
        let payload = makePayload(layouts: layouts, deployment: deployment.configuration, replacing: remote)
        let size = try encodedSize(of: payload)
        if let remote {
            let replaced = snapshot(layouts: remote.layouts, deployment: remote.deployment, revision: remote.revision,
                                    date: remote.updatedAt, device: "iCloud")
            do { try cloudHistory.stash(replaced, reservedBytes: size) }
            catch ICloudSyncHistoryError.budgetExceeded { try deviceBackup.stash(replaced) }
        }
        try write(payload, size: size)
        if remote == nil { createdCollectionThisSession = true }
        try finish(with: payload, state: .init(layouts: layouts, deployment: payload.deployment))
    }

    private func link(to remote: DashboardSyncPayload) {
        record.collectionID = remote.collectionID
        record.sequence = remote.clock[record.deviceID] ?? 0
        record.ancestors = [:]
    }

    private func makePayload(layouts: [NamedDashboardLayout], deployment: DeploymentConfiguration,
                             replacing remote: DashboardSyncPayload?) -> DashboardSyncPayload {
        // Only `remote`'s writes are claimed: anything missing from it is for its own device to merge again.
        var clock = remote?.clock ?? [:]
        clock[record.deviceID] = max(record.sequence, clock[record.deviceID] ?? 0) + 1
        while clock.count > DashboardSyncPayload.maximumClockEntries,
              let oldest = clock.filter({ $0.key != record.deviceID }).min(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
            clock[oldest.key] = nil
        }
        return DashboardSyncPayload(
            revision: (remote?.revision ?? record.revision) + 1, updatedAt: now(), originDeviceID: record.deviceID,
            collectionID: remote?.collectionID ?? record.collectionID ?? UUID().uuidString,
            clock: clock, layouts: layouts, deployment: deployment
        )
    }

    private func encodedSize(of payload: DashboardSyncPayload) throws -> Int {
        let size = try payload.encoded().count
        // The 1 MB quota covers the payload and its version history together.
        guard size <= ICloudSyncHistoryStore.kvsByteBudget else { throw DashboardSyncError.tooLarge }
        return size
    }

    private func write(_ payload: DashboardSyncPayload, size: Int) throws {
        try cloudHistory.trimHistory(reservedBytes: size)
        try coordinator.push(payload)
        record.sequence = payload.clock[record.deviceID] ?? record.sequence
    }

    private func finish(with payload: DashboardSyncPayload, state: DashboardSyncFingerprints) throws {
        record.collectionID = payload.collectionID
        record.needsAccountReview = false
        record.revision = payload.revision
        record.lastSyncedAt = now()
        record.lastChangeWasLocal = payload.originDeviceID == record.deviceID
        record.remember(state)
        status = .current
        try saveRecord()
    }

    // MARK: Local state

    private var hasLocalContentToShare: Bool {
        let layouts = configuration.layouts
        return layouts.count != 1 || !layouts[0].isUntouchedDefault || deployment.configuration != .empty
    }

    private func requireReadableLocalState() throws {
        // An unreadable store looks empty in memory; syncing it would delete everything elsewhere.
        guard configuration.hasReadableLayouts, deployment.hasReadableConfiguration else {
            throw DashboardSyncError.localConfigurationUnreadable
        }
    }

    private func applyLocally(layouts: [NamedDashboardLayout], deployment sources: DeploymentConfiguration,
                              activeLayoutID: String) throws {
        let local = DashboardSyncLocalState(
            activeLayoutID: activeLayoutID,
            visualDensity: configuration.configuration.resolvedVisualDensity,
            columnsOverride: configuration.configuration.columns
        ).reconciled(with: DashboardSyncPayload(originDeviceID: record.deviceID, layouts: layouts, deployment: sources))
        let previousLayouts = configuration.layouts
        let previousActiveID = configuration.activeLayoutID
        let changesLayouts = layouts != previousLayouts || local.activeLayoutID != previousActiveID
        if changesLayouts { try configuration.replaceLayouts(layouts, activeLayoutID: local.activeLayoutID) }
        guard sources != deployment.configuration else { return }
        do { try deployment.replace(with: sources) } catch {
            if changesLayouts { try? configuration.replaceLayouts(previousLayouts, activeLayoutID: previousActiveID) }
            throw error
        }
    }

    private func localSnapshot() -> ICloudSyncEnvelope {
        snapshot(layouts: configuration.layouts, deployment: deployment.configuration, revision: record.revision,
                 date: now(), device: deviceName())
    }

    private func snapshot(layouts: [NamedDashboardLayout], deployment: DeploymentConfiguration, revision: Int,
                          date: Date, device: String) -> ICloudSyncEnvelope {
        let shared = layouts.map(\.sharedForSync)
        let active = shared.first { $0.id == configuration.activeLayoutID } ?? shared.first
        return ICloudSyncEnvelope(revision: revision, updatedAt: date, deviceName: device,
                                  dashboard: active?.configuration ?? .standard, deployment: deployment, layouts: shared)
    }

    private func saveRecord() throws {
        let data = try DashboardJSONCoders.sortedEncoder.encode(record)
        deviceStore.set(data, forKey: Self.deviceRecordKey)
        publishRecord()
        guard deviceStore.data(forKey: Self.deviceRecordKey) == data else { throw DashboardSyncError.localStorageFull }
    }

    private func publishRecord() {
        isEnabled = record.isEnabled
        lastSyncedAt = record.lastSyncedAt
        revision = record.revision
        lastChangeWasLocal = record.lastChangeWasLocal
    }

    /// While paused or off, iCloud history may belong to another account and is not offered.
    private func reloadHistory() {
        let isLinked: Bool = switch status {
        case .current, .failed: record.isEnabled && !record.needsAccountReview
        case .unavailable, .off, .paused: false
        }
        hasICloudData = record.isEnabled && coordinator.store.data(forKey: coordinator.payloadKey) != nil
        let synced = isLinked ? (try? cloudHistory.loadHistory()) ?? [] : []
        let backups = (try? deviceBackup.loadHistory()) ?? []
        hasDeviceBackup = !backups.isEmpty
        history = synced + backups
        byteUsage = isLinked
            ? cloudHistory.estimatedByteUsage() + (coordinator.store.data(forKey: coordinator.payloadKey)?.count ?? 0)
            : 0
    }

    private static func notice(for merged: DashboardSyncMerge) -> String {
        var parts: [String] = []
        if !merged.conflicts.isEmpty {
            parts.append("Changed on two devices, now showing the iCloud version: \(merged.conflicts.joined(separator: ", ")).")
        }
        if !merged.removals.isEmpty {
            parts.append("Removed on another device: \(merged.removals.joined(separator: ", ")).")
        }
        return parts.joined(separator: " ") + " The previous version is in Version History."
    }
}

#if !os(Linux)
extension DashboardSyncEngine {
    /// The app's engine. A build without the capability never touches iCloud.
    public static func live(policy: CapabilityPolicy = .current, configuration: ConfigurationStore,
                            deployment: DeploymentStore, deviceName: @escaping @MainActor () -> String) -> DashboardSyncEngine {
        DashboardSyncEngine(
            policy: policy, configuration: configuration, deployment: deployment,
            cloudStore: policy.allows(.iCloudSync) ? UbiquitousKeyValueSyncStore() : InMemoryKeyValueSyncStore(),
            deviceStore: UserDefaultsKeyValueSyncStore(),
            changes: UbiquitousDashboardSyncChangeObserver(), deviceName: deviceName
        )
    }
}
#endif
