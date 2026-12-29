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
    public static let release = try! CapabilityPolicy(enabled: [.homepage, .beszel, .healthyDemo, .iCloudSync])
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
        if DashboardCardSnapshotResolver.isBuiltInDemoSource(card.binding.source) && !configuredBinding { requirements.insert(.healthyDemo) }
        if let source {
            requirements.insert(.homepage)
            if source.activity != nil { requirements.insert(.agentActivity) }
        }
        let unavailable = Capability.allCases.filter { requirements.contains($0) && !allows($0) }
        guard !unavailable.isEmpty else { return nil }
        return "Unavailable in this build: " + unavailable.map(\.title).joined(separator: ", ") + ". This card and its configuration are preserved."
    }
}

/// Shared card-to-snapshot resolution contract used by the dashboard renderer and layout editor.
/// Configured operational sources always take precedence over built-in demo bindings—even before
/// their first snapshot arrives—so colliding user source IDs never borrow fixture data or field choices.
public enum DashboardCardSnapshotResolver {
    public static let demoShowcasePrefix = "demo:showcase:"
    public static let legacyDemoSourceIDs: Set<String> = [
        "demo:audiobookshelf",
        "demo:jellyfin",
        "demo:services",
    ]

    public static func isBuiltInDemoSource(_ sourceID: String) -> Bool {
        sourceID.hasPrefix(demoShowcasePrefix) || legacyDemoSourceIDs.contains(sourceID)
    }

    /// Builds the snapshot lookup table used by card editors and field pickers.
    /// Configured source IDs reserve their keys even while their live snapshot is still loading.
    public static func layoutSnapshots(
        operationalSnapshots: [String: WidgetSnapshot],
        configuredSources: [OperationalSource],
        policy: CapabilityPolicy,
        fixtureTime: Date
    ) -> [String: WidgetSnapshot] {
        var available = operationalSnapshots
        let configuredIDs = Set(configuredSources.map(\.id))
        if policy.allows(.healthyDemo) {
            for snapshot in DemoShowcase.sections(now: fixtureTime).flatMap(\.cards) {
                let id = demoShowcasePrefix + snapshot.id
                if !configuredIDs.contains(id) { available[id] = snapshot }
            }
            let statistics = HomarrStatisticsExamples.samples(now: fixtureTime)
            if !configuredIDs.contains("demo:audiobookshelf") { available["demo:audiobookshelf"] = statistics.first }
            if !configuredIDs.contains("demo:jellyfin") { available["demo:jellyfin"] = statistics.last }
            if !configuredIDs.contains("demo:services") {
                available["demo:services"] = WidgetFixtures.samples(now: fixtureTime).first { $0.config.id == "services" }
            }
        }
        return available
    }

    /// Resolves the widget snapshot rendered for a configured or built-in demo card.
    public static func resolveSnapshot(
        card: DashboardConfiguration.Card,
        configuredSource: OperationalSource?,
        operationalSnapshots: [String: WidgetSnapshot],
        policy: CapabilityPolicy,
        fixtureTime: Date,
        locale: Locale = .current
    ) -> WidgetSnapshot {
        let example: WidgetSnapshot?
        if configuredSource != nil {
            example = operationalSnapshots[card.binding.source]
        } else if policy.allows(.healthyDemo) {
            if card.binding.source.hasPrefix(demoShowcasePrefix) {
                let sampleID = String(card.binding.source.dropFirst(demoShowcasePrefix.count))
                example = DemoShowcase.sections(now: fixtureTime).flatMap(\.cards).first { $0.id == sampleID }
            } else if card.type == "statistics" {
                let examples = HomarrStatisticsExamples.samples(now: fixtureTime)
                example = card.binding.source == "demo:audiobookshelf"
                    ? examples.first
                    : card.binding.source == "demo:jellyfin" ? examples.last : nil
            } else if card.type == "list" && card.binding.source == "demo:services" {
                example = WidgetFixtures.samples(now: fixtureTime).first { $0.config.id == "services" }
            } else {
                example = nil
            }
        } else {
            example = nil
        }

        if let example, case .unsupported = example.value {
            return WidgetSnapshot(
                config: .init(
                    id: card.id,
                    title: card.title ?? example.config.title,
                    family: .unsupported,
                    source: example.config.source,
                    provenance: example.config.provenance
                ),
                value: example.value,
                sampledAt: example.sampledAt,
                issue: example.issue,
                sourceIsStale: example.sourceIsStale,
                sourceDocument: example.sourceDocument,
                failedResponse: example.failedResponse,
                failureValuePolicy: example.failureValuePolicy,
                fieldNotices: example.fieldNotices
            )
        }

        guard let example, example.config.family.rawValue == card.type else {
            let provenance: SourceProvenance = example?.config.provenance
                ?? configuredSource.map { $0.provenance ?? .live }
                ?? (isBuiltInDemoSource(card.binding.source) ? .fixture : .live)
            return WidgetSnapshot(
                config: .init(
                    id: card.id,
                    title: card.title ?? card.type,
                    family: .unsupported,
                    source: card.binding.source,
                    provenance: provenance
                ),
                value: .unsupported(card.notice ?? String(localized: "No native provider for this type and binding.", locale: locale)),
                sampledAt: nil,
                issue: .unsupported,
                sourceDocument: example?.sourceDocument,
                failedResponse: example?.failedResponse,
                fieldNotices: example?.fieldNotices ?? [:]
            )
        }

        let value = CardFieldSelection(binding: card.binding).project(example.value, locale: locale)
        return WidgetSnapshot(
            config: .init(
                id: card.id,
                title: card.title ?? example.config.title,
                family: example.config.family,
                source: example.config.source,
                staleAfter: example.config.staleAfter,
                provenance: example.config.provenance
            ),
            value: value,
            sampledAt: example.sampledAt,
            issue: example.issue,
            sourceIsStale: example.sourceIsStale,
            sourceDocument: example.sourceDocument,
            failedResponse: example.failedResponse,
            failureValuePolicy: example.failureValuePolicy,
            fieldNotices: example.fieldNotices
        )
    }
}

/// Typed identifiers for Settings destinations so route gating is testable in DashboardCore.
public enum DashboardSettingsRouteID: String, CaseIterable, Hashable, Sendable {
    case connection, sources, fields, metrics, layouts, layout, demo, syncHistory, advanced, about, developer
}

/// Actionable recovery destination surfaced on the dashboard only when a failure banner is active.
public enum DashboardFailureRoute: Equatable, Sendable {
    case signInAgain
    case openSettings

    public static func hostFailureRoute(hasError: Bool, needsSignIn: Bool) -> DashboardFailureRoute? {
        guard hasError else { return nil }
        return needsSignIn ? .signInAgain : .openSettings
    }

    public static func storedConfigurationFailureRoute(hasError: Bool) -> DashboardFailureRoute? {
        hasError ? .openSettings : nil
    }
}

/// Capability-driven visibility contract for Settings destinations and advanced configuration tools.
public enum DashboardSettingsCatalog {
    public static func visibleRoutes(
        for policy: CapabilityPolicy,
        includeDeveloperRoutes: Bool
    ) -> [DashboardSettingsRouteID] {
        var routes: [DashboardSettingsRouteID] = []
        if policy.allows(.beszel) {
            routes.append(.connection)
        }
        if policy.allows(.homepage) {
            routes.append(contentsOf: [.sources, .fields])
        }
        if policy.allows(.beszel) {
            routes.append(.metrics)
        }
        routes.append(contentsOf: [.layouts, .layout])
        if policy.allows(.healthyDemo) {
            routes.append(.demo)
        }
        if policy.allows(.iCloudSync) {
            routes.append(.syncHistory)
        }
        routes.append(contentsOf: [.advanced, .about])
        if includeDeveloperRoutes, policy.allows(.scenarioGallery) {
            routes.append(.developer)
        }
        return routes
    }

    public static func allowsExampleBoard(for policy: CapabilityPolicy) -> Bool {
        policy.allows(.healthyDemo)
    }

    public static func allowsHomepageConfiguration(for policy: CapabilityPolicy) -> Bool {
        policy.allows(.homepage)
    }
}
