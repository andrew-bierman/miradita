import Foundation

/// History uses the same storage contract as the synced payload.
public typealias KeyValueHistoryStore = KeyValueSyncStore
#if !os(Linux)
public typealias UbiquitousKeyValueHistoryStore = UbiquitousKeyValueSyncStore
#endif

/// In-memory `KeyValueHistoryStore` for tests and previews.
public final class InMemoryKeyValueHistoryStore: KeyValueHistoryStore, @unchecked Sendable {
    private var storage: [String: Data] = [:]
    private let lock = NSLock()

    public init(initial: [String: Data] = [:]) {
        self.storage = initial
    }

    public func data(forKey key: String) -> Data? {
        lock.withLock { storage[key] }
    }

    public func set(_ value: Data?, forKey key: String) {
        lock.withLock {
            if let value {
                storage[key] = value
            } else {
                storage.removeValue(forKey: key)
            }
        }
    }

    @discardableResult
    public func synchronize() -> Bool {
        true
    }
}

/// Versioned sync envelope wrapping dashboard layout and source deployment configuration.
public struct ICloudSyncEnvelope: Codable, Equatable, Identifiable, Sendable {
    public static let currentSchemaVersion = 1

    public var id: UUID
    public var schemaVersion: Int
    public var revision: Int
    public var updatedAt: Date
    public var deviceName: String
    public var dashboard: DashboardConfiguration
    public var deployment: DeploymentConfiguration
    /// Every saved layout at that moment. Snapshots from earlier builds hold only `dashboard`.
    public var layouts: [NamedDashboardLayout]?

    public init(
        id: UUID = UUID(),
        schemaVersion: Int = Self.currentSchemaVersion,
        revision: Int,
        updatedAt: Date = .now,
        deviceName: String,
        dashboard: DashboardConfiguration,
        deployment: DeploymentConfiguration,
        layouts: [NamedDashboardLayout]? = nil
    ) {
        self.layouts = layouts
        self.id = id
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.updatedAt = updatedAt
        let trimmedDevice = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.deviceName = trimmedDevice.isEmpty ? "This Device" : trimmedDevice
        self.dashboard = dashboard
        self.deployment = deployment
    }

    public func validated() throws -> Self {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw ICloudSyncHistoryError.unsupportedSchemaVersion(schemaVersion)
        }
        guard revision >= 0 else {
            throw ICloudSyncHistoryError.invalidEnvelope
        }
        _ = try deployment.validated()
        if let layouts { _ = try DashboardLayoutCollection(layouts: layouts).validated() }
        return self
    }

    /// Last-write-wins ordering by `(updatedAt, revision)`.
    public static func isNewer(_ lhs: Self, than rhs: Self) -> Bool {
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt > rhs.updatedAt
        }
        return lhs.revision > rhs.revision
    }

    public func hasSameConfiguration(as other: Self) -> Bool {
        dashboard == other.dashboard && deployment == other.deployment && layouts == other.layouts
    }
}

public enum ICloudSyncHistoryError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case invalidEnvelope
    case snapshotNotFound(UUID)
    case budgetExceeded

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let version):
            "iCloud sync snapshot uses unsupported schema version \(version)."
        case .invalidEnvelope:
            "The iCloud sync snapshot could not be validated."
        case .snapshotNotFound:
            "The selected version history snapshot is no longer available."
        case .budgetExceeded:
            "The configuration exceeds the iCloud Key-Value Store 1 MB budget."
        }
    }
}

public struct ICloudSyncResolution: Equatable, Sendable {
    public let active: ICloudSyncEnvelope
    public let displaced: ICloudSyncEnvelope?
    public let acceptedCandidate: Bool
    public let history: [ICloudSyncEnvelope]

    public init(
        active: ICloudSyncEnvelope,
        displaced: ICloudSyncEnvelope?,
        acceptedCandidate: Bool,
        history: [ICloudSyncEnvelope]
    ) {
        self.active = active
        self.displaced = displaced
        self.acceptedCandidate = acceptedCandidate
        self.history = history
    }
}

/// Manages the active iCloud KVS envelope and a rolling ring buffer of displaced/previous snapshots.
public final class ICloudSyncHistoryStore: @unchecked Sendable {
    public static let currentEnvelopeKey = "miradita.icloud.sync.current.v1"
    public static let historyKey = "miradita.icloud.sync.history.v1"
    public static let defaultMaxHistoryCount = 20
    public static let kvsByteBudget = 900_000

    private let store: any KeyValueHistoryStore
    private let maxHistoryCount: Int
    private let byteBudget: Int
    private let lock = NSLock()

    public init(
        store: any KeyValueHistoryStore = UbiquitousKeyValueHistoryStore(),
        maxHistoryCount: Int = defaultMaxHistoryCount,
        byteBudget: Int = kvsByteBudget
    ) {
        self.store = store
        self.maxHistoryCount = max(1, maxHistoryCount)
        self.byteBudget = max(1_024, byteBudget)
    }

    public func loadCurrent() throws -> ICloudSyncEnvelope? {
        try lock.withLock {
            try loadCurrentLocked()
        }
    }

    public func loadHistory() throws -> [ICloudSyncEnvelope] {
        try lock.withLock {
            try loadHistoryLocked()
        }
    }

    public func estimatedByteUsage() -> Int {
        lock.withLock {
            let currentBytes = store.data(forKey: Self.currentEnvelopeKey)?.count ?? 0
            let historyBytes = store.data(forKey: Self.historyKey)?.count ?? 0
            return currentBytes + historyBytes
        }
    }

    /// Saves a version before it is replaced, dropping only older versions to make room.
    /// Throws instead of returning when this version itself cannot be kept.
    public func stash(_ snapshot: ICloudSyncEnvelope, reservedBytes: Int = 0) throws {
        let snapshot = try snapshot.validated()
        try lock.withLock {
            let history = try loadHistoryLocked()
            guard !history.contains(where: { $0.hasSameConfiguration(as: snapshot) }) else { return }
            try persistHistoryLocked(stashing(snapshot, into: history), keeping: 1, reservedBytes: reservedBytes)
        }
    }

    /// Drops the oldest versions until the rest fit beside `reservedBytes` of other data.
    public func trimHistory(reservedBytes: Int) throws {
        try lock.withLock {
            guard let stored = store.data(forKey: Self.historyKey), stored.count + reservedBytes > byteBudget else { return }
            try persistHistoryLocked(loadHistoryLocked(), keeping: 0, reservedBytes: reservedBytes)
        }
    }

    /// Removes every version, including the snapshot format of earlier builds.
    public func removeAll() {
        lock.withLock {
            store.set(nil, forKey: Self.currentEnvelopeKey)
            store.set(nil, forKey: Self.historyKey)
            _ = store.synchronize()
        }
    }

    private func persistHistoryLocked(_ history: [ICloudSyncEnvelope], keeping minimum: Int, reservedBytes: Int) throws {
        let encoder = DashboardJSONCoders.encoder
        let reserved = reservedBytes + (store.data(forKey: Self.currentEnvelopeKey)?.count ?? 0)
        let encodedItems = try history.map { try encoder.encode($0) }
        var keepCount = encodedItems.count
        var totalBytes = Self.jsonArrayByteCount(encodedItems)
        while totalBytes + reserved > byteBudget, keepCount > minimum {
            let dropped = encodedItems[keepCount - 1].count
            keepCount -= 1
            totalBytes -= dropped + (keepCount > 0 ? 1 : 0)
        }
        guard keepCount == 0 || totalBytes + reserved <= byteBudget else { throw ICloudSyncHistoryError.budgetExceeded }
        if keepCount == 0 {
            store.set(nil, forKey: Self.historyKey)
            _ = store.synchronize()
            return
        }
        let data = Self.assembleJSONArray(encodedItems.prefix(keepCount), exactByteCount: totalBytes)
        store.set(data, forKey: Self.historyKey)
        _ = store.synchronize()
        guard store.data(forKey: Self.historyKey) == data else { throw ICloudSyncHistoryError.budgetExceeded }
    }

    /// Pushes a local candidate envelope into KVS using last-write-wins by `(updatedAt, revision)`.
    /// Any displaced version is automatically stashed into the rolling history ring buffer.
    @discardableResult
    public func push(_ candidate: ICloudSyncEnvelope) throws -> ICloudSyncResolution {
        let validCandidate = try candidate.validated()
        return try lock.withLock {
            let existing = try loadCurrentLocked()
            var history = try loadHistoryLocked()

            guard let existing else {
                let persistedHistory = try persistLocked(current: validCandidate, history: history)
                return ICloudSyncResolution(
                    active: validCandidate,
                    displaced: nil,
                    acceptedCandidate: true,
                    history: persistedHistory
                )
            }

            if ICloudSyncEnvelope.isNewer(validCandidate, than: existing) {
                if !validCandidate.hasSameConfiguration(as: existing) {
                    history = stashing(existing, into: history)
                }
                let persistedHistory = try persistLocked(current: validCandidate, history: history)
                return ICloudSyncResolution(
                    active: validCandidate,
                    displaced: existing,
                    acceptedCandidate: true,
                    history: persistedHistory
                )
            }

            var displaced: ICloudSyncEnvelope?
            if validCandidate.id != existing.id && !validCandidate.hasSameConfiguration(as: existing) {
                history = stashing(validCandidate, into: history)
                displaced = validCandidate
            }
            let persistedHistory = try persistLocked(current: existing, history: history)
            return ICloudSyncResolution(
                active: existing,
                displaced: displaced,
                acceptedCandidate: false,
                history: persistedHistory
            )
        }
    }

    /// Reconciles an optional local envelope against the current KVS envelope.
    /// Last-write-wins by `(updatedAt, revision)` and stashes any displaced version.
    public func pull(local: ICloudSyncEnvelope?) throws -> ICloudSyncResolution? {
        let validLocal = try local?.validated()
        return try lock.withLock {
            let remote = try loadCurrentLocked()
            var history = try loadHistoryLocked()

            switch (validLocal, remote) {
            case (nil, nil):
                return nil
            case (nil, let remote?):
                return ICloudSyncResolution(
                    active: remote,
                    displaced: nil,
                    acceptedCandidate: false,
                    history: history
                )
            case (let local?, nil):
                let persistedHistory = try persistLocked(current: local, history: history)
                return ICloudSyncResolution(
                    active: local,
                    displaced: nil,
                    acceptedCandidate: true,
                    history: persistedHistory
                )
            case (let local?, let remote?):
                if ICloudSyncEnvelope.isNewer(local, than: remote) {
                    if !local.hasSameConfiguration(as: remote) {
                        history = stashing(remote, into: history)
                    }
                    let persistedHistory = try persistLocked(current: local, history: history)
                    return ICloudSyncResolution(
                        active: local,
                        displaced: remote,
                        acceptedCandidate: true,
                        history: persistedHistory
                    )
                }

                if ICloudSyncEnvelope.isNewer(remote, than: local) {
                    var displaced: ICloudSyncEnvelope?
                    if !remote.hasSameConfiguration(as: local) {
                        history = stashing(local, into: history)
                        displaced = local
                    }
                    let persistedHistory = try persistLocked(current: remote, history: history)
                    return ICloudSyncResolution(
                        active: remote,
                        displaced: displaced,
                        acceptedCandidate: false,
                        history: persistedHistory
                    )
                }

                // Exact tie on (updatedAt, revision): keep remote as canonical, stash differing local.
                var displaced: ICloudSyncEnvelope?
                if local.id != remote.id && !local.hasSameConfiguration(as: remote) {
                    history = stashing(local, into: history)
                    displaced = local
                }
                let persistedHistory = try persistLocked(current: remote, history: history)
                return ICloudSyncResolution(
                    active: remote,
                    displaced: displaced,
                    acceptedCandidate: false,
                    history: persistedHistory
                )
            }
        }
    }

    /// Restores a snapshot from history as the new active envelope, stashing the current active version.
    @discardableResult
    public func restore(
        snapshotID: UUID,
        deviceName: String,
        now: Date = .now
    ) throws -> ICloudSyncResolution {
        try lock.withLock {
            let current = try loadCurrentLocked()
            var history = try loadHistoryLocked()
            guard let target = history.first(where: { $0.id == snapshotID }) else {
                throw ICloudSyncHistoryError.snapshotNotFound(snapshotID)
            }

            if let current {
                history = stashing(current, into: history)
            }

            let nextRevision = max(current?.revision ?? 0, target.revision) + 1
            let restored = try ICloudSyncEnvelope(
                revision: nextRevision,
                updatedAt: now,
                deviceName: deviceName,
                dashboard: target.dashboard,
                deployment: target.deployment,
                layouts: target.layouts
            ).validated()

            let persistedHistory = try persistLocked(current: restored, history: history)
            return ICloudSyncResolution(
                active: restored,
                displaced: current,
                acceptedCandidate: true,
                history: persistedHistory
            )
        }
    }

    private func loadCurrentLocked() throws -> ICloudSyncEnvelope? {
        guard let data = store.data(forKey: Self.currentEnvelopeKey) else { return nil }
        do {
            return try DashboardJSONCoders.decoder.decode(ICloudSyncEnvelope.self, from: data).validated()
        } catch let error as ICloudSyncHistoryError {
            throw error
        } catch {
            throw ICloudSyncHistoryError.invalidEnvelope
        }
    }

    private func loadHistoryLocked() throws -> [ICloudSyncEnvelope] {
        guard let data = store.data(forKey: Self.historyKey) else { return [] }
        do {
            let decoded = try DashboardJSONCoders.decoder.decode([ICloudSyncEnvelope].self, from: data)
            return try decoded.map { try $0.validated() }
        } catch let error as ICloudSyncHistoryError {
            throw error
        } catch {
            throw ICloudSyncHistoryError.invalidEnvelope
        }
    }

    private func stashing(_ snapshot: ICloudSyncEnvelope, into history: [ICloudSyncEnvelope]) -> [ICloudSyncEnvelope] {
        var updated = history.filter { $0.id != snapshot.id }
        updated.insert(snapshot, at: 0)
        if updated.count > maxHistoryCount {
            updated = Array(updated.prefix(maxHistoryCount))
        }
        return updated
    }

    private func persistLocked(current: ICloudSyncEnvelope, history: [ICloudSyncEnvelope]) throws -> [ICloudSyncEnvelope] {
        let encoder = DashboardJSONCoders.encoder
        let currentData = try encoder.encode(current)
        guard currentData.count <= byteBudget else {
            throw ICloudSyncHistoryError.budgetExceeded
        }

        let capped = Array(history.prefix(maxHistoryCount))
        let encodedItems = try capped.map { try encoder.encode($0) }
        let available = byteBudget - currentData.count
        var keepCount = encodedItems.count
        var totalBytes = Self.jsonArrayByteCount(encodedItems)
        while totalBytes > available, keepCount > 0 {
            let dropped = encodedItems[keepCount - 1].count
            keepCount -= 1
            totalBytes -= dropped + (keepCount > 0 ? 1 : 0)
        }

        let trimmedHistory = Array(capped.prefix(keepCount))
        let historyData = Self.assembleJSONArray(encodedItems.prefix(keepCount), exactByteCount: totalBytes)

        store.set(currentData, forKey: Self.currentEnvelopeKey)
        store.set(historyData, forKey: Self.historyKey)
        _ = store.synchronize()
        return trimmedHistory
    }

    private static func jsonArrayByteCount(_ items: [Data]) -> Int {
        guard !items.isEmpty else { return 2 }
        var total = 2 + (items.count - 1)
        for item in items { total += item.count }
        return total
    }

    private static func assembleJSONArray(_ items: ArraySlice<Data>, exactByteCount: Int) -> Data {
        guard !items.isEmpty else { return Data([0x5B, 0x5D]) }
        var result = Data()
        result.reserveCapacity(exactByteCount)
        result.append(0x5B)
        var first = true
        for item in items {
            if !first { result.append(0x2C) }
            first = false
            result.append(item)
        }
        result.append(0x5D)
        return result
    }
}
