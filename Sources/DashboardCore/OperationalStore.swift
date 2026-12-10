import Foundation
import Observation

@MainActor @Observable public final class OperationalStore {
    public private(set) var snapshots: [String: WidgetSnapshot] = [:]
    public private(set) var loading = false
    private var sourceScopes: [String: OperationalSource] = [:]
    private var lastSuccessful: [String: WidgetSnapshot] = [:]
    private var generation = 0
    private var timeSeries: [String: ObservedTimeSeries] = [:]
    private var authorizationRevision: UInt64?
    public func reset() { generation += 1; snapshots = [:]; timeSeries = [:]; sourceScopes = [:]; lastSuccessful = [:]; loading = false }
    private let provider: any OperationalProviding
    public init(provider: any OperationalProviding = OperationalClient()) { self.provider = provider }
    public func refresh(sources: [OperationalSource]) async {
        let credentialRevision = await provider.authorizationRevision
        guard !loading else { return }
        if authorizationRevision != credentialRevision {
            reset()
            authorizationRevision = credentialRevision
        }
        let selected = Set(sources.map(\.id))
        for id in Array(sourceScopes.keys) where !selected.contains(id) {
            snapshots[id] = nil; sourceScopes[id] = nil; lastSuccessful[id] = nil
        }
        timeSeries = timeSeries.filter { selected.contains($0.key) }
        let requestGeneration = generation
        loading = true
        defer { if generation == requestGeneration { loading = false } }
        for source in Set(sources) {
            guard !Task.isCancelled, generation == requestGeneration else { return }
            if sourceScopes[source.id] != source {
                snapshots[source.id] = nil; lastSuccessful[source.id] = nil; timeSeries[source.id] = nil
                sourceScopes[source.id] = source
            }
            if source.presentation == .timeSeries {
                if timeSeries[source.id]?.source != source {
                    timeSeries[source.id] = ObservedTimeSeries(source: source)
                    snapshots[source.id] = nil
                }
            } else if timeSeries.removeValue(forKey: source.id) != nil { snapshots[source.id] = nil }
            do {
                let snapshot = try await provider.fetch(source: source, now: Date())
                guard await provider.authorizationRevision == credentialRevision else { return }
                guard !Task.isCancelled, generation == requestGeneration else { return }
                let receivedAt = Date()
                let displayed = snapshot.issue == nil || snapshot.failureValuePolicy == .preserveProvided ? snapshot
                    : lastSuccessful[source.id]?.retainingSample(after: snapshot, receivedAt: receivedAt) ?? snapshot
                let projected = timeSeries[source.id]?.ingest(displayed, now: receivedAt) ?? displayed
                snapshots[source.rawValue] = projected
                if snapshot.issue == nil { lastSuccessful[source.id] = projected }
            } catch {
                guard !(error is CancellationError), await provider.authorizationRevision == credentialRevision else { return }
                guard !Task.isCancelled, generation == requestGeneration else { return }
                let issue: WidgetIssue = error as? DashboardError == .authentication || error is SourceAuthorizationError ? .authentication : .unavailable
                let failure = snapshots[source.rawValue]?.failing(issue) ?? WidgetSnapshot(
                    config: .init(id: source.rawValue, title: source.title, family: source.family, source: "Configured source", provenance: source.provenance ?? .live),
                    value: source.emptyValue, sampledAt: nil, issue: issue)
                snapshots[source.rawValue] = timeSeries[source.id]?.ingest(failure, now: Date()) ?? failure
            }
        }
    }
    public func poll(sources: [OperationalSource]) async {
        while !Task.isCancelled {
            await refresh(sources: sources)
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }
}
