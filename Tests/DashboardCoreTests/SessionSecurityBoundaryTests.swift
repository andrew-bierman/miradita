import Foundation
import XCTest
@testable import DashboardCore

final class SessionSecurityBoundaryTests: XCTestCase {
    func testAuthorizationReferenceRejectsEmbeddedCredentialsAndEnforcesOriginIsolation() throws {
        XCTAssertThrowsError(try SourceAuthorizationReference(
            origin: URL(string: "https://user:secret@example.invalid")!,
            method: .bearer
        )) { error in
            XCTAssertEqual(error as? SourceAuthorizationError, .invalidOrigin)
        }

        let ref = try SourceAuthorizationReference(
            origin: URL(string: "https://alpha.example.invalid:443/ignored/path")!,
            method: .bearer
        )
        XCTAssertEqual(ref.origin.absoluteString, "https://alpha.example.invalid")
        XCTAssertNoThrow(try ref.validate(endpoint: URL(string: "https://alpha.example.invalid/api/services")!))

        for mismatched in [
            "https://beta.example.invalid/api/services",
            "http://alpha.example.invalid/api/services",
            "https://alpha.example.invalid:8443/api/services",
        ] {
            XCTAssertThrowsError(try ref.validate(endpoint: URL(string: mismatched)!)) { error in
                XCTAssertEqual(error as? SourceAuthorizationError, .originMismatch)
            }
        }
    }

    func testDeploymentPersistenceAndBoardRedactionNeverExposeSecrets() throws {
        let authRef = try SourceAuthorizationReference(
            origin: URL(string: "https://ops.example.invalid")!,
            method: .bearer
        )
        let source = OperationalSource(
            id: "ops-status",
            title: "Ops Status",
            presentation: .statistics,
            endpoint: URL(string: "https://ops.example.invalid/api/status")!,
            fields: [.init(key: "pending", label: "Pending", kind: .count)],
            authorization: authRef
        )
        let deployment = try DeploymentConfiguration(sources: [source]).validated()
        let encoded = String(decoding: try deployment.encoded(), as: UTF8.self)
        XCTAssertFalse(encoded.contains("secret"))
        XCTAssertTrue(encoded.contains(authRef.id.uuidString))

        let rawBoard = Data(#"{"token":"super-secret-token","href":"https://user:pass@ops.example.invalid/path?api_key=leak","safe":"ok"}"#.utf8)
        let redacted = SourceDocument(data: rawBoard).redactedForBoardInspection()
        XCTAssertEqual(try SourceFieldPath(components: [.key("token")]).resolve(in: redacted), .unavailable(.redacted))
        XCTAssertEqual(try SourceFieldPath(components: [.key("href")]).resolve(in: redacted), .unavailable(.redacted))
        XCTAssertEqual(try SourceFieldPath(components: [.key("safe")]).resolve(in: redacted), .value(.string("ok")))
    }
}
