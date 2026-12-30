import Foundation
import XCTest
@testable import DashboardCore

final class ProjectionSnapshotsAddressPerfTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testCardFieldSelectionIdentityRelabelAndIndexedProjection() {
        let rows: [Statistic] = [
            .init(id: "cpu", label: "CPU", value: .number(22), unit: "%"),
            .init(id: "mem", label: "Memory", value: .number(64), unit: "%"),
        ]
        let input = WidgetValue.statistics(rows)

        // Identity fast path (no keys, no labels)
        let passthrough = CardFieldSelection(binding: .init(source: "ops")).project(input, locale: Locale(identifier: "en_US"))
        if case .statistics(let out) = passthrough {
            XCTAssertEqual(out.map(\.id), ["cpu", "mem"])
            XCTAssertEqual(out.map(\.label), ["CPU", "Memory"])
        } else {
            XCTFail("Expected statistics")
        }

        // Relabel-only path (nil fieldKeys, non-empty fieldLabels)
        let relabeled = CardFieldSelection(binding: .init(source: "ops", fieldLabels: ["cpu": "Processor"]))
            .project(input, locale: Locale(identifier: "en_US"))
        if case .statistics(let out) = relabeled {
            XCTAssertEqual(out.map(\.label), ["Processor", "Memory"])
        } else {
            XCTFail("Expected statistics")
        }

        // Explicit key subset + missing key fallback
        let subset = CardFieldSelection(binding: .init(source: "ops", fieldKeys: ["mem", "missing"], fieldLabels: ["mem": "RAM"]))
            .project(input, locale: Locale(identifier: "en_US"))
        if case .statistics(let out) = subset {
            XCTAssertEqual(out.map(\.id), ["mem", "missing"])
            XCTAssertEqual(out.map(\.label), ["RAM", "missing"])
            XCTAssertEqual(out[1].value, .missing)
        } else {
            XCTFail("Expected statistics")
        }
    }

    func testOperationalSnapshotsRootIndexAndCanonicalDecimalPrecisionGuard() {
        let source = OperationalSource(
            id: "ops",
            title: "Ops",
            presentation: .statistics,
            endpoint: URL(string: "https://status.example.com/ops")!,
            fields: [
                .init(key: "exactInt", label: "Exact", kind: .number, unit: ""),
                .init(key: "exactDec", label: "Decimal", kind: .number, unit: ""),
                .init(key: "tooPrecise", label: "BigInt", kind: .number, unit: ""),
                .init(key: "dup", label: "Dup", kind: .number, unit: ""),
            ],
            freshness: .init()
        )
        let json = """
        {
          "state": "Fresh",
          "age": "12s",
          "exactInt": 42000,
          "exactDec": 12.5,
          "tooPrecise": 9007199254740993,
          "dup": 1,
          "dup": 2
        }
        """
        let snap = OperationalSnapshots.decode(Data(json.utf8), source: source, now: now)
        XCTAssertNil(snap.issue)
        XCTAssertEqual(snap.sampledAt, now.addingTimeInterval(-12))
        if case .statistics(let stats) = snap.value {
            XCTAssertEqual(stats[0].value, .number(42_000))
            XCTAssertEqual(stats[1].value, .number(12.5))
            XCTAssertEqual(stats[2].value, .missing)
            XCTAssertEqual(stats[3].value, .missing)
        } else {
            XCTFail("Expected statistics payload")
        }
        XCTAssertNotNil(snap.fieldNotices["tooPrecise"])
        XCTAssertNotNil(snap.fieldNotices["dup"])
    }

    func testServerAddressSingleParseAndIPv4OctetValidation() throws {
        XCTAssertEqual(try ServerAddress("  HTTPS://Example.COM:443/  ").url.absoluteString, "https://example.com")
        XCTAssertEqual(try ServerAddress("http://192.168.1.50:80/").url.absoluteString, "http://192.168.1.50")

        XCTAssertEqual(try ServerAddress(privateNetwork: "http://10.0.0.1:8090").url.absoluteString, "http://10.0.0.1:8090")
        XCTAssertEqual(try ServerAddress(privateNetwork: "http://172.16.0.5").url.absoluteString, "http://172.16.0.5")
        XCTAssertEqual(try ServerAddress(privateNetwork: "http://100.64.12.3").url.absoluteString, "http://100.64.12.3")
        XCTAssertEqual(try ServerAddress(privateNetwork: "http://127.0.0.1:8080").url.absoluteString, "http://127.0.0.1:8080")

        XCTAssertThrowsError(try ServerAddress(privateNetwork: "http://192.168.01.1"))
        XCTAssertThrowsError(try ServerAddress(privateNetwork: "http://172.32.0.1"))
        XCTAssertThrowsError(try ServerAddress(privateNetwork: "http://8.8.8.8"))
        XCTAssertThrowsError(try ServerAddress(privateNetwork: "http://10.0.0.256"))
        XCTAssertThrowsError(try ServerAddress(privateNetwork: "https://10.0.0.1"))
    }
}
