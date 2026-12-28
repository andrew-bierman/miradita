import Foundation

/// Policy gate for optional iCloud features so Release builds never enable Keychain sync
/// from a leftover UserDefaults preference.
public enum DashboardSyncPolicy {
    public static let keychainSyncPreferenceKey = "miradita.icloud.keychain.sync.v1"

    public static func keychainSyncEnabled(policy: CapabilityPolicy, preferenceEnabled: Bool) -> Bool {
        policy.allows(.iCloudSync) && preferenceEnabled
    }
}

public enum DashboardSyncError: Error, LocalizedError, Equatable, Sendable {
    case invalid
    case tooLarge
    case unsupportedVersion(Int)
    case featureUnavailable(String)
    case localConfigurationUnreadable
    case localStorageFull

    public var errorDescription: String? {
        switch self {
        case .invalid:
            "Sync payload is invalid."
        case .tooLarge:
            "Sync payload exceeds the 1 MiB iCloud key-value storage limit."
        case .unsupportedVersion(let version):
            "Sync payload version \(version) is not supported by this build."
        case .featureUnavailable(let reason):
            reason
        case .localConfigurationUnreadable:
            "Saved dashboards or sources on this device could not be read, so nothing was synced. Recover them in Settings first."
        case .localStorageFull:
            "This device's saved settings are full. Nothing was replaced. Remove an unused layout before trying again."
        }
    }
}

/// Device-local presentation and selection state that never leaves the device.
public struct DashboardSyncLocalState: Codable, Equatable, Sendable {
    public var activeLayoutID: String
    public var visualDensity: DashboardConfiguration.VisualDensity
    public var columnsOverride: Int?

    public init(
        activeLayoutID: String,
        visualDensity: DashboardConfiguration.VisualDensity = .standard,
        columnsOverride: Int? = nil
    ) {
        self.activeLayoutID = activeLayoutID
        self.visualDensity = visualDensity
        self.columnsOverride = columnsOverride
    }

    /// Preserves device-local density, column override, and active layout selection when still present.
    public func reconciled(with payload: DashboardSyncPayload) -> DashboardSyncLocalState {
        let resolvedActiveID = payload.layouts.contains(where: { $0.id == activeLayoutID })
            ? activeLayoutID
            : (payload.layouts.first?.id ?? activeLayoutID)
        return DashboardSyncLocalState(
            activeLayoutID: resolvedActiveID,
            visualDensity: visualDensity,
            columnsOverride: columnsOverride
        )
    }
}

public enum DashboardSyncMergeSource: String, Equatable, Sendable {
    case unchanged
    case local
    case remote
}

public struct DashboardSyncMergeResult: Equatable, Sendable {
    public let payload: DashboardSyncPayload
    public let source: DashboardSyncMergeSource

    public init(payload: DashboardSyncPayload, source: DashboardSyncMergeSource) {
        self.payload = payload
        self.source = source
    }
}

/// Versioned shared configuration synced across devices. Never contains credentials or device-local state.
public struct DashboardSyncPayload: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let maximumBytes = 1_048_576
    public static let maximumClockEntries = 64
    private static let counterRange = 0...(1 << 53)

    public var version: Int
    public var revision: Int
    public var updatedAt: Date
    public var originDeviceID: String
    /// Identifies one synced data set, so a different iCloud account is never mistaken for this one.
    public var collectionID: String?
    /// The latest write from each device that this payload includes. iCloud keeps only one of two
    /// competing writes; a device missing from here knows its own changes must be merged again.
    public var clock: [String: Int]
    public var layouts: [NamedDashboardLayout]
    public var deployment: DeploymentConfiguration

    public init(
        version: Int = DashboardSyncPayload.currentVersion,
        revision: Int = 0,
        updatedAt: Date = Date(),
        originDeviceID: String,
        collectionID: String? = nil,
        clock: [String: Int] = [:],
        layouts: [NamedDashboardLayout],
        deployment: DeploymentConfiguration = .empty
    ) {
        self.version = version
        self.revision = revision
        self.updatedAt = updatedAt
        self.originDeviceID = originDeviceID
        self.collectionID = collectionID
        self.clock = clock
        self.layouts = layouts
        self.deployment = deployment
    }

    @discardableResult
    public func validated() throws -> Self {
        guard version == Self.currentVersion else {
            throw DashboardSyncError.unsupportedVersion(version)
        }
        let trimmedOrigin = originDeviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.counterRange.contains(revision),
              clock.count <= Self.maximumClockEntries,
              clock.allSatisfy({ !$0.key.isEmpty && $0.key.count <= 128 && Self.counterRange.contains($0.value) }),
              collectionID.map({ !$0.isEmpty && $0.count <= 128 }) ?? true,
              !trimmedOrigin.isEmpty,
              trimmedOrigin.count <= 128,
              updatedAt.timeIntervalSince1970.isFinite else {
            throw DashboardSyncError.invalid
        }
        _ = try DashboardLayoutCollection(layouts: layouts).validated()
        _ = try deployment.validated()
        return self
    }

    public func encoded() throws -> Data {
        _ = try validated()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumBytes else {
            throw DashboardSyncError.tooLarge
        }
        return data
    }

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else {
            throw DashboardSyncError.tooLarge
        }
        // Read the version alone first: a newer format may not match this build's fields.
        struct Header: Decodable { let version: Int }
        if let header = try? JSONDecoder().decode(Header.self, from: data), header.version != currentVersion {
            throw DashboardSyncError.unsupportedVersion(header.version)
        }
        let decoded: DashboardSyncPayload
        do {
            decoded = try JSONDecoder().decode(Self.self, from: data)
        } catch {
            throw DashboardSyncError.invalid
        }
        return try decoded.validated()
    }

    /// Deterministic conflict resolution ordered by (revision, updatedAt, originDeviceID).
    public func merged(with remote: DashboardSyncPayload) -> DashboardSyncMergeResult {
        if self == remote {
            return DashboardSyncMergeResult(payload: self, source: .unchanged)
        }
        if remote.revision != revision {
            return remote.revision > revision
                ? DashboardSyncMergeResult(payload: remote, source: .remote)
                : DashboardSyncMergeResult(payload: self, source: .local)
        }
        if remote.updatedAt != updatedAt {
            return remote.updatedAt > updatedAt
                ? DashboardSyncMergeResult(payload: remote, source: .remote)
                : DashboardSyncMergeResult(payload: self, source: .local)
        }
        return remote.originDeviceID > originDeviceID
            ? DashboardSyncMergeResult(payload: remote, source: .remote)
            : DashboardSyncMergeResult(payload: self, source: .local)
    }
}

public protocol KeyValueSyncStore: Sendable {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    @discardableResult func synchronize() -> Bool
}

public final class InMemoryKeyValueSyncStore: KeyValueSyncStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]
    private(set) var synchronizeCount = 0

    public init() {}

    public func data(forKey key: String) -> Data? {
        lock.withLock { storage[key] }
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.withLock { storage[key] = data }
    }

    @discardableResult
    public func synchronize() -> Bool {
        lock.withLock {
            synchronizeCount += 1
            return true
        }
    }
}

/// Device-local storage. A write that would exceed the platform's preferences budget is skipped,
/// so callers that need the value must read it back.
public final class UserDefaultsKeyValueSyncStore: KeyValueSyncStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let storageBudgetBytes: Int?

    public init(defaults: UserDefaults = .standard, storageBudgetBytes: Int? = UserDefaultsStorageBudget.platformMaximumBytes) {
        self.defaults = defaults
        self.storageBudgetBytes = storageBudgetBytes
    }

    public func data(forKey key: String) -> Data? {
        defaults.data(forKey: key)
    }

    public func set(_ data: Data?, forKey key: String) {
        guard let data else {
            defaults.removeObject(forKey: key)
            return
        }
        guard (try? UserDefaultsStorageBudget.validate(current: defaults.dictionaryRepresentation(), setting: [key: data],
                                                       maximumBytes: storageBudgetBytes)) != nil else { return }
        defaults.set(data, forKey: key)
    }

    @discardableResult
    public func synchronize() -> Bool { true }
}

#if canImport(Foundation) && !os(Linux)
public final class UbiquitousKeyValueSyncStore: KeyValueSyncStore, @unchecked Sendable {
    private let makeStore: (() -> NSUbiquitousKeyValueStore)?
    private var store: NSUbiquitousKeyValueStore?
    private let lock = NSLock()

    public init() {
        self.makeStore = { .default }
    }

    public init(store: NSUbiquitousKeyValueStore) {
        self.makeStore = nil
        self.store = store
    }

    private func resolvedStoreLocked() -> NSUbiquitousKeyValueStore {
        if let store { return store }
        let created = makeStore?() ?? .default
        store = created
        return created
    }

    public func data(forKey key: String) -> Data? {
        lock.withLock { resolvedStoreLocked().data(forKey: key) }
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.withLock {
            let store = resolvedStoreLocked()
            if let data {
                store.set(data, forKey: key)
            } else {
                store.removeObject(forKey: key)
            }
        }
    }

    @discardableResult
    public func synchronize() -> Bool {
        lock.withLock { resolvedStoreLocked().synchronize() }
    }
}
#endif

public struct DashboardSyncOutcome: Equatable, Sendable {
    public let payload: DashboardSyncPayload
    public let localState: DashboardSyncLocalState
    public let source: DashboardSyncMergeSource

    public init(
        payload: DashboardSyncPayload,
        localState: DashboardSyncLocalState,
        source: DashboardSyncMergeSource
    ) {
        self.payload = payload
        self.localState = localState
        self.source = source
    }
}

public struct DashboardSyncCoordinator: Sendable {
    public static let defaultPayloadKey = "dashboard.sync.payload.v1"

    public let policy: CapabilityPolicy
    public let store: any KeyValueSyncStore
    public let payloadKey: String

    public init(
        policy: CapabilityPolicy = .current,
        store: any KeyValueSyncStore,
        payloadKey: String = DashboardSyncCoordinator.defaultPayloadKey
    ) {
        self.policy = policy
        self.store = store
        self.payloadKey = payloadKey
    }

    public var isEnabled: Bool {
        policy.allows(.iCloudSync)
    }

    private func requireEnabled() throws {
        guard isEnabled else {
            throw DashboardSyncError.featureUnavailable(
                "iCloud sync is unavailable in this build. Local configuration remains unchanged."
            )
        }
    }

    public func push(_ payload: DashboardSyncPayload) throws {
        try requireEnabled()
        let data = try payload.encoded()
        store.set(data, forKey: payloadKey)
        store.synchronize()
    }

    public func pull() throws -> DashboardSyncPayload? {
        try requireEnabled()
        guard let data = store.data(forKey: payloadKey) else {
            return nil
        }
        return try DashboardSyncPayload.decode(data)
    }

    public func sync(
        local: DashboardSyncPayload?,
        localState: DashboardSyncLocalState
    ) throws -> DashboardSyncOutcome? {
        try requireEnabled()
        let remote = try pull()
        switch (local, remote) {
        case (nil, nil):
            return nil
        case (let local?, nil):
            try push(local)
            return DashboardSyncOutcome(
                payload: local,
                localState: localState.reconciled(with: local),
                source: .local
            )
        case (nil, let remote?):
            return DashboardSyncOutcome(
                payload: remote,
                localState: localState.reconciled(with: remote),
                source: .remote
            )
        case (let local?, let remote?):
            let merged = local.merged(with: remote)
            if merged.source == .local {
                try push(merged.payload)
            }
            return DashboardSyncOutcome(
                payload: merged.payload,
                localState: localState.reconciled(with: merged.payload),
                source: merged.source
            )
        }
    }
}
