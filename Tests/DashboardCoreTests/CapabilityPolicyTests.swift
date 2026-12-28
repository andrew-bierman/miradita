import XCTest
@testable import DashboardCore

final class CapabilityPolicyTests: XCTestCase {
    func testConfiguredSourceIdentityDoesNotImplyLegacyCapabilities() throws {
        let homepageOnly = try CapabilityPolicy(enabled: [.homepage])
        for id in ["beszel", "homarr:queue", "demo:showcase:demo-queue", "demo:audiobookshelf", "demo:jellyfin", "demo:services"] {
            let source = OperationalSource(id: id, title: "Configured queue", presentation: .statistics,
                endpoint: URL(string: "https://example.com/queue")!, fields: [.init(key: "observed", label: "Observed")])
            let card = DashboardConfiguration.Card(id: "configured", type: "statistics", binding: .init(source: id))
            XCTAssertNil(homepageOnly.resolve(card: card, source: source), "Configured identity is opaque: \(id)")
            var mismatched = source; mismatched.id = "another-source"
            XCTAssertNotNil(homepageOnly.resolve(card: card, source: mismatched), "Unmatched binding keeps legacy gate: \(id)")
            XCTAssertNotNil(homepageOnly.resolve(card: card, source: nil), "Unconfigured binding keeps legacy gate: \(id)")
            var differentFamily = card; differentFamily.type = "list"
            XCTAssertNotNil(homepageOnly.resolve(card: differentFamily, source: source), "Family mismatch keeps legacy gate: \(id)")
            var explicit = card; explicit.capability = "homarrImport"
            XCTAssertNotNil(homepageOnly.resolve(card: explicit, source: source), "An explicit gate still applies")
            var incompatible = card; incompatible.type = "homarr:statistics"
            XCTAssertNotNil(homepageOnly.resolve(card: incompatible, source: source), "Legacy type semantics still apply")
            var host = card; host.type = "hosts"
            XCTAssertNotNil(homepageOnly.resolve(card: host, source: source), "Direct host semantics still require Beszel")
        }
    }

    func testConfiguredSourcePrecedesBuiltInDemoFixturesBeforeAndAfterFirstSnapshot() throws {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        for id in ["demo:showcase:demo-queue", "demo:audiobookshelf", "demo:jellyfin", "demo:services"] {
            let presentation: OperationalSource.Presentation = id == "demo:services" ? .list : .statistics
            let source = OperationalSource(
                id: id,
                title: "Configured \(id)",
                presentation: presentation,
                endpoint: URL(string: "https://example.com/status")!,
                fields: [.init(key: "observed", label: "Observed")]
            )
            let card = DashboardConfiguration.Card(id: "card-\(id)", type: source.family.rawValue, binding: .init(source: id))

            // Before first snapshot arrives: must NOT borrow built-in demo fixture values or fields.
            let emptyCatalog = DashboardCardSnapshotResolver.layoutSnapshots(
                operationalSnapshots: [:],
                configuredSources: [source],
                policy: .release,
                fixtureTime: now
            )
            XCTAssertNil(emptyCatalog[id], "Missing configured snapshot must not borrow built-in demo catalog entry: \(id)")
            let missingResolved = DashboardCardSnapshotResolver.resolveSnapshot(
                card: card,
                configuredSource: source,
                operationalSnapshots: [:],
                policy: .release,
                fixtureTime: now
            )
            if case .unsupported = missingResolved.value {} else {
                XCTFail("Missing configured snapshot must not fall back to fixture data for \(id): \(missingResolved.value)")
            }
            XCTAssertEqual(missingResolved.config.provenance, .live)

            // Once the configured source's own snapshot arrives: ONLY its own field identity is returned.
            let liveValue: WidgetValue = presentation == .list
                ? .list([StatusItem(id: "observed", title: "Observed item", detail: "Live", state: "up")])
                : .statistics([Statistic(id: "observed", label: "Observed", value: .number(42), unit: "")])
            let liveSnapshot = WidgetSnapshot(
                config: .init(id: id, title: source.title, family: source.family, source: id, provenance: .live),
                value: liveValue,
                sampledAt: now
            )
            let loadedCatalog = DashboardCardSnapshotResolver.layoutSnapshots(
                operationalSnapshots: [id: liveSnapshot],
                configuredSources: [source],
                policy: .release,
                fixtureTime: now
            )
            XCTAssertEqual(loadedCatalog[id]?.config.provenance, .live)
            let loadedResolved = DashboardCardSnapshotResolver.resolveSnapshot(
                card: card,
                configuredSource: source,
                operationalSnapshots: [id: liveSnapshot],
                policy: .release,
                fixtureTime: now
            )
            XCTAssertEqual(loadedResolved.config.provenance, .live)
            switch loadedResolved.value {
            case .statistics(let items):
                XCTAssertEqual(items.map(\.id), ["observed"], "Must not leak built-in demo fields for \(id)")
            case .list(let items):
                XCTAssertEqual(items.map(\.id), ["observed"], "Must not leak built-in demo list items for \(id)")
            default:
                XCTFail("Expected live projected value for \(id), got \(loadedResolved.value)")
            }
        }
    }

    func testBuiltInDemoBindingsRespectHealthyDemoPolicyWithoutCollidingConfiguredSources() throws {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let noDemo = try CapabilityPolicy(enabled: [.homepage, .beszel])
        let demoCards: [DashboardConfiguration.Card] = [
            .init(id: "showcase", type: "statistics", binding: .init(source: "demo:showcase:demo-queue")),
            .init(id: "books", type: "statistics", binding: .init(source: "demo:audiobookshelf")),
            .init(id: "media", type: "statistics", binding: .init(source: "demo:jellyfin")),
            .init(id: "services", type: "list", binding: .init(source: "demo:services")),
        ]

        // Enabled (.release includes .healthyDemo): genuine built-in examples resolve with fixture provenance.
        let enabledCatalog = DashboardCardSnapshotResolver.layoutSnapshots(
            operationalSnapshots: [:],
            configuredSources: [],
            policy: .release,
            fixtureTime: now
        )
        for card in demoCards {
            XCTAssertNil(CapabilityPolicy.release.resolve(card: card, source: nil), "Release enables healthy demo: \(card.binding.source)")
            XCTAssertEqual(enabledCatalog[card.binding.source]?.config.provenance, .fixture)
            let resolved = DashboardCardSnapshotResolver.resolveSnapshot(
                card: card,
                configuredSource: nil,
                operationalSnapshots: [:],
                policy: .release,
                fixtureTime: now
            )
            XCTAssertEqual(resolved.config.provenance, .fixture)
            if case .unsupported = resolved.value {
                XCTFail("Expected built-in demo snapshot under Release for \(card.binding.source)")
            }
        }

        // Disabled (.healthyDemo off): policy explains unavailability and resolver never leaks fixture data.
        let disabledCatalog = DashboardCardSnapshotResolver.layoutSnapshots(
            operationalSnapshots: [:],
            configuredSources: [],
            policy: noDemo,
            fixtureTime: now
        )
        XCTAssertTrue(disabledCatalog.isEmpty)
        for card in demoCards {
            let reason = try XCTUnwrap(noDemo.resolve(card: card, source: nil), "Demo binding must require Healthy demo: \(card.binding.source)")
            XCTAssertTrue(reason.contains("Healthy demo"), "Expected Healthy demo reason, got: \(reason)")
            let resolved = DashboardCardSnapshotResolver.resolveSnapshot(
                card: card,
                configuredSource: nil,
                operationalSnapshots: [:],
                policy: noDemo,
                fixtureTime: now
            )
            if case .unsupported = resolved.value {} else {
                XCTFail("Healthy demo disabled must not render fixture values for \(card.binding.source)")
            }
            XCTAssertEqual(resolved.config.provenance, .fixture)
        }
    }

    func testSourceChoiceCatalogKeepsConfiguredCollidingIDsAvailable() throws {
        let homepageOnly = try CapabilityPolicy(enabled: [.homepage])
        let sources = [
            OperationalSource(id: "homarr:queue", title: "Queue", presentation: .statistics,
                              endpoint: URL(string: "https://example.com/queue")!, fields: [.init(key: "waiting", label: "Waiting")]),
            OperationalSource(id: "beszel", title: "Ops Beszel", presentation: .statistics,
                              endpoint: URL(string: "https://example.com/beszel")!, fields: [.init(key: "active", label: "Active")]),
            OperationalSource(id: "demo:showcase:demo-queue", title: "Demo Queue", presentation: .statistics,
                              endpoint: URL(string: "https://example.com/demo")!, fields: [.init(key: "observed", label: "Observed")]),
        ]
        let releaseChoices = DashboardCardSourceChoice.available(sources: sources, hosts: [], policy: .release, family: "statistics")
        XCTAssertEqual(releaseChoices.map(\.bindingSource), ["homarr:queue", "beszel", "demo:showcase:demo-queue"])
        let homepageChoices = DashboardCardSourceChoice.available(sources: sources, hosts: [], policy: homepageOnly, family: "statistics")
        XCTAssertEqual(homepageChoices.map(\.bindingSource), ["homarr:queue", "beszel", "demo:showcase:demo-queue"])
    }
    func testPresetsDependenciesAndUnknownRequests() throws {
        XCTAssertEqual(CapabilityPolicy.release.enabled, [.homepage, .beszel, .healthyDemo, .iCloudSync])
        XCTAssertEqual(CapabilityPolicy.development.enabled, Set(Capability.allCases))
        XCTAssertThrowsError(try CapabilityPolicy(enabled: [.scenarioGallery]))
        XCTAssertThrowsError(try CapabilityPolicy(enabled: [.agentActivity]))
        XCTAssertThrowsError(try CapabilityPolicy(enabledNames: ["homepage", "unknown"]))
        XCTAssertNoThrow(try CapabilityPolicy(enabled: [.healthyDemo, .scenarioGallery]))
        #if DEBUG
        XCTAssertEqual(CapabilityPolicy.current, .development)
        #else
        XCTAssertEqual(CapabilityPolicy.current, .release)
        #endif
    }
    func testResolutionPreservesUnknownAndDisabledCards() throws {
        let legacy = DashboardConfiguration.Card(id: "books", type: "statistics", binding: .init(source: "homarr:books"))
        XCTAssertNotNil(CapabilityPolicy.release.resolve(card: legacy, source: nil))
        XCTAssertNil(CapabilityPolicy.development.resolve(card: legacy, source: nil))
        var unknown = legacy; unknown.capability = "futureFeature"
        XCTAssertTrue(try XCTUnwrap(CapabilityPolicy.development.resolve(card: unknown, source: nil)).contains("Unknown"))
        let noFeatures = try CapabilityPolicy(enabled: [])
        XCTAssertNotNil(noFeatures.resolve(card: DashboardConfiguration.standard.cards[0], source: nil))
        var source = OperationalSource(id: "ops", title: "Operations", presentation: .statistics, endpoint: URL(string: "https://example.com/status")!, fields: [])
        let card = DashboardConfiguration.Card(id: "ops", type: "statistics", binding: .init(source: "ops"))
        XCTAssertNil(CapabilityPolicy.release.resolve(card: card, source: source))
        XCTAssertNotNil(noFeatures.resolve(card: card, source: source))
        source.activity = .init(host: "host", provider: .codex)
        XCTAssertNotNil(CapabilityPolicy.release.resolve(card: card, source: source))
        XCTAssertNil(CapabilityPolicy.development.resolve(card: card, source: source))
        var explicit = card; explicit.capability = "scenarioGallery"
        XCTAssertNotNil(CapabilityPolicy.release.resolve(card: explicit, source: nil))
        XCTAssertNil(CapabilityPolicy.development.resolve(card: explicit, source: nil))
    }
    @MainActor func testRawHomarrGateAndNativePreservation() throws {
        let data = Data(#"{"name":"Offline","layouts":[{"id":"base","role":"base","columnCount":2}],"items":[]}"#.utf8)
        XCTAssertThrowsError(try ConfigurationStore.preview(data, policy: .release)) { error in
            guard case ConfigurationError.featureUnavailable = error else { return XCTFail("Expected capability diagnostic, got \(error)") }
        }
        XCTAssertEqual(try ConfigurationStore.preview(data, policy: .development).title, "Offline")
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ConfigurationStore(defaults: defaults, arguments: [], policy: .release)
        XCTAssertTrue(store.apply(try DashboardConfiguration.standard.encoded()))
        let saved = defaults.data(forKey: ConfigurationStore.storageKey)
        XCTAssertFalse(store.apply(data))
        XCTAssertTrue(try XCTUnwrap(store.error).contains("Homarr import"))
        XCTAssertEqual(defaults.data(forKey: ConfigurationStore.storageKey), saved)
        let native = DashboardConfiguration(title: "Saved", cards: [.init(id: "x", type: "statistics", binding: .init(source: "homarr:x"), capability: "homarrImport")])
        XCTAssertEqual(try ConfigurationStore.preview(native.encoded(), policy: .release), native)
    }
}
