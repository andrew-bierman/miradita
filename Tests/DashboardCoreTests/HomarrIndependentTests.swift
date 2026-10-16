import XCTest
@testable import DashboardCore

/// Independently constructed from the pinned Homarr source; these are not captured responses.
final class HomarrIndependentTests: XCTestCase {
    private let sampledAt = Date(timeIntervalSince1970: 1_700_000_000)
    private func envelope(_ payload: String, metadata: String = "") -> Data {
        Data("{\"result\":{\"data\":{\"json\":\(payload)\(metadata)}}}".utf8)
    }
    private func catalog(_ metrics: String) -> Data {
        envelope("{\"name\":\"Independent fixture\",\"metrics\":\(metrics)}")
    }
    private func snapshot(values: String = "{}", stale: Bool = false, error: Bool = false, updatedAt: String = "1700000000000") -> Data {
        envelope("{\"values\":\(values),\"updatedAt\":\(updatedAt),\"retryAt\":0,\"error\":\(error),\"stale\":\(stale)}")
    }
    private func rows(_ snapshot: WidgetSnapshot) throws -> [Statistic] {
        guard case .statistics(let rows) = snapshot.value else {
            XCTFail("Expected shared statistics renderer")
            throw HomarrStatisticsError.unsupportedPayload
        }
        return rows
    }

    func testExamplesMatchUpstreamAudiobookshelfAndMediaCatalogs() throws {
        // packages/integrations/src/stats/existing.ts: Audiobookshelf and media adapters.
        let examples = HomarrStatisticsExamples.samples(now: sampledAt)
        XCTAssertEqual(examples.count, 2)
        let books = try XCTUnwrap(examples.first { $0.id == "homarr:books" })
        let media = try XCTUnwrap(examples.first { $0.id == "homarr:media" })
        let bookRows = try rows(books)
        XCTAssertEqual(bookRows.map(\.id), ["libraryCount", "totalAudiobooks", "totalPodcasts", "totalListeningTimeSeconds", "activeSessions"])
        XCTAssertEqual(bookRows.map(\.label), ["Libraries", "Audiobooks", "Podcasts", "Listening time", "Active sessions"])
        XCTAssertEqual(bookRows.map(\.unit), ["count", "count", "count", "seconds", "count"])
        let mediaRows = try rows(media)
        XCTAssertEqual(mediaRows.map(\.id), ["sessions"])
        XCTAssertEqual(mediaRows.map(\.label), ["Playback sessions"])
        XCTAssertEqual(mediaRows.map(\.unit), ["count"])
        for example in examples {
            XCTAssertNil(example.issue)
            XCTAssertEqual(example.sampledAt, sampledAt)
            XCTAssertEqual(example.config.family, .statistics)
        }
    }

    func testScalarKindsMissingValuesAndUnknownUnitsAreNotCoerced() throws {
        // StatsValue = number | string | boolean | null. Unknown units pass through for forward compatibility.
        let fields = ["zero", "false", "text", "null", "absent"]
        let metrics = "[" + fields.map { "{\"key\":\"\($0)\",\"label\":\"\($0)\",\"unit\":\"future-unit\"}" }.joined(separator: ",") + "]"
        let mapped = try HomarrStatistics.decode(catalog: catalog(metrics), snapshot: snapshot(values: #"{"zero":0,"false":false,"text":"0","null":null,"uncatalogued":99}"#), integrationID: "scalars")
        let mappedRows = try rows(mapped)
        XCTAssertEqual(mappedRows.map(\.id), fields)
        XCTAssertEqual(mappedRows.map(\.value), [.number(0), .boolean(false), .text("0"), .missing, .missing])
        XCTAssertEqual(mappedRows.map(\.unit), Array(repeating: "future-unit", count: 5))
    }

    func testLocalFreshnessExpiresAtExactlyOneHour() throws {
        // request-handler/src/stats.ts uses age >= FRESH_MS, with FRESH_MS = 60 * 60 * 1000.
        let mapped = try HomarrStatistics.decode(catalog: catalog("[]"), snapshot: snapshot(), integrationID: "age")
        XCTAssertFalse(mapped.isStale(at: sampledAt.addingTimeInterval(3599.999)))
        XCTAssertTrue(mapped.isStale(at: sampledAt.addingTimeInterval(3600)))
    }

    func testServerStaleSurvivesAFailedRefreshWithFreshTimestamp() throws {
        let mapped = try HomarrStatistics.decode(catalog: catalog("[]"), snapshot: snapshot(stale: true), integrationID: "stale")
        XCTAssertTrue(mapped.sourceIsStale)
        XCTAssertTrue(mapped.isStale(at: sampledAt))
        let failed = mapped.failing(.unavailable)
        XCTAssertEqual(failed.sampledAt, sampledAt)
        XCTAssertTrue(failed.sourceIsStale)
        XCTAssertTrue(failed.isStale(at: sampledAt))
        XCTAssertEqual(failed.issue, .unavailable)
    }

    func testUnsupportedSuperJSONTransformationIsRejected() {
        // Annotated values need SuperJSON interpretation; this limited mapper must not silently reinterpret them.
        let annotated = envelope(#"{"values":{"duration":"NaN"},"updatedAt":1700000000000,"retryAt":0,"error":false,"stale":false}"#, metadata: #", "meta":{"values":{"values.duration":["number"]},"v":1}"#)
        XCTAssertThrowsError(try HomarrStatistics.decode(catalog: catalog(#"[{"key":"duration","label":"Duration","unit":"seconds"}]"#), snapshot: annotated, integrationID: "annotated")) {
            XCTAssertEqual($0 as? HomarrStatisticsError, .unsupportedPayload)
        }
    }

    func testEmptyCatalogAndUninitializedSnapshotAreValid() throws {
        let mapped = try HomarrStatistics.decode(catalog: catalog("[]"), snapshot: snapshot(updatedAt: "null"), integrationID: "empty")
        XCTAssertTrue(try rows(mapped).isEmpty)
        XCTAssertNil(mapped.sampledAt)
        XCTAssertNil(mapped.issue)
        XCTAssertTrue(mapped.isStale(at: sampledAt))
    }

    func testCachedErrorIsGenericAndOnlyExplicitRPCAuthCodesDemandAuthentication() throws {
        let cached = try HomarrStatistics.decode(catalog: catalog("[]"), snapshot: snapshot(error: true), integrationID: "cached")
        XCTAssertEqual(cached.issue, .unavailable)
        XCTAssertEqual(cached.sampledAt, sampledAt)
        for (code, expected) in [("UNAUTHORIZED", HomarrStatisticsError.authentication), ("FORBIDDEN", .authentication), ("INTERNAL_SERVER_ERROR", .unavailable)] {
            let error = Data("{\"error\":{\"json\":{\"message\":\"opaque server detail\",\"code\":-32001,\"data\":{\"code\":\"\(code)\"}}}}".utf8)
            XCTAssertThrowsError(try HomarrStatistics.decode(catalog: catalog("[]"), snapshot: error, integrationID: "rpc")) {
                XCTAssertEqual($0 as? HomarrStatisticsError, expected)
            }
        }
    }
}
