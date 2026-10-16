import Foundation
@testable import DashboardCore
extension OperationalSource {
    static let sampleStats = OperationalSource(id: "homepage:queue", title: "Queue", presentation: .statistics,
        endpoint: URL(string: "https://dashboard.example.invalid/api/services/proxy?group=Work&service=Queue&index=0")!,
        fields: ["pending", "claimed", "blocked", "completed"].map { .init(key: $0, label: $0.capitalized, kind: .count) },
        staleAfter: 91, freshness: .init(), homepage: .init(group: "Work", service: "Queue"))
    static let sampleList = OperationalSource(id: "homepage:workers", title: "Workers", presentation: .list,
        endpoint: URL(string: "https://dashboard.example.invalid/api/services/proxy?group=Work&service=Workers&index=0")!,
        fields: [.init(key: "gateway", label: "Process"), .init(key: "active_agents", label: "Workers", kind: .count), .init(key: "heartbeat", label: "Health")],
        staleAfter: 91, freshness: .init(), homepage: .init(group: "Work", service: "Workers"))
}
extension DeploymentConfiguration {
    static let sample = DeploymentConfiguration(boardURL: URL(string: "https://dashboard.example.invalid/api/services")!, sources: [.sampleStats, .sampleList])
}
