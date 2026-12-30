import XCTest
import Foundation
@testable import DashboardCore

private final class HomeAssistantStubProtocol: URLProtocol, @unchecked Sendable {
    static let state = HomeAssistantStubState()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let (status, headers, data) = try Self.state.respond(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class HomeAssistantStubState: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((URLRequest) throws -> (Int, [String: String], Data))?

    func set(_ handler: @escaping (URLRequest) throws -> (Int, [String: String], Data)) {
        lock.lock()
        defer { lock.unlock() }
        self.handler = handler
    }

    func respond(_ request: URLRequest) throws -> (Int, [String: String], Data) {
        lock.lock()
        defer { lock.unlock() }
        return try handler!(request)
    }
}

final class HomeAssistantAdapterTests: XCTestCase {
    private let referenceNow = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeClient(
        origin: String = "https://ha.example.invalid",
        token: String = "secret-ha-token-123",
        maxBytes: Int = HomeAssistantClient.defaultMaximumResponseBytes
    ) throws -> HomeAssistantClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HomeAssistantStubProtocol.self]
        return try HomeAssistantClient(
            server: ServerAddress(origin),
            bearerToken: token,
            session: URLSession(configuration: config),
            maximumResponseBytes: maxBytes
        )
    }

    // MARK: - Auth, Origin, and Transport Boundaries

    func testClientRedactsBearerTokenAndRejectsBlankOrHeaderInjectingTokens() throws {
        let client = try makeClient(token: "super-secret-llat")
        XCTAssertFalse(client.description.contains("super-secret-llat"))
        XCTAssertFalse(client.debugDescription.contains("super-secret-llat"))
        XCTAssertTrue(client.description.contains("<redacted>"))

        XCTAssertThrowsError(try makeClient(token: "   ")) { error in
            XCTAssertEqual(error as? HomeAssistantError, HomeAssistantError.invalidToken)
        }
        XCTAssertThrowsError(try makeClient(token: "abc\r\nX-Evil: 1")) { error in
            XCTAssertEqual(error as? HomeAssistantError, HomeAssistantError.invalidToken)
        }
        XCTAssertThrowsError(try ServerAddress("https://ha.example.invalid/api/states"))
    }

    func testFetchStatesSendsOriginScopedReadOnlyBearerGETAndFiltersAllowlist() async throws {
        let client = try makeClient(token: "llat-token-xyz")
        let payload = #"""
        [
          {
            "entity_id": "sensor.rack_temp",
            "state": "24.5",
            "attributes": {"friendly_name": "Rack Temperature", "unit_of_measurement": "°C"},
            "last_changed": "2023-11-14T22:12:00Z",
            "last_updated": "2023-11-14T22:13:00Z"
          },
          {
            "entity_id": "automation.nightly_backup",
            "state": "on",
            "attributes": {"friendly_name": "Nightly Backup"},
            "last_updated": "2023-11-14T22:13:00Z"
          }
        ]
        """#

        HomeAssistantStubProtocol.state.set { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.absoluteString, "https://ha.example.invalid/api/states")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer llat-token-xyz")
            return (200, ["Content-Type": "application/json"], Data(payload.utf8))
        }

        let filtered = try await client.fetchStates(entityAllowlist: ["sensor.rack_temp"])
        XCTAssertEqual(filtered.count, 1)
        XCTAssertEqual(filtered.first?.entityID, "sensor.rack_temp")
        XCTAssertEqual(filtered.first?.friendlyName, "Rack Temperature")
        XCTAssertEqual(filtered.first?.unitOfMeasurement, "°C")
    }

    func testClientRejectsPathTraversalRedirectsUnauthorizedAndOversizedPayloads() async throws {
        let client = try makeClient(maxBytes: 256)

        do {
            _ = try await client.fetchEntity(id: "../services/light/turn_off")
            XCTFail("Expected invalidEntityID error")
        } catch let error as HomeAssistantError {
            XCTAssertEqual(error, HomeAssistantError.invalidEntityID("../services/light/turn_off"))
        }

        HomeAssistantStubProtocol.state.set { _ in
            (302, ["Location": "https://evil.example.invalid/steal"], Data())
        }
        do {
            _ = try await client.fetchStates()
            XCTFail("Expected redirectRejected error")
        } catch let error as HomeAssistantError {
            XCTAssertEqual(error, HomeAssistantError.redirectRejected)
        }

        HomeAssistantStubProtocol.state.set { _ in
            (401, [:], Data())
        }
        do {
            _ = try await client.fetchStates()
            XCTFail("Expected unauthorized error")
        } catch let error as HomeAssistantError {
            XCTAssertEqual(error, HomeAssistantError.unauthorized)
        }

        let oversized = Data(repeating: UInt8(ascii: " "), count: 512)
        HomeAssistantStubProtocol.state.set { _ in
            (200, ["Content-Length": "512"], oversized)
        }
        do {
            _ = try await client.fetchStates()
            XCTFail("Expected payloadTooLarge error")
        } catch let error as HomeAssistantError {
            XCTAssertEqual(error, HomeAssistantError.payloadTooLarge(limitBytes: 256))
        }
    }

    // MARK: - Projection Semantics & Bounds

    func testProjectionPreservesUnavailableUnknownZeroAndOffDistinctionsAndFreshness() {
        let fresh = referenceNow.addingTimeInterval(-60)
        let stale = referenceNow.addingTimeInterval(-900)

        let entities: [HomeAssistantEntityState] = [
            HomeAssistantEntityState(
                entityID: "sensor.solar_watts",
                state: "0",
                attributes: ["friendly_name": .string("Solar Power"), "unit_of_measurement": .string("W")],
                lastUpdated: fresh
            ),
            HomeAssistantEntityState(
                entityID: "sensor.attic_temp",
                state: "unavailable",
                attributes: ["friendly_name": .string("Attic Temp"), "unit_of_measurement": .string("°C")],
                lastUpdated: stale
            ),
            HomeAssistantEntityState(
                entityID: "sensor.ups_load",
                state: "unknown",
                attributes: ["friendly_name": .string("UPS Load"), "unit_of_measurement": .string("%")],
                lastUpdated: nil
            ),
            HomeAssistantEntityState(
                entityID: "binary_sensor.server_door",
                state: "off",
                attributes: ["friendly_name": .string("Rack Door"), "device_class": .string("door")],
                lastUpdated: fresh
            ),
            HomeAssistantEntityState(
                entityID: "climate.office",
                state: "heat",
                attributes: [
                    "friendly_name": .string("Office HVAC"),
                    "current_temperature": .number(21.5),
                    "temperature": .number(22.0),
                    "hvac_action": .string("heating"),
                    "unit_of_measurement": .string("°C"),
                ],
                lastUpdated: fresh
            ),
            HomeAssistantEntityState(
                entityID: "switch.nas_outlet",
                state: "on",
                attributes: ["friendly_name": .string("NAS Outlet")],
                lastUpdated: fresh
            ),
            HomeAssistantEntityState(
                entityID: "light.desk_lamp",
                state: "on",
                attributes: ["friendly_name": .string("Desk Lamp"), "brightness": .number(128)],
                lastUpdated: fresh
            ),
            HomeAssistantEntityState(
                entityID: "script.reboot_router",
                state: "off",
                lastUpdated: fresh
            ),
        ]

        let projection = HomeAssistantProjection.project(entities: entities, now: referenceNow)
        XCTAssertEqual(projection.cards.count, 7)
        XCTAssertEqual(projection.unsupportedEntityCount, 1)
        XCTAssertEqual(projection.unavailableCardCount, 1)
        XCTAssertEqual(projection.unknownCardCount, 1)
        XCTAssertEqual(projection.staleCardCount, 2)

        let byID = Dictionary(uniqueKeysWithValues: projection.cards.map { ($0.entityID, $0) })
        XCTAssertEqual(byID["sensor.solar_watts"]?.value, HomeAssistantProjectedValue.numeric(0, unit: "W"))
        XCTAssertEqual(byID["sensor.solar_watts"]?.isStale, false)

        XCTAssertEqual(byID["sensor.attic_temp"]?.value, HomeAssistantProjectedValue.unavailable)
        XCTAssertEqual(byID["sensor.attic_temp"]?.availability, HomeAssistantEntityAvailability.unavailable)
        XCTAssertEqual(byID["sensor.attic_temp"]?.isStale, true)

        XCTAssertEqual(byID["sensor.ups_load"]?.value, HomeAssistantProjectedValue.unknown)
        XCTAssertEqual(byID["sensor.ups_load"]?.availability, HomeAssistantEntityAvailability.unknown)
        XCTAssertEqual(byID["sensor.ups_load"]?.isStale, true)

        XCTAssertEqual(byID["binary_sensor.server_door"]?.value, HomeAssistantProjectedValue.boolean(false, label: "Closed"))
        XCTAssertEqual(byID["climate.office"]?.value, HomeAssistantProjectedValue.numeric(21.5, unit: "°C"))
        XCTAssertEqual(byID["climate.office"]?.family, HomeAssistantCardFamily.gauge)
        XCTAssertTrue(byID["climate.office"]?.secondaryDetails.contains("Target: 22 °C") == true)
        XCTAssertEqual(byID["switch.nas_outlet"]?.value, HomeAssistantProjectedValue.boolean(true, label: "On"))
        XCTAssertEqual(byID["light.desk_lamp"]?.secondaryDetails, ["Brightness: 50%"])
    }

    func testProjectionEnforces32CardCapAndAllowlistOrderAndByteBudget() {
        let fresh = referenceNow.addingTimeInterval(-10)
        let many = (0..<40).map { index in
            HomeAssistantEntityState(
                entityID: String(format: "sensor.metric_%02d", index),
                state: "\(index)",
                attributes: ["friendly_name": .string("Metric \(index)")],
                lastUpdated: fresh
            )
        }

        let capped = HomeAssistantProjection.project(entities: many, now: referenceNow)
        XCTAssertEqual(capped.cards.count, 32)
        XCTAssertEqual(capped.omittedSupportedCount, 8)
        XCTAssertLessThanOrEqual(capped.encodedBytes, HomeAssistantProjectionOptions.hardMaximumBudgetBytes)
        XCTAssertFalse(capped.truncatedByByteBudget)

        let allowlisted = HomeAssistantProjection.project(
            entities: many,
            now: referenceNow,
            options: HomeAssistantProjectionOptions(entityAllowlist: ["sensor.metric_39", "sensor.metric_02"])
        )
        XCTAssertEqual(allowlisted.cards.map(\.entityID), ["sensor.metric_39", "sensor.metric_02"])

        let tightBudget = HomeAssistantProjection.project(
            entities: many,
            now: referenceNow,
            options: HomeAssistantProjectionOptions(maximumBudgetBytes: 1_024)
        )
        XCTAssertTrue(tightBudget.truncatedByByteBudget)
        XCTAssertLessThanOrEqual(tightBudget.encodedBytes, 1_024)
        XCTAssertGreaterThan(tightBudget.omittedSupportedCount, 8)
    }
}
