import Foundation

public enum DashboardSyncError: Error, LocalizedError, Equatable, Sendable {
    case invalid
    case tooLarge
    case unsupportedVersion(Int)
    case featureUnavailable(String)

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

    public var version: Int
    public var revision: Int
    public var updatedAt: Date
    public var originDeviceID: String
    public var layouts: [NamedDashboardLayout]
    public var deployment: DeploymentConfiguration

    public init(
        version: Int = DashboardSyncPayload.currentVersion,
        revision: Int = 0,
        updatedAt: Date = Date(),
        originDeviceID: String,
        layouts: [NamedDashboardLayout],
        deployment: DeploymentConfiguration = .empty
    ) {
        self.version = version
        self.revision = revision
        self.updatedAt = updatedAt
        self.originDeviceID = originDeviceID
        self.layouts = layouts
        self.deployment = deployment
    }

    @discardableResult
    public func validated() throws -> Self {
        guard version == Self.currentVersion else {
            throw DashboardSyncError.unsupportedVersion(version)
        }
        let trimmedOrigin = originDeviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard revision >= 0,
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

#if canImport(Foundation) && !os(Linux)
public final class UbiquitousKeyValueSyncStore: KeyValueSyncStore, @unchecked Sendable {
    private let store: NSUbiquitousKeyValueStore
    private let lock = NSLock()

    public init(store: NSUbiquitousKeyValueStore = .default) {
        self.store = store
    }

    public func data(forKey key: String) -> Data? {
        lock.withLock { store.data(forKey: key) }
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.withLock {
            if let data {
                store.set(data, forKey: key)
            } else {
                store.removeObject(forKey: key)
            }
        }
    }

    @discardableResult
    public func synchronize() -> Bool {
        lock.withLock { store.synchronize() }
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
