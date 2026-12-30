import Foundation
import XCTest
@testable import DashboardCore

final class SourceDocumentAndSyncPerfTests: XCTestCase {
    func testSourceDocumentFastPathStringsEscapesAndCredentialRedaction() throws {
        let json = """
        {
          "plain": "hello world",
          "empty": "",
          "escaped": "line1\\nline2\\t\\"quoted\\"\\\\slash\\u0041\\uD83D\\uDE80",
          "count": 42.5,
          "active": true,
          "disabled": false,
          "nothing": null,
          "API_KEY": "should-redact",
          "user-password": "secret-value",
          "session_token": "tok-123",
          "displayName": "Home Lab",
          "nested": [{"label": "ok", "accessToken": "hidden"}]
        }
        """
        var bomData = Data([0xEF, 0xBB, 0xBF])
        bomData.append(Data(json.utf8))

        let doc = SourceDocument(data: bomData)
        XCTAssertNil(doc.unavailableReason)
        XCTAssertFalse(doc.hasDuplicateObjectKeys)

        guard case .object(let fields) = doc.root else {
            return XCTFail("Expected root object")
        }
        let byName = Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0.value) })
        XCTAssertEqual(byName["plain"], .string("hello world"))
        XCTAssertEqual(byName["empty"], .string(""))
        XCTAssertEqual(byName["escaped"], .string("line1\nline2\t\"quoted\"\\slashA🚀"))
        XCTAssertEqual(byName["count"], .number("42.5"))
        XCTAssertEqual(byName["active"], .boolean(true))
        XCTAssertEqual(byName["disabled"], .boolean(false))
        XCTAssertEqual(byName["nothing"], .null)
        XCTAssertEqual(byName["API_KEY"], .redacted)
        XCTAssertEqual(byName["user-password"], .redacted)
        XCTAssertEqual(byName["session_token"], .redacted)
        XCTAssertEqual(byName["displayName"], .string("Home Lab"))

        if case .array(let items) = byName["nested"], case .object(let nestedFields) = items.first {
            let nestedMap = Dictionary(uniqueKeysWithValues: nestedFields.map { ($0.name, $0.value) })
            XCTAssertEqual(nestedMap["label"], .string("ok"))
            XCTAssertEqual(nestedMap["accessToken"], .redacted)
        } else {
            XCTFail("Expected nested array object")
        }
    }

    func testSourceDocumentDetectsDuplicateKeysAndNonASCIICredentialCheck() {
        let duplicate = SourceDocument(data: Data("{\"a\":1,\"a\":2}".utf8))
        XCTAssertTrue(duplicate.hasDuplicateObjectKeys)
        XCTAssertTrue(SourceDocument.isCredentialKey("my_secret"))
        XCTAssertTrue(SourceDocument.isCredentialKey("café_token"))
        XCTAssertFalse(SourceDocument.isCredentialKey("café_label"))
    }

    func testICloudSyncHistorySinglePassBudgetTrimmingRoundTrips() throws {
        let backing = InMemoryKeyValueHistoryStore()
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)

        func makeEnvelope(rev: Int) -> ICloudSyncEnvelope {
            var config = DashboardConfiguration.standard
            config.title = "Layout Revision \(rev) " + String(repeating: "x", count: 40)
            return ICloudSyncEnvelope(
                revision: rev,
                updatedAt: baseDate.addingTimeInterval(Double(rev * 60)),
                deviceName: "Mac-\(rev)",
                dashboard: config,
                deployment: .empty
            )
        }

        let probeStore = ICloudSyncHistoryStore(store: InMemoryKeyValueHistoryStore(), maxHistoryCount: 10, byteBudget: 200_000)
        _ = try probeStore.push(makeEnvelope(rev: 1))
        let oneEnvelopeBytes = probeStore.estimatedByteUsage()

        // Allow current + at most 2 history snapshots, forcing single-pass trimming when pushing 5 revisions.
        let tightBudget = max(1_024, oneEnvelopeBytes * 3 + 128)
        let store = ICloudSyncHistoryStore(store: backing, maxHistoryCount: 10, byteBudget: tightBudget)

        for rev in 1...5 {
            _ = try store.push(makeEnvelope(rev: rev))
        }

        let active = try store.loadCurrent()
        let history = try store.loadHistory()
        XCTAssertEqual(active?.revision, 5)
        XCTAssertFalse(history.isEmpty)
        XCTAssertLessThan(history.count, 4)
        XCTAssertLessThanOrEqual(store.estimatedByteUsage(), tightBudget)
        XCTAssertEqual(history.first?.revision, 4)

        // Verify persistHistoryLocked via trimHistory drops oldest snapshots cleanly while preserving valid JSON.
        try store.trimHistory(reservedBytes: tightBudget - 256)
        let trimmed = try store.loadHistory()
        XCTAssertLessThanOrEqual(trimmed.count, history.count)
    }

    func testConfigurationAndOwnershipSingleEncodeRoundTrip() throws {
        var config = DashboardConfiguration.standard
        config.title = "Lab Overview"
        let encodedConfig = try config.encoded()
        let decodedConfig = try DashboardConfiguration.decode(encodedConfig)
        XCTAssertEqual(decodedConfig, config)

        let ownership = DashboardLayoutOwnership()
        let encodedOwnership = try ownership.encoded()
        let decodedOwnership = try DashboardLayoutOwnership.decode(encodedOwnership)
        XCTAssertEqual(decodedOwnership, ownership)
    }
}
