import Foundation

/// Choice identities belong to the editor; bindings retain the actual configured source ID.
public struct DashboardCardSourceChoice: Identifiable {
    public let id: String
    public let bindingSource: String
    public let title: String
    public let family: String

    public static func choiceID(for card: DashboardConfiguration.Card) -> String {
        if card.binding.source == "beszel", card.type == "hosts" || card.type == "hostChart" {
            return "direct:beszel:" + card.type
        }
        return "configured:" + card.binding.source
    }

    /// Only configured native sources and loaded direct hosts are offered.
    /// Unavailable saved bindings remain on their card rather than becoming choices.
    public static func available(sources: [OperationalSource], hosts: [HostSnapshot],
                                 policy: CapabilityPolicy, family: String?) -> [Self] {
        let configured = sources.compactMap { source -> Self? in
            let card = DashboardConfiguration.Card(id: "choice", type: source.family.rawValue,
                                                   binding: .init(source: source.id))
            guard (family == nil || family == card.type), policy.resolve(card: card, source: source) == nil else { return nil }
            let title: String
            if sources.filter({ $0.title == source.title }).count > 1, let binding = source.homepage {
                title = source.title + " · " + binding.service + " · " + binding.group + " · " + String(localized: "Widget \(binding.index + 1)")
            } else {
                title = source.title
            }
            return Self(id: choiceID(for: card), bindingSource: source.id, title: title, family: card.type)
        }
        var choices = configured.map { choice in
            let collides = configured.filter { $0.title == choice.title }.count > 1
            return Self(id: choice.id, bindingSource: choice.bindingSource,
                        title: collides ? choice.title + " · " + choice.bindingSource : choice.title,
                        family: choice.family)
        }
        if !hosts.isEmpty, policy.allows(.beszel), family == nil || family == "hosts" || family == "hostChart" {
            let directFamily = family == "hostChart" ? "hostChart" : "hosts"
            choices.append(Self(id: "direct:beszel:" + directFamily, bindingSource: "beszel",
                                title: String(localized: "Direct Beszel computers"), family: directFamily))
        }
        return choices
    }
}
