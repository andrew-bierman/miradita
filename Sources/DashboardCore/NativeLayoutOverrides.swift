/// .set(nil) is an explicit clearing operation, distinct from inheriting a source value.
public enum LayoutOverride<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    case inherit
    case set(Value)
    public func resolve(_ inherited: Value) -> Value {
        switch self { case .inherit: inherited; case .set(let value): value }
    }
}

public struct NativeLayoutOverrides: Codable, Equatable, Sendable {
    public struct Placement: Codable, Equatable, Sendable {
        public var sectionID: String?
        public var afterCardID: String?
        public init(sectionID: String?, afterCardID: String? = nil) { self.sectionID = sectionID; self.afterCardID = afterCardID }
    }
    public struct Card: Codable, Equatable, Sendable {
        public var title: LayoutOverride<String?> = .inherit
        public var binding: LayoutOverride<DashboardConfiguration.Binding> = .inherit
        public var size: LayoutOverride<WidgetSize?> = .inherit
        public var density: LayoutOverride<DashboardConfiguration.Density?> = .inherit
        public var chart: LayoutOverride<HostChartSelection?> = .inherit
        public var type: LayoutOverride<String>?
        public var capability: LayoutOverride<String?>?
        public var notice: LayoutOverride<String?>?
        public var placement: Placement?
        public init() {}
        public var isCustomized: Bool { self != Self() }
        public func apply(to card: DashboardConfiguration.Card) -> DashboardConfiguration.Card {
            var result = card
            result.title = title.resolve(card.title); result.binding = binding.resolve(card.binding)
            result.size = size.resolve(card.size); result.density = density.resolve(card.density)
            if case .set = density { result.compact = nil }
            result.chart = chart.resolve(card.chart)
            result.type = type?.resolve(card.type) ?? card.type
            if let capability { result.capability = capability.resolve(card.capability) }
            if let notice { result.notice = notice.resolve(card.notice) }
            return result
        }
    }
    public var cards: [String: Card] = [:]
    public var sectionTitles: [String: String] = [:]
    public var sectionOrder: [String]?
    public var title: LayoutOverride<String> = .inherit
    public var columns: LayoutOverride<Int> = .inherit
    public var visualDensity: LayoutOverride<DashboardConfiguration.VisualDensity?> = .inherit
    public var appearance: LayoutOverride<DashboardAppearance?> = .inherit
    public var screenPaging: LayoutOverride<Bool?> = .inherit
    public init() {}
    public func apply(to configuration: DashboardConfiguration) -> DashboardConfiguration {
        var result = configuration
        result.title = title.resolve(configuration.title); result.columns = columns.resolve(configuration.columns)
        result.visualDensity = visualDensity.resolve(configuration.visualDensity)
        result.appearance = appearance.resolve(configuration.appearance); result.screenPaging = screenPaging.resolve(configuration.screenPaging)
        result.cards = result.cards.map { cards[$0.id]?.apply(to: $0) ?? $0 }
        if result.sections != nil {
            for index in result.sections!.indices {
                result.sections![index].title = sectionTitles[result.sections![index].id] ?? result.sections![index].title
            }
            if let sectionOrder {
                result.sections!.sort { (sectionOrder.firstIndex(of: $0.id) ?? Int.max) < (sectionOrder.firstIndex(of: $1.id) ?? Int.max) }
            }
        }
        return result
    }
}
