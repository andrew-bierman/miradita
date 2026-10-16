import XCTest
import Foundation
@testable import DashboardCore

final class MetricSeriesTests: XCTestCase {
    private func sample(_ seconds: Double, _ value: Double?) -> MetricPoint {
        MetricPoint(date: Date(timeIntervalSince1970: seconds), cpu: value, memory: nil)
    }
    func testMissingTimeIntervalBreaksLineAndCollectionJitterDoesNot() {
        let points = MetricSeries.oneMinutePoints(from: [sample(0, 1), sample(60, 2), sample(150, 3), sample(1800, 4)], value: { $0.cpu })
        XCTAssertEqual(points.map(\.segment), [0, 0, 0, 1])
        XCTAssertEqual(points.map(\.value), [1, 2, 3, 4])
    }
    func testNilAndNonfiniteSamplesBreakLineWithoutInventingZeros() {
        let points = MetricSeries.oneMinutePoints(from: [sample(0, 0), sample(60, nil), sample(120, 2), sample(180, .infinity), sample(240, 4)], value: { $0.cpu })
        XCTAssertEqual(points.map(\.segment), [0, 1, 2])
        XCTAssertEqual(points.map(\.value), [0, 2, 4])
    }
    func testUnorderedInputIsChronologicalAndEmptyStaysEmpty() {
        let points = MetricSeries.oneMinutePoints(from: [sample(60, 2), sample(0, 1)], value: { $0.cpu })
        XCTAssertEqual(points.map(\.date), [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 60)])
        XCTAssertTrue(MetricSeries.oneMinutePoints(from: [], value: { $0.cpu }).isEmpty)
    }
}
