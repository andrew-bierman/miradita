import Foundation
import XCTest
@testable import DashboardCore

final class SourceLayoutBaselineTests: XCTestCase {
    func testAnonymousConnectionUsesCanonicalEndpointAndProtectedScope() throws {
        let first = try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://EXAMPLE.invalid:443/api/services")!)
        XCTAssertEqual(first, try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/api/services")!))
        XCTAssertNotEqual(first, try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://other.invalid/api/services")!))
        XCTAssertNotEqual(first, try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/other/services")!))
        XCTAssertNotEqual(first, try SourceLayoutConnection(provider: "another", boardURL: URL(string: "https://example.invalid/api/services")!))
        let protected = try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/api/services")!, authorization: SourceAuthorizationReference(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, origin: URL(string: "https://example.invalid")!, method: .bearer))
        XCTAssertNotEqual(first, protected)
        XCTAssertThrowsError(try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://elsewhere.invalid/api/services")!, authorization: SourceAuthorizationReference(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, origin: URL(string: "https://example.invalid")!, method: .bearer)))
        let text = String(decoding: try JSONEncoder().encode(protected), as: UTF8.self)
        XCTAssertFalse(text.contains("example.invalid"))
        XCTAssertFalse(text.contains("profile-one"))
        XCTAssertThrowsError(try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://user:secret@example.invalid/api/services")!))
        XCTAssertThrowsError(try SourceLayoutConnection(provider: "homepage", boardURL: URL(string: "https://example.invalid/api/services?token=secret")!))
    }

    func testSnapshotIdentityIsSeparateFromMatchingIdentityAndOrder() throws {
        let connection = try SourceLayoutConnection(provider: "provider", boardURL: URL(string: "https://example.invalid/board")!)
        let cards: [SourceLayoutBaseline.Card] = [
            .init(id: "position-9", identity: .upstream("stable"), card: .init(id: "wire", type: "future", binding: .init(source: "source"))),
            .init(id: "position-2", identity: nil, card: .init(id: "unknown", type: "unsupported", binding: .init(source: "unknown")))
        ]
        var baseline = SourceLayoutBaseline(connection: connection, cards: cards, sections: [.init(id: "group-snapshot", identity: nil, title: "Parent / Child", cardIDs: cards.map(\.id))], unsupported: ["Tabs are not projected"])
        XCTAssertNoThrow(try baseline.validated())
        XCTAssertNil(baseline.hints.columns)
        XCTAssertNil(baseline.sections?.first?.identity, "Breadcrumb/ordinal cannot become automatic merge identity")
        baseline.cards.append(cards[0])
        XCTAssertThrowsError(try baseline.validated())
    }
}
