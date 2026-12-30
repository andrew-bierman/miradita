import CryptoKit
import Foundation

/// Content digests of one shared state. A device keeps these as merge ancestors instead of
/// a second copy of every dashboard, which would not fit the tvOS preferences budget.
struct DashboardSyncFingerprints: Codable, Equatable, Sendable {
    var layouts: [String: String] = [:]
    var layoutOrder: [String] = []
    var sources: [String: String] = [:]
    var sourceOrder: [String] = []
    var board: String?

    static let empty = DashboardSyncFingerprints()

    private init() {}

    init(layouts: [NamedDashboardLayout], deployment: DeploymentConfiguration) throws {
        for layout in layouts { self.layouts[layout.id] = try layout.syncFingerprint() }
        layoutOrder = layouts.map(\.id)
        for source in deployment.sources { sources[source.id] = try source.syncFingerprint() }
        sourceOrder = deployment.sources.map(\.id)
        board = deployment.boardURL?.absoluteString
    }

    private static let sortedEncoderKey = "DashboardCore.SyncFingerprints.sortedEncoder"
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    private static var sortedEncoder: JSONEncoder {
        if let existing = Thread.current.threadDictionary[sortedEncoderKey] as? JSONEncoder {
            return existing
        }
        let created = JSONEncoder()
        created.outputFormatting = [.sortedKeys]
        Thread.current.threadDictionary[sortedEncoderKey] = created
        return created
    }

    fileprivate static func digest(_ value: some Encodable) throws -> String {
        let hash = SHA256.hash(data: try sortedEncoder.encode(value))
        var bytes: [UInt8] = []
        bytes.reserveCapacity(32)
        var count = 0
        for byte in hash {
            if count == 16 { break }
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0F)])
            count += 1
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

extension NamedDashboardLayout {
    private struct SharedContent: Encodable {
        let name: String
        let configuration: DashboardConfiguration
        let ownership: DashboardLayoutOwnership?
    }

    /// Import evidence is a per-device inspection record of a remote board, not configuration to share.
    var sharedForSync: Self {
        var shared = self
        shared.configuration.importEvidence = nil
        return shared
    }

    /// Ignores identity and every device-specific field, so a density, paging, or column choice is never an edit to share.
    func syncFingerprint() throws -> String {
        var content = sharedForSync
        content.configuration.columns = 1
        content.configuration.visualDensity = nil
        content.configuration.screenPaging = nil
        content.ownership?.overrides.columns = .inherit
        content.ownership?.overrides.visualDensity = .inherit
        content.ownership?.overrides.screenPaging = .inherit
        return try DashboardSyncFingerprints.digest(
            SharedContent(name: content.name, configuration: content.configuration, ownership: content.ownership)
        )
    }

    /// Takes shared content from `self` and screen-specific choices from the other copy of the same layout.
    func keepingPresentation(of other: Self) -> Self {
        var result = self
        result.configuration.columns = other.configuration.columns
        result.configuration.visualDensity = other.configuration.visualDensity
        result.configuration.screenPaging = other.configuration.screenPaging
        result.configuration.importEvidence = other.configuration.importEvidence
        if result.ownership?.baseline != nil {
            result.ownership?.overrides.columns = other.ownership?.overrides.columns ?? .inherit
            result.ownership?.overrides.visualDensity = other.ownership?.overrides.visualDensity ?? .inherit
            result.ownership?.overrides.screenPaging = other.ownership?.overrides.screenPaging ?? .inherit
        }
        return result
    }

    /// The untouched board every new installation starts with.
    var isUntouchedDefault: Bool {
        name == "Everyday" && configuration == .standard && ownership == nil
    }
}

extension OperationalSource {
    func syncFingerprint() throws -> String {
        var content = self
        content.authorization = nil
        return try DashboardSyncFingerprints.digest(content)
    }

    /// A credential reference points into one device's Keychain, so each copy keeps its own while the server is unchanged.
    func keepingAuthorization(of other: Self) -> Self {
        var result = self
        if DashboardSyncMerge.sameOrigin(endpoint, other.endpoint) { result.authorization = other.authorization }
        return result
    }
}

/// Three-way merge of dashboards and sources, keyed by their stable IDs.
///
/// Changes made on only one side are combined. When both sides changed the same item, the iCloud
/// version keeps the item and the caller must save the local version before applying the result.
struct DashboardSyncMerge: Equatable, Sendable {
    /// Content for iCloud, carrying the shared presentation defaults.
    var sharedLayouts: [NamedDashboardLayout]
    var sharedDeployment: DeploymentConfiguration
    /// Content for this device, carrying its own presentation and credential references.
    var localLayouts: [NamedDashboardLayout]
    var localDeployment: DeploymentConfiguration
    /// Local layouts recognized as an identical iCloud layout during a first merge.
    var renamedLayoutIDs: [String: String] = [:]
    /// Items edited on both sides, by display name.
    var conflicts: [String] = []
    /// Items deleted on another device, by display name.
    var removals: [String] = []

    var displacesLocalContent: Bool { !conflicts.isEmpty || !removals.isEmpty }

    private enum Side { case same, local, remote, conflict }

    init(localLayouts: [NamedDashboardLayout], localDeployment: DeploymentConfiguration,
         remoteLayouts: [NamedDashboardLayout], remoteDeployment: DeploymentConfiguration,
         base: DashboardSyncFingerprints) throws {
        var localLayouts = localLayouts
        var remoteLayouts = remoteLayouts
        if base == .empty {
            try Self.prepareFirstMerge(local: &localLayouts, remote: &remoteLayouts, renamed: &renamedLayoutIDs)
        }
        let local = try DashboardSyncFingerprints(layouts: localLayouts, deployment: localDeployment)
        let remote = try DashboardSyncFingerprints(layouts: remoteLayouts, deployment: remoteDeployment)

        // Layouts
        let localByID = Dictionary(uniqueKeysWithValues: localLayouts.map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remoteLayouts.map { ($0.id, $0) })
        var layouts: [(shared: NamedDashboardLayout, local: NamedDashboardLayout, isLocal: Bool)] = []
        for id in Self.order(local: local.layoutOrder, remote: remote.layoutOrder, base: base.layoutOrder) {
            let mine = localByID[id], theirs = remoteByID[id]
            let side = Self.side(local: local.layouts[id], remote: remote.layouts[id], base: base.layouts[id])
            switch side {
            case .same:
                if let mine, let theirs { layouts.append((theirs, mine, false)) }
            case .local:
                if let mine {
                    let shared = mine.sharedForSync
                    layouts.append((theirs.map { shared.keepingPresentation(of: $0) } ?? shared, mine, true))
                }
            case .remote, .conflict:
                if let theirs {
                    layouts.append((theirs, mine.map { theirs.keepingPresentation(of: $0) } ?? theirs, false))
                    if side == .conflict { conflicts.append(mine?.name ?? theirs.name) }
                } else if let mine {
                    removals.append(mine.name)
                }
            }
        }
        if layouts.isEmpty {
            // Each side deleted the other's last dashboard. Keep the iCloud ones rather than none.
            layouts = remoteLayouts.map { layout in
                (layout, localByID[layout.id].map { layout.keepingPresentation(of: $0) } ?? layout, false)
            }
        }
        // Names are unique within a collection; only this device's additions are renamed.
        var names = Set(layouts.filter { !$0.isLocal }.map { Self.nameKey($0.shared.name) })
        for index in layouts.indices where layouts[index].isLocal {
            let name = Self.uniqueName(layouts[index].local.name, taken: names)
            layouts[index].shared.name = name
            layouts[index].local.name = name
            names.insert(Self.nameKey(name))
        }

        // Sources
        let localSources = Dictionary(uniqueKeysWithValues: localDeployment.sources.map { ($0.id, $0) })
        let remoteSources = Dictionary(uniqueKeysWithValues: remoteDeployment.sources.map { ($0.id, $0) })
        var sharedSources: [OperationalSource] = []
        var deviceSources: [OperationalSource] = []
        for id in Self.order(local: local.sourceOrder, remote: remote.sourceOrder, base: base.sourceOrder) {
            let mine = localSources[id], theirs = remoteSources[id]
            let side = Self.side(local: local.sources[id], remote: remote.sources[id], base: base.sources[id])
            switch side {
            case .same:
                if let mine, let theirs { sharedSources.append(theirs); deviceSources.append(mine) }
            case .local:
                if let mine {
                    sharedSources.append(theirs.map { mine.keepingAuthorization(of: $0) } ?? mine)
                    deviceSources.append(mine)
                }
            case .remote, .conflict:
                if let theirs {
                    sharedSources.append(theirs)
                    deviceSources.append(mine.map { theirs.keepingAuthorization(of: $0) } ?? theirs)
                    if side == .conflict { conflicts.append(mine?.title ?? theirs.title) }
                } else if let mine {
                    removals.append(mine.title)
                }
            }
        }

        // Board endpoint
        var sharedBoard = remoteDeployment
        var deviceBoard = localDeployment
        let boardSide = Self.side(local: local.board, remote: remote.board, base: base.board)
        switch boardSide {
        case .same: break
        case .local: sharedBoard = Self.board(of: localDeployment, keepingAuthorizationOf: remoteDeployment)
        case .remote, .conflict:
            deviceBoard = Self.board(of: remoteDeployment, keepingAuthorizationOf: localDeployment)
            if boardSide == .conflict { conflicts.append("Board endpoint") }
            else if remoteDeployment.boardURL == nil { removals.append("Board endpoint") }
        }

        sharedLayouts = layouts.map(\.shared)
        self.localLayouts = layouts.map(\.local)
        sharedDeployment = DeploymentConfiguration(boardURL: sharedBoard.boardURL, sources: sharedSources,
                                                   boardAuthorization: sharedBoard.boardAuthorization)
        self.localDeployment = DeploymentConfiguration(boardURL: deviceBoard.boardURL, sources: deviceSources,
                                                       boardAuthorization: deviceBoard.boardAuthorization)
    }

    /// Puts shared content on a device without disturbing its presentation or credential references.
    static func adopting(layouts: [NamedDashboardLayout], over local: [NamedDashboardLayout]) -> [NamedDashboardLayout] {
        guard !local.isEmpty else { return layouts }
        var localByID: [String: NamedDashboardLayout] = [:]
        localByID.reserveCapacity(local.count)
        for layout in local where localByID[layout.id] == nil {
            localByID[layout.id] = layout
        }
        return layouts.map { layout in
            localByID[layout.id].map { layout.keepingPresentation(of: $0) } ?? layout
        }
    }

    static func adopting(deployment: DeploymentConfiguration, over local: DeploymentConfiguration) -> DeploymentConfiguration {
        var result = board(of: deployment, keepingAuthorizationOf: local)
        guard !local.sources.isEmpty else { return result }
        var localByID: [String: OperationalSource] = [:]
        localByID.reserveCapacity(local.sources.count)
        for source in local.sources where localByID[source.id] == nil {
            localByID[source.id] = source
        }
        result.sources = deployment.sources.map { source in
            localByID[source.id].map { source.keepingAuthorization(of: $0) } ?? source
        }
        return result
    }

    static func sameOrigin(_ first: URL, _ second: URL) -> Bool {
        guard let first = try? SourceAuthorizationReference.origin(of: first),
              let second = try? SourceAuthorizationReference.origin(of: second) else { return false }
        return first == second
    }

    private static func board(of content: DeploymentConfiguration,
                              keepingAuthorizationOf other: DeploymentConfiguration) -> DeploymentConfiguration {
        var result = content
        if let url = content.boardURL, let otherURL = other.boardURL, sameOrigin(url, otherURL) {
            result.boardAuthorization = other.boardAuthorization
        }
        return result
    }

    /// With no shared ancestor, avoid duplicating boards that are identical or were never customized.
    private static func prepareFirstMerge(local: inout [NamedDashboardLayout], remote: inout [NamedDashboardLayout],
                                          renamed: inout [String: String]) throws {
        let localIDs = Set(local.map(\.id))
        let remoteIDs = Set(remote.map(\.id))
        var unmatched: [String: String] = [:]
        for layout in remote where !localIDs.contains(layout.id) { unmatched[try layout.syncFingerprint()] = layout.id }
        var hasSharedID = !localIDs.isDisjoint(with: remoteIDs)
        if !unmatched.isEmpty {
            for index in local.indices where !remoteIDs.contains(local[index].id) {
                guard let match = unmatched.removeValue(forKey: try local[index].syncFingerprint()) else { continue }
                let layout = local[index]
                renamed[layout.id] = match
                local[index] = NamedDashboardLayout(id: match, name: layout.name, configuration: layout.configuration,
                                                    ownership: layout.ownership)
                hasSharedID = true
            }
        }
        guard !hasSharedID else { return }
        if local.count == 1, local[0].isUntouchedDefault { local = [] }
        else if remote.count == 1, remote[0].isUntouchedDefault { remote = [] }
    }

    private static func side(local: String?, remote: String?, base: String?) -> Side {
        if local == remote { return .same }
        if local == base { return .remote }
        if remote == base { return .local }
        // An edit outlives a concurrent deletion.
        if local == nil { return .remote }
        if remote == nil { return .local }
        return .conflict
    }

    private static func order(local: [String], remote: [String], base: [String]) -> [String] {
        let localLeads = local != base && remote == base
        let primary = localLeads ? local : remote
        let secondary = localLeads ? remote : local
        var seen = Set<String>(minimumCapacity: primary.count + secondary.count)
        var result: [String] = []
        result.reserveCapacity(primary.count + secondary.count)
        for id in primary where seen.insert(id).inserted { result.append(id) }
        for id in secondary where seen.insert(id).inserted { result.append(id) }
        return result
    }

    private static func nameKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func uniqueName(_ name: String, taken: Set<String>) -> String {
        guard taken.contains(nameKey(name)) else { return name }
        var number = 2
        while true {
            let candidate = "\(name.prefix(72)) \(number)"
            if !taken.contains(nameKey(candidate)) { return candidate }
            number += 1
        }
    }
}
