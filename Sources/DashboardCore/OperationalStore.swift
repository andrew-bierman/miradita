import Foundation
import Observation

@MainActor @Observable public final class OperationalStore {
    public private(set) var snapshots: [String: WidgetSnapshot] = [:]
    public private(set) var loading = false
    private var generation = 0
    private var timeSeries: [String: ObservedTimeSeries] = [:]
    public func reset() { generation += 1; snapshots = [:]; timeSeries = [:]; loading = false }
    private let provider: any OperationalProviding
    public init(provider: any OperationalProviding = OperationalClient()) { self.provider = provider }
    public func refresh(sources: [OperationalSource]) async {
        guard !loading else { return }
        let selected = Set(sources.map(\.id))
        for id in timeSeries.keys where !selected.contains(id) { snapshots[id] = nil }
        timeSeries = timeSeries.filter { selected.contains($0.key) }
        let requestGeneration = generation
        loading = true
        defer { if generation == requestGeneration { loading = false } }
        for source in Set(sources) {
            guard !Task.isCancelled, generation == requestGeneration else { return }
            if source.presentation == .timeSeries {
                if timeSeries[source.id]?.source != source {
                    timeSeries[source.id] = ObservedTimeSeries(source: source)
                    snapshots[source.id] = nil
                }
            } else if timeSeries.removeValue(forKey: source.id) != nil { snapshots[source.id] = nil }
            do {
                let snapshot = try await provider.fetch(source: source, now: Date())
                guard !Task.isCancelled, generation == requestGeneration else { return }
                snapshots[source.rawValue] = timeSeries[source.id]?.ingest(snapshot, now: Date()) ?? snapshot
            } catch {
                guard !Task.isCancelled, generation == requestGeneration else { return }
                let issue: WidgetIssue = error as? DashboardError == .authentication ? .authentication : .unavailable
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
