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
    }
    public func refresh() async {
        guard !Task.isCancelled, !needsSignIn else { return }
        if let activeRefresh, !activeRefresh.isCancelled, loading { return }
        let requestGeneration = generation
        refreshSequence += 1
        let sequence = refreshSequence
        let activeProvider = provider
        let task = Task { try await activeProvider.fetch() }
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
            }
            guard generation == requestGeneration, refreshSequence == sequence, !Task.isCancelled else { return }
            hosts = snapshot
            lastSuccess = Date()
            error = nil
        } catch {
            guard generation == requestGeneration, refreshSequence == sequence, !Task.isCancelled else { return }
            if error as? DashboardError == .authentication { needsSignIn = true }
            self.error = (error as? DashboardError)?.localizedDescription ?? "Refresh failed. Retrying automatically."
        }
    }
    public func poll() async {
        while !Task.isCancelled {
            await refresh()
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }
}
