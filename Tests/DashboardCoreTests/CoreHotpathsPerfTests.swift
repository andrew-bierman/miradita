import Foundation
import XCTest
@testable import DashboardCore

final class CoreHotpathsPerfTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testAttentionDeduplicatesHostsSkipsExpiredAlertsAndOrdersTiesDeterministically() {
        let primary = HostSnapshot(
            id: "h1", name: "Primary", status: "up", sampledAt: now.addingTimeInterval(-10),
            cpu: 12, memory: 20, disk: 30, bytesPerSecond: 0, history: []
        )
        let duplicate = HostSnapshot(
            id: "h1", name: "Duplicate", status: "up", sampledAt: now.addingTimeInterval(-10),
            cpu: 99, memory: 99, disk: 99, bytesPerSecond: 0, history: []
        )
        let paused = HostSnapshot(
            id: "h2", name: "Paused", status: "paused", sampledAt: now.addingTimeInterval(-10),
            cpu: 0, memory: 0, disk: 0, bytesPerSecond: 0, history: []
        )

        let alerts = [
            HubAlert(id: "z-active", hostID: "missing-a", name: "CPU", value: 91, startedAt: now.addingTimeInterval(-60), isActive: true),
            HubAlert(id: "a-active", hostID: "missing-b", name: "Memory", value: 95, startedAt: now.addingTimeInterval(-60), isActive: true),
            HubAlert(id: "paused-active", hostID: "h2", name: "CPU", value: 99, startedAt: now.addingTimeInterval(-30), isActive: true),
            HubAlert(id: "old-ended", hostID: "h1", name: "Disk", value: 88, startedAt: now.addingTimeInterval(-900_000), endedAt: now.addingTimeInterval(-700_000), isActive: false),
            HubAlert(id: "recent-b", hostID: "h1", name: "Disk", value: 85, startedAt: now.addingTimeInterval(-500), endedAt: now.addingTimeInterval(-100), isActive: false),
            HubAlert(id: "recent-a", hostID: "h1", name: "CPU", value: 84, startedAt: now.addingTimeInterval(-500), endedAt: now.addingTimeInterval(-100), isActive: false),
        ]

        let staleHealth = AttentionSource(
            id: "svc",
            title: "Services",
            snapshot: WidgetSnapshot(
                config: .init(id: "svc", title: "Services", family: .health, source: "ops", staleAfter: 60),
                value: .health([
                    HealthItem(id: "db", title: "DB", detail: "Slow", state: .warning),
                    HealthItem(id: "api", title: "API", detail: "Down", state: .critical),
                ]),
                sampledAt: now.addingTimeInterval(-120)
            )
        )

        let report = Attention.evaluate(
            .init(hosts: [primary, duplicate, paused], alerts: alerts, sources: [staleHealth]),
            now: now
        )

        XCTAssertTrue(report.hasAlertHistory)
        XCTAssertEqual(report.active.map(\.id), ["source-svc-api", "alert-a-active", "alert-z-active", "source-svc-db"])
        XCTAssertEqual(report.active.first?.severity, .critical)
        XCTAssertTrue(report.active.first?.isLastKnown ?? false)
        XCTAssertEqual(report.recent.map(\.id), ["alert-recent-a", "alert-recent-b"])
        XCTAssertEqual(report.recent.first?.title, "Primary")
        XCTAssertEqual(report.gaps.map(\.cause), [.old])
    }

    func testBeszelMetricsFastPathDictionariesTrimsAndSorting() throws {
        let json = """
        {
          "cpu": 25.0,
          "mp": 40.0,
          "t": {"pkg": 51.5, "nvme": 39.0},
          "efs": {
            "nvme": {"d": 1000, "du": 420, "rb": 1200, "wb": 800}
          },
          "g": {
            "0": {"n": "RTX", "u": 15, "mu": 1024, "mt": 8192, "p": 45, "e": {"3d": 15, "bad": -2}}
          },
          "ni": {
            "eth0": [100, 200, 300, 400],
            "invalid": [1, 2]
          },
          "z": {
            "tank": {"n": "  Main Pool  ", "h": "ONLINE", "d": 4000, "du": 1200},
            "blank": {"n": "   ", "h": "  "}
          },
          "f": {"cpu": 1200, "broken": -5},
          "wf": {"wlan0": -55},
          "bats": {"bat0": 88, "over": 105}
        }
        """
        let decoded = try JSONDecoder().decode(BeszelStats.self, from: Data(json.utf8))
        let metrics = decoded.metrics
        XCTAssertEqual(metrics.temperaturesCelsius, ["pkg": 51.5, "nvme": 39.0])
        XCTAssertEqual(metrics.filesystems.map(\.id), ["nvme"])
        XCTAssertEqual(metrics.gpus.first?.engines, ["3d": 15])
        XCTAssertEqual(metrics.networkInterfaces.map(\.id), ["eth0"])
        XCTAssertEqual(metrics.zfsPools.map(\.id), ["blank", "tank"])
        XCTAssertEqual(metrics.zfsPools[0].name, "blank")
        XCTAssertNil(metrics.zfsPools[0].health)
        XCTAssertEqual(metrics.zfsPools[1].name, "Main Pool")
        XCTAssertEqual(metrics.zfsPools[1].health, "ONLINE")
        XCTAssertEqual(metrics.fanRPM, ["cpu": 1200])
        XCTAssertEqual(metrics.wifiSignalDBm, ["wlan0": -55])
        XCTAssertEqual(metrics.batteriesPercent, ["bat0": 88])

        let containers = try JSONDecoder().decode(
            [BeszelContainerStats].self,
            from: Data("""
            [
              {"n": "redis", "c": 1.2, "m": 64},
              {"n": "  ", "c": 0.5, "m": 12},
              {"n": "  api  ", "c": 3.4, "m": 128}
            ]
            """.utf8)
        )
        let sorted = containerMetrics(from: containers)
        XCTAssertEqual(sorted.map(\.name), ["api", "redis"])
    }

    func testObservedTimeSeriesPrunesPrefixCapsAtSixtyAndPreservesGapSegments() {
        let source = OperationalSource(
            id: "ops",
            title: "Ops",
            presentation: .timeSeries,
            endpoint: URL(string: "https://status.example.com/ops")!,
            fields: [
                .init(key: "rps", label: "RPS", kind: .number, unit: "/s"),
                .init(key: "lat", label: "Latency", kind: .number, unit: "ms"),
            ],
            staleAfter: 180,
            freshness: .init()
        )
        var series = ObservedTimeSeries(source: source)
        let config = WidgetConfig(id: "ops", title: "Ops", family: .timeSeries, source: "ops", staleAfter: 180)

        var latestSnapshot: WidgetSnapshot?
        for i in 0..<65 {
            let t = now.addingTimeInterval(Double(i * 10))
            let input = WidgetSnapshot(
                config: config,
                value: .timeSeries([
                    .init(id: "rps", title: "RPS", unit: "/s", points: [.init(date: t, value: Double(i))]),
                    .init(id: "lat", title: "Latency", unit: "ms", points: [.init(date: t, value: Double(i) * 2)]),
                ]),
                sampledAt: t
            )
            latestSnapshot = series.ingest(input, now: t)
        }

        if case .timeSeries(let items)? = latestSnapshot?.value {
            XCTAssertEqual(items.count, 2)
            XCTAssertEqual(items[0].points.count, 60)
            XCTAssertEqual(items[0].points.first?.value, 5)
            XCTAssertEqual(items[0].points.last?.value, 64)
            XCTAssertEqual(items[0].points.last?.segment, 0)
        } else {
            XCTFail("Expected timeSeries snapshot")
        }

        let afterGap = now.addingTimeInterval(64 * 10 + 120)
        let gapSnapshot = series.ingest(
            WidgetSnapshot(
                config: config,
                value: .timeSeries([
                    .init(id: "rps", title: "RPS", unit: "/s", points: [.init(date: afterGap, value: 99)])
                ]),
                sampledAt: afterGap
            ),
            now: afterGap
        )
        if case .timeSeries(let items) = gapSnapshot.value {
            XCTAssertEqual(items[0].points.last?.segment, 1)
        } else {
            XCTFail("Expected timeSeries snapshot after gap")
        }
    }

    func testSourceFieldCatalogAndPathResolutionHandlesDuplicatesAndDisplayPath() throws {
        let json = """
        {
          "stats": { "cpu": 42, "dup": 1, "dup": 2 },
          "items": [{ "name": "ok" }]
        }
        """
        let doc = SourceDocument(data: Data(json.utf8))
        let cpuPath = try SourceFieldPath(components: [.key("stats"), .key("cpu")])
        XCTAssertEqual(cpuPath.displayPath, "$[\"stats\"][\"cpu\"]")
        XCTAssertEqual(cpuPath.resolve(in: doc), .value(.number("42")))

        let dupPath = try SourceFieldPath(components: [.key("stats"), .key("dup")])
        XCTAssertEqual(dupPath.resolve(in: doc), .unavailable(.ambiguous))

        let indexedPath = try SourceFieldPath(components: [.key("items"), .index(0), .key("name")])
        XCTAssertEqual(indexedPath.displayPath, "$[\"items\"][0][\"name\"]")
        XCTAssertEqual(indexedPath.resolve(in: doc), .value(.string("ok")))

        let catalog = SourceFieldCatalog(document: doc, units: [cpuPath: "%"])
        let statsChildren = catalog.root?.children.first(where: { $0.name == "stats" })?.children ?? []
        let cpuDesc = statsChildren.first(where: { $0.name == "cpu" })
        XCTAssertEqual(cpuDesc?.unit, "%")
        XCTAssertEqual(cpuDesc?.availability, .available)
        let dupDescs = statsChildren.filter { $0.name == "dup" }
        XCTAssertEqual(dupDescs.count, 2)
        XCTAssertTrue(dupDescs.allSatisfy { $0.availability == .ambiguous && $0.path == nil })
    }

    func testHomarrBoardImporterOrdersBySectionOffsetAndRejectsDuplicates() throws {
        let json = """
        {
          "name": "Lab",
          "layouts": [
            {"id": "mobile", "role": "mobile", "columnCount": 4},
            {"id": "base", "role": "base", "columnCount": 9}
          ],
          "items": [
            {
              "id": "b",
              "kind": "stats",
              "layouts": [{"layoutId": "base", "sectionId": "s1", "xOffset": 2, "yOffset": 0}],
              "options": {"entries": [
                {"id": "e1", "integrationId": "prom", "metric": "cpu", "label": "CPU", "hidden": false, "compact": true},
                {"id": "e2", "integrationId": "prom", "metric": "mem", "label": "", "hidden": true, "compact": false}
              ]}
            },
            {
              "id": "a",
              "kind": "clock",
              "layouts": [{"layoutId": "base", "sectionId": "s1", "xOffset": 0, "yOffset": 0}]
            }
          ]
        }
        """
        let config = try HomarrBoardImporter.decode(Data(json.utf8))
        XCTAssertEqual(config.columns, 3)
        XCTAssertEqual(config.cards.map(\.id), ["a", "b:e1"])
        XCTAssertEqual(config.cards[1].binding.fieldLabels, ["cpu": "CPU"])

        let dupLayout = json.replacingOccurrences(of: "\"id\": \"mobile\"", with: "\"id\": \"base\"")
        XCTAssertThrowsError(try HomarrBoardImporter.decode(Data(dupLayout.utf8)))
    }
}
