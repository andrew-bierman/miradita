import Foundation
import Observation

public struct DashboardConfiguration: Codable, Equatable, Sendable {
    public enum Density: String, Codable, CaseIterable, Hashable, Sendable {
        case compact, standard, detailed
    }
    /// Board typography and spacing, independent of each card's information detail.
    public enum VisualDensity: String, Codable, CaseIterable, Hashable, Sendable {
        case compact, standard, comfortable
        public var title: String {
            switch self {
            case .compact: "Compact"
            case .standard: "Default"
            case .comfortable: "Comfortable"
            }
        }
    }
    public struct Section: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var cardIDs: [String]
        /// Position in the original import snapshot, not in a future remote response.
        public var sourcePath: SourceFieldPath?
        public init(id: String, title: String, cardIDs: [String], sourcePath: SourceFieldPath? = nil) {
            self.id = id; self.title = title; self.cardIDs = cardIDs; self.sourcePath = sourcePath
        }
    }
    public struct Binding: Codable, Equatable, Sendable {
        public var source: String
        public var hostId: String?
        public var fieldKeys: [String]?
        public var fieldLabels: [String: String]?
        public init(source: String, hostId: String? = nil, fieldKeys: [String]? = nil, fieldLabels: [String: String]? = nil) {
            self.source = source; self.hostId = hostId; self.fieldKeys = fieldKeys; self.fieldLabels = fieldLabels
        }
    }
    public struct Card: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var type: String
        public var title: String?
        public var binding: Binding
        public var chart: HostChartSelection?
        public var size: WidgetSize?
        public var compact: Bool?
        public var density: Density?
        /// Unknown requirements remain stored and resolve to an explanatory placeholder.
        public var capability: String?
        public var notice: String?
        public var presentationDensity: Density { density ?? (compact == true ? .compact : .standard) }
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.size == rhs.size && lhs.chart == rhs.chart && lhs.id == rhs.id && lhs.type == rhs.type && lhs.title == rhs.title && lhs.binding == rhs.binding && lhs.presentationDensity == rhs.presentationDensity && lhs.capability == rhs.capability && lhs.notice == rhs.notice
        }
        private enum CodingKeys: String, CodingKey { case id, type, title, binding, compact, density, capability, notice, chart, size }
        public func encode(to encoder: Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(id, forKey: .id)
            try values.encode(type, forKey: .type)
            try values.encodeIfPresent(title, forKey: .title)
            try values.encode(binding, forKey: .binding)
            try values.encodeIfPresent(chart, forKey: .chart)
            try values.encodeIfPresent(size, forKey: .size)
            try values.encodeIfPresent(capability, forKey: .capability)
            try values.encodeIfPresent(notice, forKey: .notice)
            // Canonical saves migrate the legacy compact flag to typed density.
            try values.encode(presentationDensity, forKey: .density)
        }
        public func selectStatistics(_ statistics: [Statistic]) -> [Statistic] {
            let labels = binding.fieldLabels
            let hasLabels = labels != nil && !(labels?.isEmpty ?? true)
            guard let keys = binding.fieldKeys else {
                guard hasLabels else { return statistics }
                return statistics.map { stat in
                    Statistic(id: stat.id, label: labels?[stat.id] ?? stat.label, value: stat.value, unit: stat.unit)
                }
            }
            var byID: [String: Statistic] = [:]
            byID.reserveCapacity(statistics.count)
            for stat in statistics where byID[stat.id] == nil {
                byID[stat.id] = stat
            }
            return keys.map { key in
                let statistic = byID[key]
                return Statistic(id: key, label: labels?[key] ?? statistic?.label ?? key, value: statistic?.value ?? .missing, unit: statistic?.unit ?? "")
            }
        }
        public init(id: String, type: String, title: String? = nil, binding: Binding, compact: Bool? = nil, density: Density? = nil, capability: String? = nil, notice: String? = nil, chart: HostChartSelection? = nil, size: WidgetSize? = nil) {
            self.id = id; self.type = type; self.title = title; self.binding = binding; self.compact = compact; self.density = density; self.capability = capability; self.notice = notice; self.chart = chart; self.size = size
        }
    }
    public var version: Int
    public var title: String
    public var columns: Int
    public var visualDensity: VisualDensity?
    /// Missing appearance preserves the system defaults of existing saved boards.
    public var appearance: DashboardAppearance?
    public var resolvedAppearance: DashboardAppearance { appearance ?? .standard }
    /// Opt-in screen pages; legacy layouts retain their scrolling behavior.
    public var screenPaging: Bool?
    public var usesScreenPaging: Bool { screenPaging ?? false }
    public var resolvedVisualDensity: VisualDensity { visualDensity ?? .standard }
    public var cards: [Card]
    public var sections: [Section]?
    public var importEvidence: BoardImportEvidence?
    /// A read-only projection: loading a legacy board never migrates its saved bytes.
    public var orderedSections: [Section] {
        sections ?? [.init(id: "dashboard", title: title, cardIDs: cards.map(\.id))]
    }
    /// A picker label only; saved names, section identities and ordering stay unchanged.
    public func sectionChoiceLabel(_ section: Section, locale: Locale = .autoupdatingCurrent) -> String {
        guard let sections, sections.count > 1 else { return section.title }
        var peerCount = 0
        for candidate in sections where candidate.title == section.title {
            peerCount += 1
            if peerCount > 1 { break }
        }
        guard peerCount > 1 else { return section.title }
        var cardTitleByID: [String: String] = [:]
        cardTitleByID.reserveCapacity(cards.count)
        for card in cards where cardTitleByID[card.id] == nil {
            cardTitleByID[card.id] = card.title ?? card.id
        }
        func context(_ section: Section) -> String {
            var first: String?
            var second: String?
            for id in section.cardIDs.prefix(2) {
                if let title = cardTitleByID[id] {
                    if first == nil { first = title }
                    else { second = title }
                }
            }
            if let first, let second { return "\(first), \(second)" }
            if let first { return first }
            return String(localized: "Empty section", locale: locale)
        }
        let detail = context(section)
        var matchingDetailCount = 0
        for candidate in sections where candidate.title == section.title && context(candidate) == detail {
            matchingDetailCount += 1
            if matchingDetailCount > 1 { break }
        }
        return "\(section.title) • \(detail)" + (matchingDetailCount > 1 ? " • \(section.id)" : "")
    }
    public init(version: Int = 1, title: String, columns: Int = 2, cards: [Card], sections: [Section]? = nil, importEvidence: BoardImportEvidence? = nil, visualDensity: VisualDensity? = nil, screenPaging: Bool? = nil, appearance: DashboardAppearance? = nil) {
        self.version = version; self.title = title; self.columns = columns; self.cards = cards; self.sections = sections; self.importEvidence = importEvidence; self.visualDensity = visualDensity; self.screenPaging = screenPaging; self.appearance = appearance
    }
    /// Network/native-layout budget stays separate from the local evidence envelope.
    public static let maximumBytes = 262_144
    public static let maximumStoredBytes = maximumBytes + BoardImportEvidence.maximumBytes + 1_024
    public static let standard = DashboardConfiguration(title: "At a glance", cards: [.init(id: "computers", type: "hosts", binding: .init(source: "beszel"))])
    public static let showcase = DashboardConfiguration(title: "Home overview", cards: standard.cards + [
        .init(id: "books", type: "statistics", title: "Audiobooks", binding: .init(source: "demo:audiobookshelf"), compact: true),
        .init(id: "media", type: "statistics", binding: .init(source: "demo:jellyfin")),
        .init(id: "services", type: "list", binding: .init(source: "demo:services"))
    ])
    public func validated() throws -> Self {
        try validateFields()
        var layoutOnly = self
        layoutOnly.importEvidence = nil
        guard try DashboardJSONCoders.prettySortedEncoder.encode(layoutOnly).count <= Self.maximumBytes else { throw ConfigurationError.tooLarge }
        return self
    }
    private func validateFields() throws {
        try importEvidence?.validated()
        guard version == 1, (1...4).contains(columns), !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 120,
              cards.count <= 32 else { throw ConfigurationError.invalid }
        var cardIDs = Set<String>(minimumCapacity: cards.count)
        for card in cards {
            guard cardIDs.insert(card.id).inserted else { throw ConfigurationError.invalid }
        }
        if let sections {
            guard sections.count <= 32 else { throw ConfigurationError.invalid }
            var sectionIDs = Set<String>(minimumCapacity: sections.count)
            var referencedIDs = Set<String>(minimumCapacity: cards.count)
            var totalRefs = 0
            for section in sections {
                guard !section.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, section.id.count <= 80,
                      sectionIDs.insert(section.id).inserted,
                      !section.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, section.title.count <= 120,
                      section.cardIDs.count <= 32 else { throw ConfigurationError.invalid }
                totalRefs += section.cardIDs.count
                for ref in section.cardIDs {
                    guard cardIDs.contains(ref), referencedIDs.insert(ref).inserted else { throw ConfigurationError.invalid }
                }
            }
            guard totalRefs == cards.count, referencedIDs.count == cards.count else { throw ConfigurationError.invalid }
        }
        for card in cards {
            if let chart = card.chart {
                guard !chart.seriesID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      chart.seriesID.count <= 512 else { throw ConfigurationError.invalid }
            }
            if card.type == "hostChart" {
                guard card.chart != nil,
                      let hostID = card.binding.hostId,
                      !hostID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ConfigurationError.invalid }
            }

            guard !card.id.isEmpty, card.id.count <= 80, !card.type.isEmpty, card.type.count <= 80,
                  (card.title?.count ?? 0) <= 120, (card.notice?.count ?? 0) <= 500,
                  card.capability.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 80 }) ?? true,
                  !card.binding.source.isEmpty, card.binding.source.count <= 120,
                  (card.binding.hostId?.count ?? 0) <= 120 else { throw ConfigurationError.invalid }

            var fieldKeySet: Set<String>?
            if let fieldKeys = card.binding.fieldKeys {
                guard fieldKeys.count <= 32 else { throw ConfigurationError.invalid }
                var seen = Set<String>(minimumCapacity: fieldKeys.count)
                for key in fieldKeys {
                    guard !key.isEmpty, key.count <= 120, seen.insert(key).inserted else { throw ConfigurationError.invalid }
                }
                fieldKeySet = seen
            }
            if let fieldLabels = card.binding.fieldLabels {
                guard fieldLabels.count <= 32 else { throw ConfigurationError.invalid }
                for (key, value) in fieldLabels {
                    guard !key.isEmpty, key.count <= 120, value.count <= 120,
                          fieldKeySet?.contains(key) ?? true else { throw ConfigurationError.invalid }
                }
            }
        }
    }
    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumStoredBytes else { throw ConfigurationError.tooLarge }
        do {
            let candidate = try DashboardJSONCoders.decoder.decode(Self.self, from: data)
            guard data.count <= maximumBytes || candidate.importEvidence != nil else { throw ConfigurationError.tooLarge }
            return try candidate.validated()
        }
        catch let error as ConfigurationError { throw error }
        catch { throw ConfigurationError.invalid }
    }
    public func encoded() throws -> Data {
        try validateFields()
        let encoder = DashboardJSONCoders.prettySortedEncoder
        if importEvidence == nil {
            let data = try encoder.encode(self)
            guard data.count <= Self.maximumBytes else { throw ConfigurationError.tooLarge }
            return data
        }
        var layoutOnly = self
        layoutOnly.importEvidence = nil
        guard try encoder.encode(layoutOnly).count <= Self.maximumBytes else { throw ConfigurationError.tooLarge }
        let data = try encoder.encode(self)
        if data.count <= Self.maximumStoredBytes { return data }
        // Pretty-print nesting can expand independently valid evidence. Keep the layout and
        // save a visible unavailable receipt instead of silently dropping part of its tree.
        guard let evidence = importEvidence else { throw ConfigurationError.tooLarge }
        var receiptOnly = self
        receiptOnly.importEvidence = evidence.unavailable("Original import evidence exceeds the combined local storage budget after encoding. No partial board or report was saved. Re-preview the source to inspect it.")
        let receipt = try encoder.encode(receiptOnly)
        guard receipt.count <= Self.maximumStoredBytes else { throw ConfigurationError.tooLarge }
        return receipt
    }
}
public enum ConfigurationError: LocalizedError {
    case invalid, tooLarge, download
    case featureUnavailable(String)
    public var errorDescription: String? {
        switch self {
        case .featureUnavailable(let reason): reason
        case .invalid: String(localized: "Invalid configuration. Use version 1, 1–4 columns, and at most 32 cards with unique IDs.")
        case .tooLarge: String(localized: "Configuration exceeds its supported size limit.")
        case .download: String(localized: "Could not load configuration. Use an HTTPS URL without credentials, query, or fragment. Redirects are not accepted.")
        }
    }
}
@MainActor @Observable public final class ConfigurationStore {
    public static let storageKey = "dashboard.configuration.v1"
    public static let collectionStorageKey = "dashboard.layouts.v1"
    public static let activeLayoutStorageKey = "dashboard.activeLayout.v1"
    public static let legacyBackupStorageKey = "dashboard.configuration.original.v1"
    public private(set) var layouts: [NamedDashboardLayout] = []
    public private(set) var activeLayoutID = ""
    private var collectionUnreadable = false
    private var loadedCollectionData: Data?
    private var loadedActiveLayoutID: String?
    public private(set) var configuration: DashboardConfiguration
    public private(set) var error: String?
    public private(set) var loading = false
    private let defaults: UserDefaults
    private let storageBudgetBytes: Int?
    public let policy: CapabilityPolicy
    public init(defaults: UserDefaults = .standard, arguments: [String] = ProcessInfo.processInfo.arguments, policy: CapabilityPolicy = .current, storageBudgetBytes: Int? = UserDefaultsStorageBudget.platformMaximumBytes) {
        self.storageBudgetBytes = storageBudgetBytes
        self.defaults = defaults
        loadedActiveLayoutID = defaults.string(forKey: Self.activeLayoutStorageKey)
        self.policy = policy
        configuration = .standard
        if defaults.object(forKey: Self.storageKey) != nil {
            if let data = defaults.data(forKey: Self.storageKey), let saved = try? DashboardConfiguration.decode(data) {
                configuration = saved
            } else {
                error = String(localized: "The saved dashboard could not be read. Its original data is still on this device. Open Settings → Import & configuration to review supported recovery options.")
            }
        }
        if defaults.object(forKey: Self.collectionStorageKey) != nil {
            do {
                guard let data = defaults.data(forKey: Self.collectionStorageKey) else { throw LayoutCollectionError.unreadable }
                let collection = try DashboardLayoutCollection.decode(data)
                layouts = collection.layouts
                loadedCollectionData = data
                let requested = defaults.string(forKey: Self.activeLayoutStorageKey)
                let active = layouts.first { $0.id == requested } ?? layouts[0]
                activeLayoutID = active.id
                configuration = active.configuration
                error = requested != nil && requested != active.id
                    ? "The previously selected layout is unavailable. Showing the first saved layout; all layouts are preserved." : nil
                if requested != active.id {
                    do {
                        try writeDefaults([Self.activeLayoutStorageKey: active.id])
                        loadedActiveLayoutID = active.id
                    } catch { self.error = error.localizedDescription }
                }
            } catch {
                collectionUnreadable = true
                self.error = LayoutCollectionError.unreadable.localizedDescription
            }
        } else if error == nil {
            let initial = NamedDashboardLayout(name: "Everyday", configuration: configuration)
            layouts = [initial]
            activeLayoutID = initial.id
            do {
                let data = try DashboardLayoutCollection(layouts: layouts).encoded()
                var changes: [String: Any] = [Self.collectionStorageKey: data, Self.activeLayoutStorageKey: activeLayoutID]
                if defaults.object(forKey: Self.legacyBackupStorageKey) == nil,
                   let original = defaults.data(forKey: Self.storageKey) {
                    changes[Self.legacyBackupStorageKey] = original
                }
                try writeDefaults(changes)
                loadedCollectionData = data
                loadedActiveLayoutID = activeLayoutID
            } catch {
                if error is UserDefaultsStorageBudgetError {
                    self.error = error.localizedDescription
                } else {
                    collectionUnreadable = true
                    self.error = LayoutCollectionError.unreadable.localizedDescription
                }
            }
        }
        #if DEBUG
        if let index = arguments.firstIndex(of: "--dashboard-json") {
            if arguments.indices.contains(index + 1) { apply(Data(arguments[index + 1].utf8)) }
            else { error = "The dashboard launch argument is missing its JSON value." }
        }
        #endif
    }
    @discardableResult public func apply(_ data: Data) -> Bool {
        do {
            let candidate = try Self.preview(data, policy: policy)
            let canonical = try candidate.encoded()
            let saved = try DashboardConfiguration.decode(canonical)
            var updated = layouts
            if let index = updated.firstIndex(where: { $0.id == activeLayoutID }) {
                if let ownership = updated[index].ownership {
                    updated[index].ownership = try ownership.recordingNativeChanges(from: configuration, to: saved)
                }
                updated[index].configuration = saved
            } else {
                updated = [NamedDashboardLayout(name: "Everyday", configuration: saved)]
            }
            try persist(updated, activeID: updated.contains(where: { $0.id == activeLayoutID }) ? activeLayoutID : updated[0].id)
            return true
        } catch {
            self.error = (error as? UserDefaultsStorageBudgetError)?.localizedDescription
                ?? (error as? LayoutCollectionError)?.localizedDescription
                ?? (error as? DashboardOwnershipError)?.localizedDescription
                ?? (error as? ConfigurationError ?? .invalid).localizedDescription
            return false
        }
    }

    public var ownedLayout: DashboardOwnedLayout {
        .init(configuration: configuration, ownership: layouts.first { $0.id == activeLayoutID }?.ownership ?? .init())
    }

    public func importConfirmation(sourceGeneration: UInt64, authorizationRevision: Int = 0) -> DashboardImportConfirmation {
        .init(layoutID: activeLayoutID, original: ownedLayout, sourceGeneration: sourceGeneration, authorizationRevision: authorizationRevision)
    }

    @discardableResult public func applyImport(_ candidate: DashboardOwnedLayout, confirmation: DashboardImportConfirmation,
                                               sourceGeneration: UInt64, authorizationRevision: Int = 0) -> Bool {
        mutateLayouts {
            let accepted = try confirmation.confirm(candidate: candidate, currentLayoutID: activeLayoutID, current: ownedLayout,
                                                    sourceGeneration: sourceGeneration, authorizationRevision: authorizationRevision)
            guard let index = layouts.firstIndex(where: { $0.id == activeLayoutID }) else { throw LayoutCollectionError.missing }
            var updated = layouts
            updated[index].configuration = try DashboardConfiguration.decode(accepted.configuration.encoded())
            guard updated[index].configuration.importEvidence == accepted.configuration.importEvidence else { throw ConfigurationError.tooLarge }
            updated[index].ownership = accepted.ownership
            try persist(updated, activeID: activeLayoutID)
        }
    }

    /// An editor must capture both board and layout identity: equal boards can belong to different layouts.
    @discardableResult public func apply(_ data: Data, expectedLayoutID: String) -> Bool {
        guard activeLayoutID == expectedLayoutID else { error = LayoutCollectionError.conflict.localizedDescription; return false }
        return apply(data)
    }

    /// Patches one unchanged card in its captured layout, merging unrelated card edits.
    @discardableResult public func applyCardFields(_ selection: CardFieldSelection, original: DashboardConfiguration.Card, expectedLayoutID: String) -> Bool {
        guard activeLayoutID == expectedLayoutID,
              let index = configuration.cards.firstIndex(where: { $0.id == original.id }),
              configuration.cards[index] == original else {
            error = LayoutCollectionError.conflict.localizedDescription
            return false
        }
        do {
            var candidate = configuration
            candidate.cards[index] = try selection.applying(to: original)
            return apply(try candidate.encoded(), expectedLayoutID: expectedLayoutID)
        } catch {
            self.error = (error as? ConfigurationError ?? .invalid).localizedDescription
            return false
        }
    }

    @discardableResult public func createLayout(name: String, configuration: DashboardConfiguration = .standard) -> Bool {
        mutateLayouts {
            let layout = NamedDashboardLayout(name: name.trimmingCharacters(in: .whitespacesAndNewlines), configuration: configuration)
            try persist(layouts + [layout], activeID: layout.id)
        }
    }

    /// Creates a separate Kitchen Sink layout with showcase cards without modifying existing layouts.
    @discardableResult public func createKitchenSinkLayout(name: String = "Kitchen Sink") -> Bool {
        guard policy.allows(.healthyDemo) else {
            error = ConfigurationError.featureUnavailable("Kitchen Sink layout is unavailable in this build. Existing native configurations are preserved.").localizedDescription
            return false
        }
        return createLayout(name: name, configuration: .showcase)
    }

    @discardableResult public func duplicateLayout(id: String, name: String) -> Bool {
        guard let original = layouts.first(where: { $0.id == id }) else { error = LayoutCollectionError.missing.localizedDescription; return false }
        return mutateLayouts {
            let copy = NamedDashboardLayout(name: name.trimmingCharacters(in: .whitespacesAndNewlines), configuration: original.configuration, ownership: original.ownership)
            try persist(layouts + [copy], activeID: copy.id)
        }
    }

    @discardableResult public func renameLayout(id: String, name: String) -> Bool {
        mutateLayouts {
            guard let index = layouts.firstIndex(where: { $0.id == id }) else { throw LayoutCollectionError.missing }
            var updated = layouts
            updated[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            try persist(updated, activeID: activeLayoutID)
        }
    }

    @discardableResult public func deleteLayout(id: String) -> Bool {
        mutateLayouts {
            guard layouts.contains(where: { $0.id == id }) else { throw LayoutCollectionError.missing }
            guard layouts.count > 1 else { throw LayoutCollectionError.lastLayout }
            let updated = layouts.filter { $0.id != id }
            try persist(updated, activeID: activeLayoutID == id ? updated[0].id : activeLayoutID)
        }
    }

    @discardableResult public func selectLayout(id: String) -> Bool {
        mutateLayouts { try persist(layouts, activeID: id) }
    }

    /// False while the stored collection is unreadable; an empty in-memory list is then not a deletion.
    var hasReadableLayouts: Bool { !collectionUnreadable && !layouts.isEmpty }

    /// Replaces the collection from sync or version history under the same conflict and budget checks as an edit.
    func replaceLayouts(_ updated: [NamedDashboardLayout], activeLayoutID: String) throws {
        try persist(updated, activeID: activeLayoutID)
    }

    private func mutateLayouts(_ action: () throws -> Void) -> Bool {
        do { try action(); return true }
        catch { self.error = error.localizedDescription; return false }
    }

    private func persist(_ updated: [NamedDashboardLayout], activeID: String) throws {
        guard !collectionUnreadable else { throw LayoutCollectionError.unreadable }
        guard defaults.data(forKey: Self.collectionStorageKey) == loadedCollectionData else { throw LayoutCollectionError.conflict }
        // Another window selecting a different layout must not redirect this editor's save.
        guard defaults.string(forKey: Self.activeLayoutStorageKey) == loadedActiveLayoutID else { throw LayoutCollectionError.conflict }
        guard let active = updated.first(where: { $0.id == activeID }) else { throw LayoutCollectionError.missing }
        let data = try DashboardLayoutCollection(layouts: updated).encoded()
        let canonical = try active.configuration.encoded()
        var changes: [String: Any] = [Self.collectionStorageKey: data, Self.activeLayoutStorageKey: activeID, Self.storageKey: canonical]
        if defaults.object(forKey: Self.legacyBackupStorageKey) == nil,
           let original = defaults.data(forKey: Self.storageKey) {
            changes[Self.legacyBackupStorageKey] = original
        }
        try writeDefaults(changes)
        loadedCollectionData = data
        loadedActiveLayoutID = activeID
        layouts = updated
        activeLayoutID = activeID
        configuration = active.configuration
        error = nil
    }
    private func writeDefaults(_ changes: [String: Any]) throws {
        try UserDefaultsStorageBudget.validate(current: defaults.dictionaryRepresentation(), setting: changes, maximumBytes: storageBudgetBytes)
        for (key, value) in changes { defaults.set(value, forKey: key) }
    }

    /// Discards stale in-memory state only. Stored boards are never rewritten by recovery.
    @discardableResult public func reloadSavedLayouts() -> Bool {
        do {
            guard let data = defaults.data(forKey: Self.collectionStorageKey) else { throw LayoutCollectionError.unreadable }
            let collection = try DashboardLayoutCollection.decode(data)
            let requested = defaults.string(forKey: Self.activeLayoutStorageKey)
            let active = collection.layouts.first { $0.id == requested } ?? collection.layouts[0]
            layouts = collection.layouts
            activeLayoutID = active.id
            configuration = active.configuration
            loadedCollectionData = data
            loadedActiveLayoutID = requested
            collectionUnreadable = false
            error = nil
            return true
        } catch { self.error = LayoutCollectionError.unreadable.localizedDescription; return false }
    }

    /// Validates an import for review without changing the saved dashboard.
    public static func preview(_ data: Data, policy: CapabilityPolicy = .current) throws -> DashboardConfiguration {
        do {
            guard data.count <= DashboardConfiguration.maximumStoredBytes else { throw ConfigurationError.tooLarge }
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let candidate: DashboardConfiguration
            if object?["version"] != nil {
                candidate = try DashboardConfiguration.decode(data)
            } else {
                guard data.count <= DashboardConfiguration.maximumBytes else { throw ConfigurationError.tooLarge }
                guard policy.allows(.homarrImport) else {
                    throw ConfigurationError.featureUnavailable("Homarr import is unavailable in this build. Existing native configurations are preserved.")
                }
                candidate = try HomarrBoardImporter.decode(data)
            }
            _ = try candidate.encoded()
            return candidate
        } catch { throw error as? ConfigurationError ?? .invalid }
    }
    public nonisolated static func allowedURL(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil else { return nil }
        return parts.url
    }
    static func downloadSession(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        configuration.httpCookieStorage = nil; configuration.urlCredentialStorage = nil; configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 20; configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration, delegate: ConfigDownloadDelegate(), delegateQueue: nil)
    }
    @discardableResult public func load(from text: String) async -> DashboardConfiguration? {
        await load(from: text, session: Self.downloadSession())
    }
    @discardableResult func load(from text: String, session: URLSession) async -> DashboardConfiguration? {
        defer { session.invalidateAndCancel() }
        guard !loading else { return nil }
        guard let url = Self.allowedURL(text) else { error = ConfigurationError.download.localizedDescription; return nil }
        loading = true; error = nil
        defer { loading = false }
        do {
            let (data, response) = try await BoundedHTTPDataReader.fetch(
                URLRequest(url: url),
                using: session,
                maximumBytes: DashboardConfiguration.maximumBytes
            )
            guard response.statusCode == 200 else { throw ConfigurationError.download }
            try Task.checkCancellation()
            return try Self.preview(data, policy: policy)
        } catch BoundedHTTPReadError.payloadTooLarge {
            self.error = ConfigurationError.tooLarge.localizedDescription
        } catch BoundedHTTPReadError.invalidResponse {
            self.error = ConfigurationError.download.localizedDescription
        } catch is CancellationError { }
        catch let error as URLError where error.code == .cancelled { }
        catch { self.error = (error as? ConfigurationError ?? .download).localizedDescription }
        return nil
    }
}
final class ConfigDownloadDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}
