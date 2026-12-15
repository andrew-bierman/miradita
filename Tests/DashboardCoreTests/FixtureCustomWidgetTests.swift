import Foundation
import XCTest
import DashboardCore

final class FixtureCustomWidgetTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1000)
    private func sample(_ value: StatisticValue, age: TimeInterval = 0, provenance: SourceProvenance = .fixture,
                        source: String = "homepage:queue", issue: WidgetIssue? = nil) -> WidgetSnapshot {
        .init(config: .init(id: "queue", title: "Queue", family: .statistics, source: source,
                            staleAfter: 180, provenance: provenance),
              value: .statistics([.init(id: "pending", label: "Pending", value: value, unit: "")]),
              sampledAt: now.addingTimeInterval(-age), issue: issue)
    }
    private func definition() throws -> FixtureCustomWidget {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "custom-queue-widget", withExtension: "json", subdirectory: "Fixtures"))
        guard case .count(let widget) = try FixtureCustomWidget.parse(Data(contentsOf: file))
        else { throw FixtureCustomWidget.ParseError.invalid }
        return widget
    }
    func testExistingQueueFixtureZeroVersusMissingOrStale() throws {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "kitchen-sink-payloads", withExtension: "json", subdirectory: "Fixtures"))
        struct Payload: Decodable {
            let queue: [String: StatisticValue]
            enum CodingKeys: String, CodingKey { case queue = "/queue" }
        }
        let payload = try JSONDecoder().decode(Payload.self, from: Data(contentsOf: file))
        let zero = try XCTUnwrap(payload.queue["pending"])
        let widget = try definition()
        XCTAssertEqual(widget.provenance, .fixture)
        // Reuse the fixture's typed numeric value in a synthetic healthy preview.
        XCTAssertEqual(widget.read(sample(zero), at: now), .value(0))
        XCTAssertEqual(widget.read(sample(zero, age: 180), at: now), .stale(0))
        XCTAssertEqual(widget.read(sample(.missing), at: now), .unknown)
        XCTAssertEqual(widget.read(sample(.boolean(false)), at: now), .unknown)
        XCTAssertEqual(widget.read(sample(.number(1.5)), at: now), .unknown)
        // The original fixture's "Credential required" state must never display fresh zero.
        XCTAssertEqual(widget.read(sample(zero, issue: .authentication), at: now), .unknown)
    }
    func testLiveOrDifferentSourceIsNeverRead() throws {
        let widget = try definition()
        XCTAssertEqual(widget.read(sample(.number(20), provenance: .live), at: now), .unknown)
        XCTAssertEqual(widget.read(sample(.number(20), source: "homepage:other"), at: now), .unknown)
    }
    func testUnknownTypeHasFallbackAndUnsafeKeysAreRejected() throws {
        let source = #"{"version":1,"type":"chart","title":"Queue","field":"pending","layout":"stacked"}"#
        guard case .unsupported = try FixtureCustomWidget.parse(Data(source.utf8)) else { return XCTFail("Expected fallback") }
        XCTAssertThrowsError(try FixtureCustomWidget.parse(Data(source.replacingOccurrences(of: "\"chart\"", with: "\"count\",\"script\":\"alert(1)\"").utf8)))
        XCTAssertThrowsError(try FixtureCustomWidget.parse(Data(source.replacingOccurrences(of: "\"version\":1", with: "\"version\":true").utf8)))
        XCTAssertThrowsError(try FixtureCustomWidget.parse(Data(repeating: 32, count: 1025)))
        XCTAssertThrowsError(try FixtureCustomWidget.parse(Data(source.replacingOccurrences(of: "\"chart\"", with: "\"count\"").replacingOccurrences(of: "pending", with: "raw.secret").utf8)))
        XCTAssertThrowsError(try FixtureCustomWidget.parse(Data(source.replacingOccurrences(of: "\"chart\"", with: "\"count\"").replacingOccurrences(of: "stacked", with: "dynamic").utf8)))
    }
}
