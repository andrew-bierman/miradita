import Foundation
import Observation

@MainActor @Observable public final class OperationalStore {
    private struct PausedAuthentication: Equatable {
        let authorizationRevision: UInt64
        let source: OperationalSource
    }

    public private(set) var snapshots: [String: WidgetSnapshot] = [:]
    public private(set) var loading = false
    private var sourceScopes: [String: OperationalSource] = [:]
    private var lastSuccessful: [String: WidgetSnapshot] = [:]
    private var generation = 0
    private var timeSeries: [String: ObservedTimeSeries] = [:]
    private var authorizationRevision: UInt64?
    private var activeRefresh: Task<Void, Never>?
    private var refreshSequence = 0
    private var pausedAuthentication: [String: PausedAuthentication] = [:]
    private static let maximumConcurrentRequests = 6
    public func reset() {
        generation += 1
        activeRefresh?.cancel()
        activeRefresh = nil
        snapshots = [:]
        timeSeries = [:]
        sourceScopes = [:]
        lastSuccessful = [:]
        pausedAuthentication.removeAll()
        loading = false
    }
    private let provider: any OperationalProviding
    public init(provider: any OperationalProviding = OperationalClient()) { self.provider = provider }
    public func refresh(sources: [OperationalSource]) async {
        await refresh(sources: sources, respectAuthenticationPause: false)
    }
    public func poll(sources: [OperationalSource]) async {
        while !Task.isCancelled {
            await refresh(sources: sources, respectAuthenticationPause: true)
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }
    private func refresh(sources: [OperationalSource], respectAuthenticationPause: Bool) async {
        guard !Task.isCancelled else { return }
        if let activeRefresh, !activeRefresh.isCancelled, loading { return }
        let credentialRevision = await provider.authorizationRevision
        guard !Task.isCancelled else { return }
        if let activeRefresh, !activeRefresh.isCancelled, loading { return }
        if authorizationRevision != credentialRevision {
            reset()
            authorizationRevision = credentialRevision
        }
        let selected = Set(sources.map(\.id))
        for id in Array(sourceScopes.keys) where !selected.contains(id) {
            snapshots[id] = nil; sourceScopes[id] = nil; lastSuccessful[id] = nil; pausedAuthentication[id] = nil
        }
        timeSeries = timeSeries.filter { selected.contains($0.key) }
        let requestGeneration = generation
        refreshSequence += 1
        let sequence = refreshSequence
        let activeProvider = provider
        loading = true
        var seen = Set<String>()
        let unique = sources.filter { seen.insert($0.id).inserted }
        let task = Task { @MainActor in
            // Each source publishes as it lands, so one slow source holds back only itself.
            await withTaskGroup(of: Void.self) { group in
                for (index, source) in unique.enumerated() {
                    if index >= Self.maximumConcurrentRequests { await group.next() }
                    group.addTask {
                        await self.refresh(source, provider: activeProvider, credentialRevision: credentialRevision,
                                           requestGeneration: requestGeneration, sequence: sequence, respectAuthenticationPause: respectAuthenticationPause)
                    }
                }
            }
        }
        activeRefresh = task
        defer {
            if refreshSequence == sequence {
                activeRefresh = nil
                if generation == requestGeneration { loading = false }
            }
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }
    private func refresh(_ source: OperationalSource, provider activeProvider: any OperationalProviding, credentialRevision: UInt64,
                         requestGeneration: Int, sequence: Int, respectAuthenticationPause: Bool) async {
        guard !Task.isCancelled, generation == requestGeneration, refreshSequence == sequence else { return }
        if sourceScopes[source.id] != source {
            snapshots[source.id] = nil; lastSuccessful[source.id] = nil; timeSeries[source.id] = nil
            pausedAuthentication[source.id] = nil
            sourceScopes[source.id] = source
        }
        if let paused = pausedAuthentication[source.id] {
            if paused.authorizationRevision == credentialRevision, paused.source == source {
                if respectAuthenticationPause { return }
            } else {
                pausedAuthentication[source.id] = nil
            }
        }
        if source.presentation == .timeSeries {
            if timeSeries[source.id]?.source != source {
                timeSeries[source.id] = ObservedTimeSeries(source: source)
                snapshots[source.id] = nil
            }
        } else if timeSeries.removeValue(forKey: source.id) != nil { snapshots[source.id] = nil }
        do {
            let snapshot = try await activeProvider.fetch(source: source, now: Date())
            guard await activeProvider.authorizationRevision == credentialRevision else { return }
            guard !Task.isCancelled, generation == requestGeneration, refreshSequence == sequence else { return }
            let receivedAt = Date()
            let displayed = snapshot.issue == nil || snapshot.failureValuePolicy == .preserveProvided ? snapshot
                : lastSuccessful[source.id]?.retainingSample(after: snapshot, receivedAt: receivedAt) ?? snapshot
            let projected = timeSeries[source.id]?.ingest(displayed, now: receivedAt) ?? displayed
            snapshots[source.rawValue] = projected
            if snapshot.issue == nil {
                lastSuccessful[source.id] = projected
                pausedAuthentication[source.id] = nil
            } else if snapshot.issue == .authentication {
                pausedAuthentication[source.id] = PausedAuthentication(authorizationRevision: credentialRevision, source: source)
            } else {
                pausedAuthentication[source.id] = nil
            }
        } catch {
            guard !(error is CancellationError), await activeProvider.authorizationRevision == credentialRevision else { return }
            guard !Task.isCancelled, generation == requestGeneration, refreshSequence == sequence else { return }
            let issue: WidgetIssue = error as? DashboardError == .authentication || error is SourceAuthorizationError ? .authentication : .unavailable
            if issue == .authentication {
                pausedAuthentication[source.id] = PausedAuthentication(authorizationRevision: credentialRevision, source: source)
            } else {
                pausedAuthentication[source.id] = nil
            }
            let failure = snapshots[source.rawValue]?.failing(issue) ?? WidgetSnapshot(
                config: .init(id: source.rawValue, title: source.title, family: source.family, source: "Configured source", provenance: source.provenance ?? .live),
                value: source.emptyValue, sampledAt: nil, issue: issue)
            snapshots[source.rawValue] = timeSeries[source.id]?.ingest(failure, now: Date()) ?? failure
        }
    }
}
