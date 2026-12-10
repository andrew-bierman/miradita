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
        for option in observed where !result.contains(where: { $0.id == option.id }) { result.append(option) }
        let retained = (card.binding.fieldKeys ?? []) + (card.binding.fieldLabels?.keys.sorted() ?? [])
        for key in retained where !result.contains(where: { $0.id == key }) {
            result.append(.init(id: key, label: key, isAvailable: false))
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
        switch value {
        case .statistics(let rows):
            return .statistics((fieldKeys ?? rows.map(\.id)).map { key in
                let row = rows.first { $0.id == key }
                return .init(id: key, label: fieldLabels?[key] ?? row?.label ?? key,
                             value: row?.value ?? .missing, unit: row?.unit ?? "")
            })
        case .list(let rows):
            return .list((fieldKeys ?? rows.map(\.id)).map { key in
                let row = rows.first { $0.id == key }
                return .init(id: key, title: fieldLabels?[key] ?? row?.title ?? key,
                             detail: row?.detail ?? String(localized: "Field unavailable", locale: locale),
                             state: row?.state ?? String(localized: "Unknown", locale: locale))
            })
        case .health(let rows):
            return .health((fieldKeys ?? rows.map(\.id)).map { key in
                let row = rows.first { $0.id == key }
                return .init(id: key, title: fieldLabels?[key] ?? row?.title ?? key,
                             detail: row?.detail ?? String(localized: "Field unavailable", locale: locale), state: row?.state ?? .unknown)
            })
        case .gauges(let rows):
            return .gauges((fieldKeys ?? rows.map(\.id)).map { key in
                let row = rows.first { $0.id == key }
                return .init(id: key, title: fieldLabels?[key] ?? row?.title ?? key, value: row?.value,
                             unit: row?.unit ?? "", minimum: row?.minimum ?? 0, maximum: row?.maximum ?? 1)
            })
        case .timeSeries(let rows):
            return .timeSeries((fieldKeys ?? rows.map(\.id)).map { key in
                let row = rows.first { $0.id == key }
                return .init(id: key, title: fieldLabels?[key] ?? row?.title ?? key,
                             unit: row?.unit ?? "", points: row?.points ?? [])
            })
        case .metrics, .unsupported: return value
        }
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
