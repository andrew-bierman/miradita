import XCTest
@testable import DashboardCore

final class HomarrStatisticsTests: XCTestCase {
    private func payload(_ json: String) -> Data { Data("{\"result\":{\"data\":{\"json\":\(json)}}}".utf8) }
    private let catalog = #"{"name":"Library","iconUrl":"unused","metrics":[{"key":"totalAudiobooks","label":"Audiobooks","unit":"count"},{"key":"totalListeningTimeSeconds","label":"Listening time","unit":"seconds"},{"key":"activeSessions","label":"Active sessions","unit":"count"}]}"#

    func testCatalogOrderUnitsAndMillisecondsArePreserved() throws {
        let snapshot = try HomarrStatistics.decode(catalog: payload(catalog), snapshot: payload(#"{"values":{"activeSessions":0,"totalAudiobooks":128,"totalListeningTimeSeconds":3600,"extra":999},"updatedAt":1792080000000,"retryAt":0,"error":false,"stale":false}"#), integrationID: "books")
        guard case .statistics(let rows) = snapshot.value else { return XCTFail("Expected statistics") }
        XCTAssertEqual(rows.map(\.id), ["totalAudiobooks", "totalListeningTimeSeconds", "activeSessions"])
        XCTAssertEqual(rows.map(\.unit), ["count", "seconds", "count"])
        XCTAssertEqual(rows.map(\.value), [.number(128), .number(3600), .number(0)])
        XCTAssertEqual(snapshot.sampledAt, Date(timeIntervalSince1970: 1792080000))
        XCTAssertEqual(snapshot.config.id, "homarr:books")
        XCTAssertNil(snapshot.issue)
    }
    func testServerStalenessAndCachedFailureSurviveMapping() throws {
        let snapshot = try HomarrStatistics.decode(catalog: payload(catalog), snapshot: payload(#"{"values":{"totalAudiobooks":128},"updatedAt":1792080000000,"retryAt":1792080060000,"error":true,"stale":true}"#), integrationID: "books")
        XCTAssertTrue(snapshot.isStale(at: Date(timeIntervalSince1970: 1792080000)))
        XCTAssertEqual(snapshot.issue, .unavailable)
        guard case .statistics(let rows) = snapshot.value else { return XCTFail("Expected statistics") }
        XCTAssertEqual(rows[1].value, .missing)
        XCTAssertEqual(rows[0].value, .number(128))
    }
    func testNullSampleIsNeverStampedWithDownloadTime() throws {
        let snapshot = try HomarrStatistics.decode(catalog: payload(catalog), snapshot: payload(#"{"values":{},"updatedAt":null,"retryAt":0,"error":false,"stale":true}"#), integrationID: "books")
        XCTAssertNil(snapshot.sampledAt)
        XCTAssertTrue(snapshot.isStale(at: Date()))
    }
    func testAuthenticationAndMalformedPayloadsAreRedacted() {
        let error = Data(#"{"error":{"json":{"message":"SECRET server detail","code":-32003,"data":{"code":"FORBIDDEN","httpStatus":403}}}}"#.utf8)
        XCTAssertThrowsError(try HomarrStatistics.decode(catalog: error, snapshot: payload("{}"), integrationID: "x")) { XCTAssertEqual($0 as? HomarrStatisticsError, .authentication) }
        XCTAssertThrowsError(try HomarrStatistics.decode(catalog: Data("[]".utf8), snapshot: payload("{}"), integrationID: "x")) { XCTAssertEqual($0 as? HomarrStatisticsError, .unsupportedPayload) }
    }
}
