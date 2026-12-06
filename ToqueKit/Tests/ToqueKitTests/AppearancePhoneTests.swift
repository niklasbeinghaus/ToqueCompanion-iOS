import XCTest
import Synchronization
@testable import ToqueKit

/// POST /api/robot/appearance, POST and DELETE /api/phones/me (COMPANION.md §3).
final class AppearancePhoneTests: XCTestCase {
    let token = "t0k3n"
    let robotId = "a1b2c3d4e5f6"
    let host = "192.168.0.12"

    func client() -> ToqueClient {
        ToqueClient(config: ToqueConfig(host: host, port: 8088, token: token, phoneId: "ph_1", robotId: robotId),
                    session: StubURLProtocol.session())
    }

    func install(_ route: @escaping @Sendable (URLRequest) -> (status: Int, body: Data)) {
        let robotId = robotId, token = token, host = host
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/prove" {
                let nonce = (try? JSONSerialization.jsonObject(with: bodyData(request) ?? Data()) as? [String: String])?["nonce"] ?? ""
                let proof = Proof.compute(token: token, nonce: nonce, robotId: robotId, localAddress: host)
                return (200, Data(#"{"proof":"\#(proof)"}"#.utf8))
            }
            return route(request)
        }
    }

    func received(_ path: String) throws -> URLRequest {
        try XCTUnwrap(StubURLProtocol.recorded().last { $0.url?.path == path })
    }

    func assertBearer(_ request: URLRequest, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(token)", file: file, line: line)
    }

    func jsonBody(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData(request) ?? Data()) as? [String: Any])
    }

    func assertThrows(_ expected: ToqueError, file: StaticString = #filePath, line: UInt = #line,
                      _ operation: () async throws -> Void) async {
        do {
            try await operation()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as ToqueError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("expected ToqueError, got \(error)", file: file, line: line)
        }
    }

    // MARK: - setAppearance

    func testSetAppearanceAccentOnlyPostsExactBody() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":21}"#.utf8)) }
        let reply = try await client().setAppearance(accent: "#4FC3F7")
        XCTAssertEqual(reply.revision, 21)
        XCTAssertTrue(reply.ok)
        let request = try received("/api/robot/appearance")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
        assertBearer(request)
        XCTAssertEqual(try jsonBody(request) as NSDictionary, ["accent": "#4FC3F7"] as NSDictionary)
    }

    func testSetAppearanceThemeOnlyPostsExactBody() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":22}"#.utf8)) }
        _ = try await client().setAppearance(theme: "light")
        let request = try received("/api/robot/appearance")
        XCTAssertEqual(try jsonBody(request) as NSDictionary, ["theme": "light"] as NSDictionary)
    }

    func testSetAppearanceBothPostsExactBody() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":23}"#.utf8)) }
        _ = try await client().setAppearance(accent: "#ff8a3d", theme: "dark")
        let request = try received("/api/robot/appearance")
        XCTAssertEqual(try jsonBody(request) as NSDictionary,
                       ["accent": "#ff8a3d", "theme": "dark"] as NSDictionary)
    }

    func testSetAppearanceBusyIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"busy","message":"Un programme est en cours sur le robot : changez l'apparence une fois qu'il est fini"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "busy",
                                 message: "Un programme est en cours sur le robot : changez l'apparence une fois qu'il est fini")) {
            _ = try await self.client().setAppearance(accent: "#4FC3F7")
        }
    }

    func testSetAppearanceBadRequestIs400() async throws {
        install { _ in (400, Data(#"{"error":{"code":"bad_request","message":"Couleur inconnue"}}"#.utf8)) }
        await assertThrows(.http(status: 400, code: "bad_request", message: "Couleur inconnue")) {
            _ = try await self.client().setAppearance(accent: "#1A237E")
        }
    }

    func testSetAppearanceUnsupportedIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"unsupported","message":"Le robot ne change pas son apparence depuis le téléphone"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "unsupported",
                                 message: "Le robot ne change pas son apparence depuis le téléphone")) {
            _ = try await self.client().setAppearance(theme: "dark")
        }
    }

    // MARK: - renamePhone

    func testRenamePhonePostsExactBodyAndDecodesPhone() async throws {
        install { _ in (200, Data(#"{"id":"1eeddd36","number":1,"name":"Cuisine de Léa","pairedAt":1795340083523,"lastSeenAt":1795340090000,"method":"code","label":"Cuisine de Léa","defaultName":"Téléphone 1"}"#.utf8)) }
        let phone = try await client().renamePhone("Cuisine de Léa")
        XCTAssertEqual(phone.id, "1eeddd36")
        XCTAssertEqual(phone.number, 1)
        XCTAssertEqual(phone.name, "Cuisine de Léa")
        XCTAssertEqual(phone.pairedAt, 1795340083523)
        XCTAssertEqual(phone.lastSeenAt, 1795340090000)
        XCTAssertEqual(phone.method, "code")
        XCTAssertEqual(phone.label, "Cuisine de Léa")
        XCTAssertEqual(phone.defaultName, "Téléphone 1")
        XCTAssertFalse(phone.readOnly)
        let request = try received("/api/phones/me")
        XCTAssertEqual(request.httpMethod, "POST")
        assertBearer(request)
        XCTAssertEqual(try jsonBody(request) as NSDictionary, ["name": "Cuisine de Léa"] as NSDictionary)
    }

    func testRenamePhoneEmptyNameSendsEmptyString() async throws {
        install { _ in (200, Data(#"{"id":"1eeddd36","number":1,"name":"Téléphone 1","pairedAt":1,"lastSeenAt":2,"method":"qr"}"#.utf8)) }
        let phone = try await client().renamePhone("")
        XCTAssertEqual(phone.name, "Téléphone 1")
        XCTAssertEqual(phone.label, "")
        let request = try received("/api/phones/me")
        XCTAssertEqual(try jsonBody(request) as NSDictionary, ["name": ""] as NSDictionary)
    }

    func testRenamePhoneLenientWithMissingOptionalFields() async throws {
        install { _ in (200, Data(#"{"id":"ab12","name":"Téléphone 2"}"#.utf8)) }
        let phone = try await client().renamePhone("x")
        XCTAssertEqual(phone.id, "ab12")
        XCTAssertEqual(phone.number, 0)
        XCTAssertEqual(phone.label, "")
    }

    func testRenamePhoneOlderRobotIs405() async throws {
        install { _ in (405, Data(#"{"error":{"code":"method_not_allowed","message":""}}"#.utf8)) }
        await assertThrows(.http(status: 405, code: "method_not_allowed", message: "")) {
            _ = try await self.client().renamePhone("x")
        }
    }

    func testRenamePhoneReadOnlyIsNotRefused() async throws {
        // Renaming stays allowed to a read-only phone (the robot does not answer 403 here).
        install { _ in (200, Data(#"{"id":"ab12","name":"Lecture","readOnly":true}"#.utf8)) }
        let phone = try await client().renamePhone("Lecture")
        XCTAssertTrue(phone.readOnly)
    }

    // MARK: - forgetThisPhone

    func testForgetThisPhoneIsDeleteWithoutBody() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":40}"#.utf8)) }
        let reply = try await client().forgetThisPhone()
        XCTAssertEqual(reply.revision, 40)
        XCTAssertTrue(reply.ok)
        let request = try received("/api/phones/me")
        XCTAssertEqual(request.httpMethod, "DELETE")
        assertBearer(request)
        XCTAssertNil(request.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertEqual(bodyData(request) ?? Data(), Data())
    }

    func testForgetThisPhoneUnauthorizedAfterRemoval() async throws {
        install { _ in (401, Data(#"{"error":{"code":"unauthorized","message":"Ce téléphone n'est pas appairé avec le robot"}}"#.utf8)) }
        do {
            _ = try await client().forgetThisPhone()
            XCTFail("expected 401")
        } catch let error as ToqueError {
            XCTAssertTrue(error.isUnauthorized)
        }
    }

    func testSetAppearanceReadOnlyIs403() async throws {
        // A read-only phone may rename or forget itself, but every other POST is refused (COMPANION.md, read-only).
        install { _ in (403, Data(#"{"error":{"code":"read_only","message":"Ce téléphone est en lecture seule : les commandes se font sur le robot"}}"#.utf8)) }
        await assertThrows(.http(status: 403, code: "read_only",
                                 message: "Ce téléphone est en lecture seule : les commandes se font sur le robot")) {
            _ = try await self.client().setAppearance(theme: "light")
        }
    }
}
