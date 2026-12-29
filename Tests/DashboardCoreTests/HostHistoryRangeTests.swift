import XCTest
import Foundation
@testable import DashboardCore

private final class RangeStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: @Sendable (URLRequest) -> (Int, String) = { _ in (200, "") }
    static func set(_ body: @escaping @Sendable (URLRequest) -> (Int, String)) { lock.withLock { handler = body } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (status, body) = Self.lock.withLock { Self.handler }(request)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [URLRequest] = []
    private var date = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { date } }
    var all: [URLRequest] { lock.withLock { requests } }
    func add(_ request: URLRequest) { lock.withLock { requests.append(request) } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date += seconds } }
}
private actor GatedArchive: HostHistoryArchive {
    private var waiting: [HostHistoryRange: CheckedContinuation<Void, Never>] = [:]
    private var failing = false
    private var lateFailures: Set<HostHistoryRange> = []
    func failLate(_ range: HostHistoryRange) { lateFailures.insert(range) }
    func fail(_ value: Bool) { failing = value }
    func isWaiting(for range: HostHistoryRange) -> Bool { waiting[range] != nil }
    func answer(_ range: HostHistoryRange) { waiting.removeValue(forKey: range)?.resume() }
    func history(of hostID: String, range: HostHistoryRange) async throws -> [MetricPoint] {
        if failing { throw DashboardError.http(500) }
        await withCheckedContinuation { waiting[range] = $0 }
        if lateFailures.contains(range) { throw DashboardError.http(500) }
        return [MetricPoint(date: Date(timeIntervalSince1970: 0), cpu: range.span, memory: nil)]
    }
}
final class HostHistoryRangeTests: XCTestCase {
    private func client(_ recorder: Recorder, status: Int = 200) async throws -> BeszelClient {
        RangeStub.set { request in
            if request.url!.path.hasSuffix("auth-with-password") { return (200, #"{"token":"range-token"}"#) }
            if request.url!.path.contains("systems") { return (200, #"{"totalPages":1,"items":[{"id":"host1","name":"Host","status":"up"}]}"#) }
            recorder.add(request)
            return (status, #"{"totalPages":1,"items":[{"created":"2027-01-15 08:00:00.000Z","stats":{"cpu":91}},{"created":"2027-01-15 07:40:00.000Z","stats":{"cpu":12}}]}"#)
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RangeStub.self]
        let client = BeszelClient(session: URLSession(configuration: configuration), server: try ServerAddress("https://metrics.example.invalid"), now: { recorder.now })
        try await client.signIn(email: "fixture", password: "fixture")
        return client
    }
    private func value(_ name: String, of request: URLRequest) -> String? {
        URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == name }?.value
    }
    func testEachRangeAsksForItsOwnRecordsWithinItsSpan() async throws {
        let starts: [(HostHistoryRange, String, String)] = [
            (.minute, "1m", "2027-01-15 07:59:00.000Z"),
            (.hour, "1m", "2027-01-15 07:00:00.000Z"), (.halfDay, "10m", "2027-01-14 20:00:00.000Z"), (.day, "20m", "2027-01-14 08:00:00.000Z"),
            (.week, "120m", "2027-01-08 08:00:00.000Z"), (.month, "480m", "2026-12-16 08:00:00.000Z")]
        XCTAssertEqual(starts.map(\.0), HostHistoryRange.allCases)
        for (range, type, start) in starts {
            let recorder = Recorder(), client = try await client(recorder)
            let points = try await client.history(of: "host1", range: range)
            XCTAssertEqual(points.map(\.cpu), [12, 91], "Samples must be oldest first")
            XCTAssertEqual(recorder.all.count, 2)
            let request = try XCTUnwrap(recorder.all.first { $0.url!.path.contains("system_stats") })
            let containerRequest = try XCTUnwrap(recorder.all.first { $0.url!.path.contains("container_stats") })
            for request in [request, containerRequest] {
                XCTAssertEqual(value("filter", of: request), "system = 'host1' && type = '\(type)' && created > '\(start)'")
                XCTAssertEqual(value("sort", of: request), "-created")
                XCTAssertEqual(value("perPage", of: request), "100")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "range-token")
            }
            XCTAssertLessThanOrEqual(range.span / range.sampleInterval, 100, "One page must cover \(range)")
        }
    }
    func testMinuteRangeIsUnaveragedAndRequestsRecentOneMinuteRecords() {
        XCTAssertEqual(HostHistoryRange.allCases, [.minute, .hour, .halfDay, .day, .week, .month])
        XCTAssertEqual(HostHistoryRange.minute.recordType, "1m")
        XCTAssertEqual(HostHistoryRange.minute.sampleInterval, 60)
        XCTAssertEqual(HostHistoryRange.minute.span, 60)
        XCTAssertFalse(HostHistoryRange.minute.isAveraged)
        XCTAssertFalse(HostHistoryRange.hour.isAveraged)
        for range in HostHistoryRange.allCases where range != .minute && range != .hour {
            XCTAssertTrue(range.isAveraged, range.rawValue)
        }
    }
    func testContainerStatsFailureLeavesSystemHistoryWithoutInventedContainers() async throws {
        let record = Recorder()
        RangeStub.set { request in
            if request.url!.path.hasSuffix("auth-with-password") { return (200, #"{"token":"range-token"}"#) }
            if request.url!.path.contains("container_stats") {
                record.add(request)
                return (500, "{}")
            }
            return (200, #"{"totalPages":1,"items":[{"created":"2027-01-15 08:00:00.000Z","stats":{"cpu":42}}]}"#)
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RangeStub.self]
        let client = BeszelClient(session: URLSession(configuration: configuration), server: try ServerAddress("https://metrics.example.invalid"))
        try await client.signIn(email: "fixture", password: "fixture")
        let points = try await client.history(of: "host1", range: .hour)
        XCTAssertEqual(points.map(\.cpu), [42])
        XCTAssertEqual(points.first?.metrics?.containers.isEmpty, true)
        XCTAssertEqual(record.all.count, 1)
    }
    func testContainerStatsAttachOnlyWithinFiveSecondsOfTheSystemSample() async throws {
        RangeStub.set { request in
            if request.url!.path.hasSuffix("auth-with-password") { return (200, #"{"token":"range-token"}"#) }
            if request.url!.path.contains("container_stats") {
                return (200, #"{"totalPages":1,"items":[{"created":"2027-01-15 08:00:03.000Z","stats":[{"n":"web","c":5}]}]}"#)
            }
            return (200, #"{"totalPages":1,"items":[{"created":"2027-01-15 08:00:00.000Z","stats":{"cpu":91}},{"created":"2027-01-15 07:40:00.000Z","stats":{"cpu":12}}]}"#)
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RangeStub.self]
        let client = BeszelClient(session: URLSession(configuration: configuration), server: try ServerAddress("https://metrics.example.invalid"))
        try await client.signIn(email: "fixture", password: "fixture")
        let points = try await client.history(of: "host1", range: .hour)
        XCTAssertEqual(points.map(\.cpu), [12, 91])
        XCTAssertTrue(points[0].metrics?.containers.isEmpty ?? false)
        XCTAssertEqual(points[1].metrics?.containers.map(\.name), ["web"])
        XCTAssertEqual(points[1].metrics?.containers.first?.cpuPercent, 5)
    }
    func testResultIsKeptForOneSampleInterval() async throws {
        let recorder = Recorder(), client = try await client(recorder)
        _ = try await client.history(of: "host1", range: .day)
        recorder.advance(1_199)
        _ = try await client.history(of: "host1", range: .day)
        XCTAssertEqual(recorder.all.count, 2)
        recorder.advance(1)
        _ = try await client.history(of: "host1", range: .day)
        XCTAssertEqual(recorder.all.count, 4)
        _ = try await client.history(of: "host2", range: .day)
        XCTAssertEqual(recorder.all.count, 6, "One computer's samples must never answer for another")
        XCTAssertTrue(recorder.all.suffix(2).allSatisfy { value("filter", of: $0)?.contains("system = 'host2'") == true })
        _ = try await client.history(of: "host1", range: .week)
        XCTAssertEqual(recorder.all.count, 8)
    }
    func testEmptyRangeIsBelievedOnlyWhileTheSessionIsValid() async throws {
        let recorder = Recorder(), client = try await client(recorder)
        for (status, expected) in [(401, DashboardError.authentication), (200, nil)] {
            RangeStub.set { request in
                let path = request.url!.path
                if path.hasSuffix("auth-with-password") { return (200, #"{"token":"range-token"}"#) }
                if path.hasSuffix("auth-refresh") { return (status, #"{"token":"renewed"}"#) }
                return (200, #"{"totalPages":0,"items":[]}"#)
            }
            try await client.signIn(email: "fixture", password: "fixture")
            do {
                let points = try await client.history(of: "host1", range: .day)
                XCTAssertTrue(points.isEmpty); XCTAssertNil(expected, "An expired session must not look like an empty chart")
            } catch { XCTAssertEqual(error as? DashboardError, expected) }
        }
    }
    func testFailureIsNotKeptAndUnsafeIdentifierSendsNothing() async throws {
        let recorder = Recorder(), client = try await client(recorder, status: 500)
        for _ in 1...2 {
            do { _ = try await client.history(of: "host1", range: .day); XCTFail("Expected failure") }
            catch { XCTAssertEqual(error as? DashboardError, .http(500)) }
        }
        XCTAssertEqual(recorder.all.count, 2)
        for identifier in ["host' || true", ""] {
            do { _ = try await client.history(of: identifier, range: .day); XCTFail("Expected rejection") }
            catch { XCTAssertEqual(error as? DashboardError, .invalidResponse) }
        }
        XCTAssertEqual(recorder.all.count, 2)
    }
    func testPollingReadsOnlyOneMinuteRecordsAndOffersTheArchive() async throws {
        let recorder = Recorder(), client = try await client(recorder)
        let hosts = try await client.fetch()
        XCTAssertNotNil(hosts.first?.archive)
        XCTAssertEqual(recorder.all.map { value("filter", of: $0) }, ["system = 'host1' && type = '1m'", "system = 'host1' && type = '1m'"])
        XCTAssertEqual(Set(recorder.all.map { $0.url!.path.contains("container_stats") ? "container_stats" : "system_stats" }), ["system_stats", "container_stats"])
    }
    func testMissingLongSampleSplitsTheLineAndJitterDoesNot() {
        let samples = [0.0, 1_200, 2_900, 5_400].map { MetricPoint(date: Date(timeIntervalSince1970: $0), cpu: 1, memory: nil) }
        let points = MetricSeries.points(from: samples, interval: HostHistoryRange.day.sampleInterval, value: { $0.cpu })
        XCTAssertEqual(points.map(\.segment), [0, 0, 0, 1])
    }
    func testPeakIsTheFirstHighestSample() {
        let samples = [(0.0, 5.0), (60, 91), (120, 91), (180, 7)].map { MetricPoint(date: Date(timeIntervalSince1970: $0.0), cpu: $0.1, memory: nil) }
        let peak = MetricSeries.peak(of: MetricSeries.oneMinutePoints(from: samples, value: { $0.cpu }))
        XCTAssertEqual(peak?.value, 91)
        XCTAssertEqual(peak?.date, Date(timeIntervalSince1970: 60))
        XCTAssertNil(MetricSeries.peak(of: []))
    }
    func testSampleArchiveFillsEveryRange() async throws {
        let sample = try await FixtureProvider().fetch()[0]
        for range in HostHistoryRange.allCases {
            let points = try await XCTUnwrap(sample.archive).history(of: sample.id, range: range)
            XCTAssertEqual(points.last?.date, sample.sampledAt)
            XCTAssertEqual(Set(MetricSeries.points(from: points, interval: range.sampleInterval, value: { $0.cpu }).map(\.segment)), [0])
        }
    }
    @MainActor func testQuickRangeChangesShowOnlyTheLastChoice() async {
        let archive = GatedArchive(), loader = HostHistoryLoader()
        let day = Task { await loader.load(.day, of: "host1", from: archive) }
        while !(await archive.isWaiting(for: .day)) { await Task.yield() }
        let week = Task { await loader.load(.week, of: "host1", from: archive) }
        while !(await archive.isWaiting(for: .week)) { await Task.yield() }
        await archive.answer(.week); await week.value
        await archive.answer(.day); await day.value
        XCTAssertEqual(loader.shown, .week)
        XCTAssertEqual(loader.samples.first?.cpu, HostHistoryRange.week.span)
        XCTAssertEqual(loader.phase, .ready)
    }
    @MainActor func testLateFailureOfAnEarlierChoiceIsIgnored() async {
        let archive = GatedArchive(), loader = HostHistoryLoader()
        await archive.failLate(.day)
        let day = Task { await loader.load(.day, of: "host1", from: archive) }
        while !(await archive.isWaiting(for: .day)) { await Task.yield() }
        let week = Task { await loader.load(.week, of: "host1", from: archive) }
        while !(await archive.isWaiting(for: .week)) { await Task.yield() }
        await archive.answer(.week); await week.value
        await archive.answer(.day); await day.value
        XCTAssertEqual(loader.phase, .ready)
        XCTAssertEqual(loader.shown, .week)
    }
    @MainActor func testFailureKeepsThePreviousChartAndAnotherComputerDoesNot() async {
        let archive = GatedArchive(), loader = HostHistoryLoader()
        let day = Task { await loader.load(.day, of: "host1", from: archive) }
        while !(await archive.isWaiting(for: .day)) { await Task.yield() }
        await archive.answer(.day); await day.value
        await archive.fail(true)
        await loader.load(.month, of: "host1", from: archive)
        XCTAssertEqual(loader.shown, .day)
        XCTAssertEqual(loader.samples.count, 1)
        XCTAssertEqual(loader.phase, .failed("Hub request failed (HTTP 500)."))
        await loader.load(.month, of: "host2", from: archive)
        XCTAssertTrue(loader.samples.isEmpty, "Another computer must never show the first one's samples")
        await loader.load(.hour, of: "host2", from: archive)
        XCTAssertEqual(loader.phase, .ready)
        XCTAssertEqual(loader.shown, .hour)
    }
    @MainActor func testCancellationResetsLoadingPhaseWithoutError() async {
        let archive = GatedArchive(), loader = HostHistoryLoader()
        let first = Task { await loader.load(.day, of: "host1", from: archive) }
        while !(await archive.isWaiting(for: .day)) { await Task.yield() }
        XCTAssertEqual(loader.phase, .loading)
        first.cancel()
        await archive.answer(.day); await first.value
        XCTAssertEqual(loader.phase, .ready)
        XCTAssertEqual(loader.shown, .hour)
        XCTAssertTrue(loader.samples.isEmpty)

        // Cancelling a superseded load must not clear the newer load's loading phase.
        let superseded = Task { await loader.load(.day, of: "host1", from: archive) }
        while !(await archive.isWaiting(for: .day)) { await Task.yield() }
        let current = Task { await loader.load(.week, of: "host1", from: archive) }
        while !(await archive.isWaiting(for: .week)) { await Task.yield() }
        superseded.cancel()
        await archive.answer(.day); await superseded.value
        XCTAssertEqual(loader.phase, .loading)
        await archive.answer(.week); await current.value
        XCTAssertEqual(loader.phase, .ready)
        XCTAssertEqual(loader.shown, .week)
    }
    func testEveryStatusHasItsOwnWordAndSymbol() {
        XCTAssertEqual(HostState("paused"), .paused)
        XCTAssertEqual(HostState("something new"), .unknown)
        XCTAssertEqual(Set(HostState.allCases.map { $0.title() }).count, HostState.allCases.count)
        XCTAssertEqual(Set(HostState.allCases.map(\.systemImage)).count, HostState.allCases.count)
    }
}
