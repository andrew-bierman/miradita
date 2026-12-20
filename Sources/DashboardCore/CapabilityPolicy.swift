import Foundation

/// Feature availability only; health, authentication and layout preferences remain separate.
public enum Capability: String, CaseIterable, Hashable, Sendable {
    case homepage, beszel, healthyDemo, homarrImport, scenarioGallery, agentActivity, iCloudSync

    public var title: String {
        switch self {
        case .homepage: "Homepage"
        case .beszel: "Beszel"
        case .healthyDemo: "Healthy demo"
        case .homarrImport: "Homarr import"
        case .scenarioGallery: "Scenario gallery"
        case .agentActivity: "Agent activity"
        case .iCloudSync: "iCloud sync"
        }
    }
}

public enum CapabilityPolicyError: LocalizedError, Equatable {
    case unknownCapability(String)
    case dependency(capability: Capability, requires: Capability)
    public var errorDescription: String? {
        switch self {
        case .unknownCapability(let name): "Unknown capability: \(name)."
        case .dependency(let capability, let required): "\(capability.title) requires \(required.title)."
        }
    }
}

public struct CapabilityPolicy: Equatable, Sendable {
    public let enabled: Set<Capability>
    public init(enabled: Set<Capability>) throws {
        for (capability, required) in [(Capability.scenarioGallery, Capability.healthyDemo), (.agentActivity, .homepage)] {
            if enabled.contains(capability), !enabled.contains(required) {
                throw CapabilityPolicyError.dependency(capability: capability, requires: required)
            }
        }
        self.enabled = enabled
    }
    public init(enabledNames: [String]) throws {
        try self.init(enabled: Set(try enabledNames.map { name in
            guard let capability = Capability(rawValue: name) else { throw CapabilityPolicyError.unknownCapability(name) }
            return capability
        }))
    }
    public static let release = try! CapabilityPolicy(enabled: [.homepage, .beszel, .healthyDemo])
    public static let development = try! CapabilityPolicy(enabled: Set(Capability.allCases))
    /// No environment, defaults or launch-argument overrides are consulted by a Release build.
    public static var current: Self {
        #if DEBUG
        // Simulator acceptance can exercise production availability without changing saved preferences.
        if ProcessInfo.processInfo.arguments.contains("--release-capabilities") { return .release }
        return .development
        #else
        .release
        #endif
    }
    public func allows(_ capability: Capability) -> Bool { enabled.contains(capability) }

    /// Returns an availability reason without mutating or discarding the original card.
    public func resolve(card: DashboardConfiguration.Card, source: OperationalSource?) -> String? {
        var requirements: Set<Capability> = []
        if let name = card.capability {
            guard let capability = Capability(rawValue: name) else {
                return "Unknown capability requirement: \(name). This card is preserved for a compatible build."
            }
            requirements.insert(capability)
        }
        let configuredBinding = source?.id == card.binding.source && source?.family.rawValue == card.type
        if card.type == "hosts" || (card.binding.source == "beszel" && !configuredBinding) { requirements.insert(.beszel) }
        if card.type.hasPrefix("homarr:") || (card.binding.source.hasPrefix("homarr:") && !configuredBinding) { requirements.insert(.homarrImport) }
        if let source {
            requirements.insert(.homepage)
            if source.activity != nil { requirements.insert(.agentActivity) }
        }
        let unavailable = Capability.allCases.filter { requirements.contains($0) && !allows($0) }
        guard !unavailable.isEmpty else { return nil }
        return "Unavailable in this build: " + unavailable.map(\.title).joined(separator: ", ") + ". This card and its configuration are preserved."
    }
}
