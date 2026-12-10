import Foundation

public struct NamedDashboardLayout: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var configuration: DashboardConfiguration
    public var ownership: DashboardLayoutOwnership?

    public init(id: String = UUID().uuidString, name: String, configuration: DashboardConfiguration, ownership: DashboardLayoutOwnership? = nil) {
        self.id = id
        self.name = name
        self.configuration = configuration
        self.ownership = ownership
    }
}
