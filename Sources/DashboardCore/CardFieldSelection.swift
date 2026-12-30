import Foundation

/// Card-local presentation choices. Nil selection continues to inherit future source rows.
public struct CardFieldSelection: Sendable {
    public struct Option: Identifiable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let isAvailable: Bool
        public init(id: String, label: String, isAvailable: Bool) {
            self.id = id; self.label = label; self.isAvailable = isAvailable
        }
    }

    public private(set) var fieldKeys: [String]?
    public private(set) var fieldLabels: [String: String]?

    public init(binding: DashboardConfiguration.Binding) {
        fieldKeys = binding.fieldKeys
        fieldLabels = binding.fieldLabels
    }

    /// Uses only configured or observed identities, retaining unavailable saved choices.
    /// Duplicate IDs inside either incoming contract are ambiguous and cannot be edited.
    public static func catalog(card: DashboardConfiguration.Card, source: OperationalSource?, snapshot: WidgetSnapshot?) -> [Option]? {
        guard ["statistics", "list", "health", "gauges", "timeSeries"].contains(card.type),
              source.map({ $0.id == card.binding.source && $0.family.rawValue == card.type }) ?? true else { return nil }
        let configured = source?.fields.map { Option(id: $0.key, label: $0.label, isAvailable: true) } ?? []
        let observed: [Option]
        if let snapshot {
            guard snapshot.config.family.rawValue == card.type else { return nil }
            switch snapshot.value {
            case .statistics(let rows): observed = rows.map { .init(id: $0.id, label: $0.label, isAvailable: true) }
            case .list(let rows): observed = rows.map { .init(id: $0.id, label: $0.title, isAvailable: true) }
            case .health(let rows): observed = rows.map { .init(id: $0.id, label: $0.title, isAvailable: true) }
            case .gauges(let rows): observed = rows.map { .init(id: $0.id, label: $0.title, isAvailable: true) }
            case .timeSeries(let rows): observed = rows.map { .init(id: $0.id, label: $0.title, isAvailable: true) }
            default: return nil
            }
        } else { observed = [] }
        guard validOptions(configured), validOptions(observed),
              validKeys(card.binding.fieldKeys ?? []),
              (card.binding.fieldLabels?.count ?? 0) <= 32,
              card.binding.fieldLabels?.allSatisfy({ validKey($0.key) && $0.value.count <= 120 }) ?? true else { return nil }
        var result = configured
        var seenIDs = Set<String>(minimumCapacity: configured.count + observed.count + (card.binding.fieldKeys?.count ?? 0))
        for option in configured { seenIDs.insert(option.id) }
        for option in observed where seenIDs.insert(option.id).inserted { result.append(option) }
        if let keys = card.binding.fieldKeys {
            for key in keys where seenIDs.insert(key).inserted {
                result.append(.init(id: key, label: key, isAvailable: false))
            }
        }
        if let labels = card.binding.fieldLabels, !labels.isEmpty {
            for key in labels.keys.sorted() where seenIDs.insert(key).inserted {
                result.append(.init(id: key, label: key, isAvailable: false))
            }
        }
        return result
    }

    public mutating func useAllFields() { fieldKeys = nil }

    /// Keep the complete inventory while editing, even above the saved 32-row budget.
    /// The user chooses what to remove; applying validates the resulting selection.
    public mutating func useExplicitSelection(options: [Option]) {
        guard fieldKeys == nil, Self.validOptions(options) else { return }
        fieldKeys = options.map(\.id)
    }

    @discardableResult public mutating func move(key: String, by offset: Int) -> Bool {
        guard offset == -1 || offset == 1, let keys = fieldKeys,
              let index = keys.firstIndex(of: key), keys.indices.contains(index + offset) else { return false }
        fieldKeys?.swapAt(index, index + offset)
        return true
    }

    @discardableResult public mutating func remove(key: String) -> Bool {
        guard fieldKeys?.contains(key) == true else { return false }
        fieldKeys?.removeAll { $0 == key }
        fieldLabels?[key] = nil
        if fieldLabels?.isEmpty == true { fieldLabels = nil }
        return true
    }

    @discardableResult public mutating func add(key: String, options: [Option]) -> Bool {
        guard let keys = fieldKeys, keys.count < 32, !keys.contains(key),
              Self.validOptions(options), options.contains(where: { $0.id == key }) else { return false }
        fieldKeys?.append(key)
        return true
    }

    @discardableResult public mutating func setLabel(_ label: String?, for key: String, options: [Option]) -> Bool {
        guard Self.validOptions(options), options.contains(where: { $0.id == key }),
              fieldKeys?.contains(key) ?? true, (label?.count ?? 0) <= 120 else { return false }
        var labels = fieldLabels ?? [:]
        labels[key] = label
        guard labels.count <= 32 else { return false }
        fieldLabels = labels.isEmpty ? nil : labels
        return true
    }

    public func applying(to card: DashboardConfiguration.Card) throws -> DashboardConfiguration.Card {
        var result = card
        result.binding.fieldKeys = fieldKeys
        result.binding.fieldLabels = fieldLabels
        _ = try DashboardConfiguration(title: "Validation", cards: [result]).validated()
        return result
    }

    /// The same five-family field projection used by the renderer. Missing rows keep
    /// their identity and existing unavailable/gap state, never a fabricated sample.
    public func project(_ value: WidgetValue, locale: Locale) -> WidgetValue {
        let labels = fieldLabels
        let hasLabels = labels != nil && !(labels?.isEmpty ?? true)
        if fieldKeys == nil && !hasLabels {
            return value
        }
        switch value {
        case .statistics(let rows):
            guard let fieldKeys else {
                return .statistics(rows.map { row in
                    .init(id: row.id, label: labels?[row.id] ?? row.label, value: row.value, unit: row.unit)
                })
            }
            let byID = indexByID(rows)
            return .statistics(fieldKeys.map { key in
                let row = byID[key]
                return .init(id: key, label: labels?[key] ?? row?.label ?? key,
                             value: row?.value ?? .missing, unit: row?.unit ?? "")
            })
        case .list(let rows):
            guard let fieldKeys else {
                return .list(rows.map { row in
                    .init(id: row.id, title: labels?[row.id] ?? row.title, detail: row.detail, state: row.state)
                })
            }
            let byID = indexByID(rows)
            var unavailableText: String?
            var unknownText: String?
            return .list(fieldKeys.map { key in
                if let row = byID[key] {
                    return .init(id: key, title: labels?[key] ?? row.title, detail: row.detail, state: row.state)
                }
                let detail = unavailableText ?? {
                    let s = String(localized: "Field unavailable", locale: locale)
                    unavailableText = s
                    return s
                }()
                let state = unknownText ?? {
                    let s = String(localized: "Unknown", locale: locale)
                    unknownText = s
                    return s
                }()
                return .init(id: key, title: labels?[key] ?? key, detail: detail, state: state)
            })
        case .health(let rows):
            guard let fieldKeys else {
                return .health(rows.map { row in
                    .init(id: row.id, title: labels?[row.id] ?? row.title, detail: row.detail, state: row.state)
                })
            }
            let byID = indexByID(rows)
            var unavailableText: String?
            return .health(fieldKeys.map { key in
                if let row = byID[key] {
                    return .init(id: key, title: labels?[key] ?? row.title, detail: row.detail, state: row.state)
                }
                let detail = unavailableText ?? {
                    let s = String(localized: "Field unavailable", locale: locale)
                    unavailableText = s
                    return s
                }()
                return .init(id: key, title: labels?[key] ?? key, detail: detail, state: .unknown)
            })
        case .gauges(let rows):
            guard let fieldKeys else {
                return .gauges(rows.map { row in
                    .init(id: row.id, title: labels?[row.id] ?? row.title, value: row.value,
                          unit: row.unit, minimum: row.minimum, maximum: row.maximum)
                })
            }
            let byID = indexByID(rows)
            return .gauges(fieldKeys.map { key in
                let row = byID[key]
                return .init(id: key, title: labels?[key] ?? row?.title ?? key, value: row?.value,
                             unit: row?.unit ?? "", minimum: row?.minimum ?? 0, maximum: row?.maximum ?? 1)
            })
        case .timeSeries(let rows):
            guard let fieldKeys else {
                return .timeSeries(rows.map { row in
                    .init(id: row.id, title: labels?[row.id] ?? row.title, unit: row.unit, points: row.points)
                })
            }
            let byID = indexByID(rows)
            return .timeSeries(fieldKeys.map { key in
                let row = byID[key]
                return .init(id: key, title: labels?[key] ?? row?.title ?? key,
                             unit: row?.unit ?? "", points: row?.points ?? [])
            })
        case .metrics, .unsupported: return value
        }
    }

    private func indexByID<Item: Identifiable>(_ rows: [Item]) -> [Item.ID: Item] {
        var map: [Item.ID: Item] = [:]
        map.reserveCapacity(rows.count)
        for row in rows where map[row.id] == nil {
            map[row.id] = row
        }
        return map
    }

    private static func validKey(_ key: String) -> Bool {
        !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && key.count <= 120
    }
    private static func validKeys(_ keys: [String]) -> Bool {
        keys.allSatisfy(validKey) && Set(keys).count == keys.count
    }
    private static func validOptions(_ options: [Option]) -> Bool {
        options.allSatisfy { validKey($0.id) && $0.label.count <= 120 } && Set(options.map(\.id)).count == options.count
    }
}
