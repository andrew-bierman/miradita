import Foundation
import XCTest
@testable import DashboardCore

final class DashboardImportConfirmationTests: XCTestCase {
    func testConfirmationChecksLayoutIdentityOriginalContentOwnershipAndGeneration() throws {
        let current = try DashboardLayoutOwnership.migrateNative(.standard)
        let confirmation = DashboardImportConfirmation(layoutID: "A", original: current, sourceGeneration: 4)
        let candidate = DashboardOwnedLayout(configuration: .showcase, ownership: .init())
        XCTAssertEqual(try confirmation.confirm(candidate: candidate, currentLayoutID: "A", current: current, sourceGeneration: 4), candidate)
        XCTAssertThrowsError(try confirmation.confirm(candidate: candidate, currentLayoutID: "B", current: current, sourceGeneration: 4))
        XCTAssertThrowsError(try confirmation.confirm(candidate: candidate, currentLayoutID: "A", current: current, sourceGeneration: 5))
        var edited = current
        edited.configuration.title = "Changed"
        XCTAssertThrowsError(try confirmation.confirm(candidate: candidate, currentLayoutID: "A", current: edited, sourceGeneration: 4))
        var ownershipChanged = current
        ownershipChanged.ownership.version = 2
        XCTAssertThrowsError(try confirmation.confirm(candidate: candidate, currentLayoutID: "A", current: ownershipChanged, sourceGeneration: 4))
        XCTAssertEqual(current.configuration, .standard, "Guard is pure; no preference state is involved")
    }

    func testCandidateCannotOwnCardsAbsentFromItsConfiguration() throws {
        let current = try DashboardLayoutOwnership.migrateNative(.standard)
        let source = SourceLayoutBaseline(connection: try .init(provider: "provider", boardURL: URL(string: "https://example.invalid/board")!), cards: [.init(id: "wire", identity: .upstream("wire"), card: .init(id: "wire", type: "statistics", binding: .init(source: "feed")))])
        let candidate = DashboardOwnedLayout(configuration: .standard, ownership: .init(baseline: source, cardMappings: ["wire": "ghost"]))
        let confirmation = DashboardImportConfirmation(layoutID: "A", original: current, sourceGeneration: 0)
        XCTAssertThrowsError(try confirmation.confirm(candidate: candidate, currentLayoutID: "A", current: current, sourceGeneration: 0))
    }

    func testInvalidCandidateIsRejectedEvenWhenConfirmationIsFresh() throws {
        let current = try DashboardLayoutOwnership.migrateNative(.standard)
        var invalid = current
        invalid.configuration.columns = 9
        let confirmation = DashboardImportConfirmation(layoutID: "A", original: current, sourceGeneration: 0)
        XCTAssertThrowsError(try confirmation.confirm(candidate: invalid, currentLayoutID: "A", current: current, sourceGeneration: 0))
    }
}
