import Foundation
import Testing
@testable import DashboardCore

@Suite("DashboardAppearance & AppIdentity")
struct DashboardAppearanceTests {
    @Test("Background and Accent expose expected titles and Codable round-trips")
    func appearanceTitlesAndCodable() throws {
        #expect(DashboardAppearance.standard == DashboardAppearance(background: .system, accent: .system))
        #expect(DashboardAppearance.Background.allCases.map(\.title) == ["System", "Midnight", "Slate"])
        #expect(DashboardAppearance.Accent.allCases.map(\.title) == ["System", "Blue", "Teal", "Purple"])

        let custom = DashboardAppearance(background: .midnight, accent: .teal)
        let data = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(DashboardAppearance.self, from: data)
        #expect(decoded == custom)
    }

    @Test("AppIdentity.displayName returns non-empty fallback when bundle display name is unset")
    func appIdentityFallback() {
        #expect(!AppIdentity.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}
