import XCTest
@testable import DashboardCore

private actor DomainResponseProvider: OperationalProviding {
    var data = Data(#"{"state":"Fresh","age":"0s","pending":7}"#.utf8)
    func use(_ text: String) { data = Data(text.utf8) }
    func fetch(source: OperationalSource, now: Date) async throws -> WidgetSnapshot {
        OperationalSnapshots.decode(data, source: source, now: now)
    }
}

final class OperationalDomainFailureTests: XCTestCase {
    @MainActor func testSuccessDomainFailureMalformedAndRecoveryKeepDistinctDocuments() async throws {
        let provider = DomainResponseProvider()
        let store = OperationalStore(provider: provider)
        let source = OperationalSource.sampleStats
        await store.refresh(sources: [source])
        let good = try XCTUnwrap(store.snapshots[source.id])
        await provider.use(#"{"state":"Credential required","reason":"synthetic denial","pending":null}"#)
        await store.refresh(sources: [source])
        let failure = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertEqual(failure.issue, .authentication)
        XCTAssertEqual(failure.sampledAt, good.sampledAt)
        XCTAssertEqual(failure.sourceDocument, good.sourceDocument)
        XCTAssertNotNil(failure.failedResponse?.document)
        XCTAssertNotEqual(failure.failedResponse?.document, good.sourceDocument)
        await provider.use("invalid-json")
        await store.refresh(sources: [source])
        let malformed = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertEqual(malformed.sourceDocument, good.sourceDocument)
        XCTAssertNotNil(malformed.failedResponse?.document?.unavailableReason)
        await provider.use(#"{"state":"Fresh","age":"0s","pending":8}"#)
        await store.refresh(sources: [source])
        let recovered = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertNil(recovered.issue)
        XCTAssertNil(recovered.failedResponse)
        XCTAssertNotEqual(recovered.sourceDocument, good.sourceDocument)
    }

    @MainActor func testDomainFailureDoesNotAppendOldSeriesMeasurement() async throws {
        let provider = DomainResponseProvider()
        let store = OperationalStore(provider: provider)
        var source = OperationalSource.sampleStats
        source.presentation = .timeSeries
        await store.refresh(sources: [source])
        let before = try XCTUnwrap(store.snapshots[source.id])
        await provider.use(#"{"state":"Credential required","pending":null}"#)
        await store.refresh(sources: [source])
        let after = try XCTUnwrap(store.snapshots[source.id])
        guard case .timeSeries(let old) = before.value, case .timeSeries(let current) = after.value else {
            return XCTFail("Expected series")
        }
        XCTAssertEqual(current.map { $0.points.count }, old.map { $0.points.count })
        XCTAssertEqual(after.issue, .authentication)
        XCTAssertEqual(after.sampledAt, before.sampledAt)
        XCTAssertEqual(after.sourceDocument, before.sourceDocument)
        XCTAssertNotNil(after.failedResponse)
    }

    @MainActor func testEditedSourceNeverBorrowsOldSampleAndRemovalClearsIt() async throws {
        let provider = DomainResponseProvider()
        let store = OperationalStore(provider: provider)
        var source = OperationalSource.sampleStats
        await store.refresh(sources: [source])
        await provider.use("invalid-json")
        source.endpoint = URL(string: "https://other.example.invalid/status")!
        await store.refresh(sources: [source])
        let changed = try XCTUnwrap(store.snapshots[source.id])
        XCTAssertNil(changed.failedResponse, "No successful sample exists for this source configuration")
        XCTAssertNil(changed.sampledAt)
        XCTAssertNotNil(changed.sourceDocument?.unavailableReason)
        await store.refresh(sources: [])
        XCTAssertTrue(store.snapshots.isEmpty)
    }
}
