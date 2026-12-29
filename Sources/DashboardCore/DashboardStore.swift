import Foundation
import Observation

@MainActor @Observable public final class DashboardStore {
    public private(set) var hosts: [HostSnapshot] = []
    public private(set) var loading = false
    public private(set) var error: String?
    public private(set) var needsSignIn = false
    public private(set) var lastSuccess: Date?
    public private(set) var isDemo = true
    public private(set) var generation = 0
    public private(set) var alerts: [HubAlert] = []
    /// False until this provider's alerts have been read once. The computers arrive first.
    public private(set) var alertsLoaded = false
    /// True when the latest alert read failed, so `alerts` is what the app knew before.
    public private(set) var alertsUnavailable = false
    /// When the current provider took over. Sample data is as old as this, however long it stays on screen.
    public private(set) var startedAt = Date()
    private var provider: any DashboardProvider
    private var activeRefresh: Task<[HostSnapshot], Error>?
    private var refreshSequence = 0
    public init(provider: any DashboardProvider = FixtureProvider(now: Date())) { self.provider = provider }
    public func use(_ provider: any DashboardProvider, demo: Bool) {
        generation += 1
        activeRefresh?.cancel()
        activeRefresh = nil
        self.provider = provider
        isDemo = demo
        hosts = []
        error = nil
        loading = false
        lastSuccess = nil
        needsSignIn = false
        alerts = []
        alertsLoaded = false
        alertsUnavailable = false
        startedAt = Date()
    }
    /// Stops updates until someone signs in. Real computers stay on screen as last known; sample ones go.
    public func requireSignIn() {
        let kept = isDemo ? [] : hosts, keptAlerts = isDemo ? [] : alerts, success = isDemo ? nil : lastSuccess
        use(SignedOutProvider(), demo: false)
        hosts = kept
        alerts = keptAlerts
        alertsUnavailable = true
        lastSuccess = success
        needsSignIn = true
        error = DashboardError.authentication.localizedDescription
    }
    public func refresh() async {
        guard !Task.isCancelled, !needsSignIn else { return }
        if let activeRefresh, !activeRefresh.isCancelled, loading { return }
        let requestGeneration = generation
        refreshSequence += 1
        let sequence = refreshSequence
        let activeProvider = provider
        let task = Task { try await activeProvider.fetch() }
        let alertsTask = Task { try? await activeProvider.alerts() }
        activeRefresh = task
        loading = true
        defer {
            if refreshSequence == sequence {
                activeRefresh = nil
                if generation == requestGeneration { loading = false }
            }
        }
        do {
            let snapshot = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
                alertsTask.cancel()
            }
            guard generation == requestGeneration, refreshSequence == sequence, !Task.isCancelled else {
                alertsTask.cancel()
                return
            }
            hosts = snapshot
            lastSuccess = Date()
            error = nil
            await applyAlerts(from: alertsTask, generation: requestGeneration, sequence: sequence)
        } catch {
            alertsTask.cancel()
            guard generation == requestGeneration, refreshSequence == sequence, !Task.isCancelled else { return }
            if error as? DashboardError == .authentication { needsSignIn = true }
            self.error = (error as? DashboardError)?.localizedDescription ?? "Refresh failed. Retrying automatically."
        }
    }
    /// A failed read keeps the earlier alerts and never fails the refresh.
    private func applyAlerts(from alertsTask: Task<[AlertRecord]?, Never>, generation requested: Int, sequence: Int) async {
        let loaded = await withTaskCancellationHandler {
            await alertsTask.value
        } onCancel: {
            alertsTask.cancel()
        }
        guard generation == requested, refreshSequence == sequence, !Task.isCancelled else { return }
        if let loaded { alerts = loaded; alertsLoaded = true }
        alertsUnavailable = loaded == nil
    }
    public func poll() async {
        while !Task.isCancelled {
            await refresh()
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }
}

/// Stands in for a hub after its session ended. It has nothing to show and asks for nothing.
private struct SignedOutProvider: DashboardProvider {
    func fetch() async throws -> [HostSnapshot] { throw DashboardError.authentication }
}

/// The range one detail screen shows. A chart stays until its replacement has loaded.
@MainActor @Observable public final class HostHistoryLoader {
    public enum Phase: Equatable, Sendable { case ready, loading, failed(String) }
    public private(set) var phase = Phase.ready
    /// The range that `samples` covers, which is the last one that loaded.
    public private(set) var shown = HostHistoryRange.hour
    /// Samples of `shown`. Empty for the last hour, which every refresh already brings.
    public private(set) var samples: [MetricPoint] = []
    private var hostID: String?
    private var sequence = 0
    public init() {}
    public func load(_ range: HostHistoryRange, of hostID: String, from archive: (any HostHistoryArchive)?) async {
        sequence += 1
        let current = sequence
        if self.hostID != hostID { self.hostID = hostID; shown = .hour; samples = [] }
        guard range != .hour, let archive else { shown = .hour; samples = []; phase = .ready; return }
        phase = .loading
        do {
            let loaded = try await archive.history(of: hostID, range: range)
            guard current == sequence, !Task.isCancelled else {
                if current == sequence, phase == .loading { phase = .ready }
                return
            }
            samples = loaded; shown = range; phase = .ready
        } catch {
            guard current == sequence, !Task.isCancelled, !(error is CancellationError) else {
                if current == sequence, phase == .loading { phase = .ready }
                return
            }
            phase = .failed((error as? DashboardError)?.localizedDescription ?? String(localized: "This range could not be loaded."))
        }
    }
}
