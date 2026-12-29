import Foundation
import XCTest
@testable import DashboardCore

final class MetricSeriesTests: XCTestCase {
    func testSummaryComputesSinglePassStatsAndEarliestPeak() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let points = [
            MetricSeriesPoint(id: 0, date: base, value: 10, segment: 0),
            MetricSeriesPoint(id: 1, date: base.addingTimeInterval(60), value: 85, segment: 0),
            MetricSeriesPoint(id: 2, date: base.addingTimeInterval(120), value: 85, segment: 0),
            MetricSeriesPoint(id: 3, date: base.addingTimeInterval(180), value: 20, segment: 0)
        ]

        let summary = MetricSeries.summary(of: points)
        XCTAssertEqual(summary?.minimum, 10)
        XCTAssertEqual(summary?.maximum, 85)
        XCTAssertEqual(summary?.average, 50)
        XCTAssertEqual(summary?.peak, points[1])
        XCTAssertEqual(summary?.latest, points[3])
        XCTAssertEqual(summary?.count, 4)
        XCTAssertEqual(MetricSeries.peak(of: points), points[1])
        XCTAssertNil(MetricSeries.summary(of: []))
    }

    func testNearestBinarySearchHandlesBoundsMidpointsAndMaxDistance() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let points = [0, 60, 120, 240].enumerated().map { idx, offset in
            MetricSeriesPoint(id: idx, date: base.addingTimeInterval(TimeInterval(offset)), value: Double(offset), segment: 0)
        }

        XCTAssertNil(MetricSeries.nearest(to: base, in: []))
        XCTAssertEqual(MetricSeries.nearest(to: base.addingTimeInterval(-30), in: points), points[0])
        XCTAssertEqual(MetricSeries.nearest(to: base.addingTimeInterval(300), in: points), points[3])
        XCTAssertEqual(MetricSeries.nearest(to: base.addingTimeInterval(60), in: points), points[1])
        // Midpoint tie (90s between 60s and 120s) prefers earlier point
        XCTAssertEqual(MetricSeries.nearest(to: base.addingTimeInterval(90), in: points), points[1])
        XCTAssertEqual(MetricSeries.nearest(to: base.addingTimeInterval(91), in: points), points[2])
        XCTAssertEqual(MetricSeries.nearest(to: base.addingTimeInterval(175), in: points), points[2])
        XCTAssertEqual(MetricSeries.nearest(to: base.addingTimeInterval(185), in: points), points[3])
        // Respects maximumDistance
        XCTAssertNil(MetricSeries.nearest(to: base.addingTimeInterval(180), in: points, maximumDistance: 30))
        XCTAssertEqual(MetricSeries.nearest(to: base.addingTimeInterval(180), in: points, maximumDistance: 60), points[2])
    }

    func testPointsHandlesBothSortedFastPathAndUnsortedInput() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let sortedSamples = [
            MetricPoint(date: base, cpu: 12, memory: nil),
            MetricPoint(date: base.addingTimeInterval(60), cpu: 24, memory: nil),
            MetricPoint(date: base.addingTimeInterval(240), cpu: 48, memory: nil)
        ]
        let unsortedSamples = [sortedSamples[2], sortedSamples[0], sortedSamples[1]]

        let fromSorted = MetricSeries.oneMinutePoints(from: sortedSamples, value: \.cpu)
        let fromUnsorted = MetricSeries.oneMinutePoints(from: unsortedSamples, value: \.cpu)

        XCTAssertEqual(fromSorted, fromUnsorted)
        XCTAssertEqual(fromSorted.map(\.value), [12, 24, 48])
        XCTAssertEqual(fromSorted.map(\.segment), [0, 0, 1])
        XCTAssertTrue(MetricSeries.oneMinutePoints(from: [], value: \.cpu).isEmpty)
    }
}
