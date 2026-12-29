import XCTest
import Foundation
@testable import DashboardCore

final class ModelsEdgeCaseTests: XCTestCase {
    private func utcDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int, millisecond: Int = 0) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        let wholeSeconds = try XCTUnwrap(calendar.date(from: components))
        return wholeSeconds.addingTimeInterval(Double(millisecond) / 1_000)
    }

    func testPBDateParseAcceptsSpaceAndTSeparatorsWithAndWithoutFractionalSeconds() throws {
        let expectedPlain = try utcDate(2026, 10, 15, 12, 34, 56)
        let expectedFractional = try utcDate(2026, 10, 15, 12, 34, 56, millisecond: 789)

        let plainInputs = [
            "2026-10-15 12:34:56Z",
            "2026-10-15T12:34:56Z"
        ]
        for input in plainInputs {
            let date = try XCTUnwrap(PBDate.parse(input), "Expected \(input) to parse")
            XCTAssertEqual(date.timeIntervalSince1970, expectedPlain.timeIntervalSince1970, accuracy: 0.0005, input)
        }

        let fractionalInputs = [
            "2026-10-15 12:34:56.789Z",
            "2026-10-15T12:34:56.789Z"
        ]
        for input in fractionalInputs {
            let date = try XCTUnwrap(PBDate.parse(input), "Expected \(input) to parse")
            XCTAssertEqual(date.timeIntervalSince1970, expectedFractional.timeIntervalSince1970, accuracy: 0.0005, input)
        }
    }

    func testPBDateParseRejectsMalformedStrings() {
        let malformed = [
            "",
            "bad",
            "2026-10-15",
            "2026-10-15 12:34",
            "2026-13-45 99:99:99Z",
            "not-a-date"
        ]
        for input in malformed {
            XCTAssertNil(PBDate.parse(input), "Expected malformed timestamp \(input) to be rejected")
        }
    }

    func testPBDateStringProducesPocketBaseTextAndRoundTrips() throws {
        let fractional = try utcDate(2026, 10, 15, 12, 34, 56, millisecond: 789)
        let fractionalText = PBDate.string(fractional)
        XCTAssertEqual(fractionalText, "2026-10-15 12:34:56.789Z")
        XCTAssertFalse(fractionalText.contains("T"))

        let wholeSecond = try utcDate(2026, 10, 15, 12, 34, 56)
        let wholeSecondText = PBDate.string(wholeSecond)
        XCTAssertEqual(wholeSecondText, "2026-10-15 12:34:56.000Z")
        XCTAssertFalse(wholeSecondText.contains("T"))

        for (date, text) in [(fractional, fractionalText), (wholeSecond, wholeSecondText)] {
            let parsed = try XCTUnwrap(PBDate.parse(text), "Expected PocketBase text \(text) to round-trip")
            XCTAssertEqual(parsed.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.0005, text)
        }
    }

    private func snapshot(sampledAt: Date?) -> HostSnapshot {
        HostSnapshot(id: "host", name: "Host", status: "up", sampledAt: sampledAt, cpu: 10, memory: 20, disk: 30, bytesPerSecond: nil, history: [])
    }

    func testSnapshotStalenessAtNilExactBoundaryJustOverBoundaryAndFuture() throws {
        let sampledAt = try utcDate(2026, 10, 15, 12, 0, 0)

        XCTAssertTrue(snapshot(sampledAt: nil).isStale(at: sampledAt), "A host with no sample time is stale")
        XCTAssertFalse(snapshot(sampledAt: sampledAt).isStale(at: sampledAt.addingTimeInterval(180)), "Exactly 180 seconds is still fresh")
        XCTAssertTrue(snapshot(sampledAt: sampledAt).isStale(at: sampledAt.addingTimeInterval(180.001)), "180 seconds plus 1 ms is stale")
        XCTAssertFalse(snapshot(sampledAt: sampledAt).isStale(at: sampledAt.addingTimeInterval(-1)), "A future timestamp is not stale")
    }

    func testHostStateUnknownCaseHandlingTitlesAndSystemImages() throws {
        for state in HostState.allCases {
            XCTAssertEqual(HostState(state.rawValue), state)
        }
        for status in ["UP", "Up", "down?", "", "offline"] {
            XCTAssertEqual(HostState(status), .unknown, "Status \(status) must map to unknown")
        }
        XCTAssertEqual(HostState("up"), .up)
        XCTAssertEqual(HostState("down"), .down)
        XCTAssertEqual(HostState("paused"), .paused)
        XCTAssertEqual(HostState("pending"), .pending)
        XCTAssertEqual(HostState("unknown"), .unknown)

        let expectedImages: [HostState: String] = [
            HostState.up: "checkmark.circle.fill",
            .down: "xmark.octagon.fill",
            .paused: "pause.circle.fill",
            .pending: "clock.fill",
            .unknown: "questionmark.circle.fill"
        ]
        for state in HostState.allCases {
            XCTAssertEqual(state.systemImage, expectedImages[state])
            XCTAssertFalse(state.systemImage.isEmpty)
            XCTAssertFalse(state.title(locale: Locale(identifier: "en_US")).isEmpty)
        }

        let titles = HostState.allCases.map { $0.title(locale: Locale(identifier: "en_US")) }
        XCTAssertEqual(Set(titles).count, HostState.allCases.count, "Every state needs a distinct title")
        let images = HostState.allCases.map(\.systemImage)
        XCTAssertEqual(Set(images).count, HostState.allCases.count, "Every state needs a distinct system image")
    }

    func testHostInfoSummaryEmptinessForBatteryWiFiAndOtherFields() {
        XCTAssertTrue(HostInfoSummary().isEmpty)

        var batteryPercentOnly = HostInfoSummary()
        batteryPercentOnly.batteryPercent = 42.5
        XCTAssertFalse(batteryPercentOnly.isEmpty)

        var batteryStateOnly = HostInfoSummary()
        batteryStateOnly.batteryState = .charging
        XCTAssertFalse(batteryStateOnly.isEmpty)

        var wifiOnly = HostInfoSummary()
        wifiOnly.wifi = ["en0": HostWiFiSummary(ssid: "Home", signalDBm: -55)]
        XCTAssertFalse(wifiOnly.isEmpty)

        var wifiWithoutValues = HostInfoSummary()
        wifiWithoutValues.wifi = ["en0": HostWiFiSummary(ssid: nil, signalDBm: nil)]
        XCTAssertFalse(wifiWithoutValues.isEmpty)

        var populated = HostInfoSummary()
        populated.gpuPercent = 12
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.dashboardTemperatureCelsius = 45
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.rootDiskName = "/"
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.extraFilesystemPercent = ["/data": 50]
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.serviceTotal = 10
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.serviceFailed = 1
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.packageUpdatesTotal = 3
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.packageUpdatesSecurity = 1
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.batteryPercent = 90
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.batteryState = .full
        XCTAssertFalse(populated.isEmpty)
        populated = HostInfoSummary(); populated.wifi = ["en0": HostWiFiSummary(ssid: "Office", signalDBm: -60)]
        XCTAssertFalse(populated.isEmpty)
    }

    func testDashboardErrorDescriptionsForEveryCaseAndTransportCategory() throws {
        let cases: [(DashboardError, String)] = [
            (.authentication, "Sign-in required or expired. Connect again with your existing Beszel account."),
            (.unavailable, "Server unreachable. Check your connection; retrying automatically."),
            (.invalidResponse, "The hub returned an unsupported response."),
            (.unsafeURL, "Use an HTTP or HTTPS server root without credentials, paths, queries or fragments."),
            (.http(503), "Hub request failed (HTTP 503).")
        ]
        for (error, expected) in cases {
            XCTAssertEqual(error.errorDescription, expected)
        }

        let transportCategories: [(URLError.Code, String)] = [
            (.appTransportSecurityRequiresSecureConnection, "This device's transport security blocks plain HTTP to that address (Network \(URLError.appTransportSecurityRequiresSecureConnection.rawValue)). Use HTTPS, a .local name or an IP address."),
            (.cannotFindHost, "Could not find that server (Network \(URLError.cannotFindHost.rawValue)). Check the hostname and this device's DNS or Wi-Fi, then retry."),
            (.dnsLookupFailed, "Could not find that server (Network \(URLError.dnsLookupFailed.rawValue)). Check the hostname and this device's DNS or Wi-Fi, then retry."),
            (.cannotConnectToHost, "Could not connect to that server (Network \(URLError.cannotConnectToHost.rawValue)). Check the server address, its port and that this device is on the same network."),
            (.timedOut, "The server did not respond in time (Network \(URLError.timedOut.rawValue)). Check this device's network access and retry."),
            (.secureConnectionFailed, "Could not establish a secure connection (Network \(URLError.secureConnectionFailed.rawValue)). Check the server's HTTPS certificate and this device's date and time."),
            (.serverCertificateHasBadDate, "Could not establish a secure connection (Network \(URLError.serverCertificateHasBadDate.rawValue)). Check the server's HTTPS certificate and this device's date and time."),
            (.serverCertificateUntrusted, "Could not establish a secure connection (Network \(URLError.serverCertificateUntrusted.rawValue)). Check the server's HTTPS certificate and this device's date and time."),
            (.serverCertificateHasUnknownRoot, "Could not establish a secure connection (Network \(URLError.serverCertificateHasUnknownRoot.rawValue)). Check the server's HTTPS certificate and this device's date and time."),
            (.serverCertificateNotYetValid, "Could not establish a secure connection (Network \(URLError.serverCertificateNotYetValid.rawValue)). Check the server's HTTPS certificate and this device's date and time."),
            (.clientCertificateRejected, "Could not establish a secure connection (Network \(URLError.clientCertificateRejected.rawValue)). Check the server's HTTPS certificate and this device's date and time."),
            (.clientCertificateRequired, "Could not establish a secure connection (Network \(URLError.clientCertificateRequired.rawValue)). Check the server's HTTPS certificate and this device's date and time."),
            (.notConnectedToInternet, "Could not reach the server (Network \(URLError.notConnectedToInternet.rawValue)). Check this device's network access and retry.")
        ]
        for (code, expected) in transportCategories {
            XCTAssertEqual(DashboardError.transport(code.rawValue).errorDescription, expected)
        }
    }
}
