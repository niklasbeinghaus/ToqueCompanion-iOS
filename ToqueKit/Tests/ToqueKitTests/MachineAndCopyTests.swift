import XCTest
@testable import ToqueKit

/// POST /api/machine/tare, /clear, /adjust and /api/recipes/{id}/copy (COMPANION.md §6 and §3) against a stub robot.
final class MachineAndCopyTests: XCTestCase {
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

    func jsonBody(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData(request) ?? Data()) as? [String: Any])
    }

    func assertBearer(_ request: URLRequest, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(token)", file: file, line: line)
    }

    func assertThrows(_ expected: ToqueError, file: StaticString = #filePath, line: UInt = #line,
                      _ operation: () async throws -> Void) async {
        do {
            try await operation()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as ToqueError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("unexpected \(error)", file: file, line: line)
        }
    }

    // MARK: - tare / clear

    func testTareIsPostWithEmptyBodyAndBearer() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":21}"#.utf8)) }
        let reply = try await client().tare()
        XCTAssertEqual(reply.revision, 21)
        let request = try received("/api/machine/tare")
        XCTAssertEqual(request.httpMethod, "POST")
        assertBearer(request)
        XCTAssertEqual(bodyData(request) ?? Data(), Data())
    }

    func testTareLinkRefusalIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"link","message":"Liaison avec la base non prête"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "link", message: "Liaison avec la base non prête")) {
            _ = try await self.client().tare()
        }
    }

    func testClearIsPostWithEmptyBodyAndBearer() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":30}"#.utf8)) }
        let reply = try await client().clear()
        XCTAssertEqual(reply.ok, true)
        XCTAssertEqual(reply.revision, 30)
        let request = try received("/api/machine/clear")
        XCTAssertEqual(request.httpMethod, "POST")
        assertBearer(request)
        XCTAssertEqual(bodyData(request) ?? Data(), Data())
    }

    func testClearWithNoEndedJobIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"nothing_ended","message":"Aucun programme terminé à fermer"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "nothing_ended", message: "Aucun programme terminé à fermer")) {
            _ = try await self.client().clear()
        }
    }

    // MARK: - adjust

    func testAdjustBodyMirrorsKotlinAndOmitsNilFields() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":40}"#.utf8)) }
        let reply = try await client().adjust(AdjustRequest(speed: 3, tempC: 90, addMs: 60_000, reverse: true))
        XCTAssertEqual(reply.revision, 40)
        let request = try received("/api/machine/adjust")
        XCTAssertEqual(request.httpMethod, "POST")
        assertBearer(request)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
        // Kotlin AdjustRequest.toMap sends only the non-null fields.
        XCTAssertEqual(try jsonBody(request) as NSDictionary,
                       ["speed": 3, "tempC": 90, "addMs": 60_000, "reverse": true] as NSDictionary)
    }

    func testAdjustSingleFieldBodyIsExact() throws {
        let data = try JSONEncoder().encode(AdjustRequest(totalMs: 540_000))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"totalMs":540000}"#)
    }

    func testAdjustReverseFalseIsSent() throws {
        let data = try JSONEncoder().encode(AdjustRequest(reverse: false))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"reverse":false}"#)
    }

    func testAdjustRefusalIsTyped() async throws {
        install { _ in (409, Data(#"{"error":{"code":"hot_blend","message":"Contenu chaud : vitesse 4 interdite"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "hot_blend", message: "Contenu chaud : vitesse 4 interdite")) {
            _ = try await self.client().adjust(AdjustRequest(speed: 4))
        }
    }

    func testAdjustBadBodyIs400() async throws {
        install { _ in (400, Data(#"{"error":{"code":"bad_request","message":"Invalid adjust body"}}"#.utf8)) }
        await assertThrows(.http(status: 400, code: "bad_request", message: "Invalid adjust body")) {
            _ = try await self.client().adjust(AdjustRequest(speed: 11))
        }
    }

    // MARK: - copy

    static let copyReply = #"""
    {"id":"perso-soupe-de-legumes-lx3k2a","version":"9f2c41d07a5be318","title":"Soupe de légumes","servings":4,"totalMinutes":40,
     "difficulty":1,"ingredients":[{"title":"","items":["2 carottes","500 g eau"]},{"title":"Pour servir","items":["10 cl crème"]}],
     "steps":[{"index":0,"text":"Couper les légumes.","grams":0,"machine":null,"needsReview":false},
      {"index":1,"text":"Cuire.","grams":0,"machine":{"program":"manuel","seconds":1200,"speed":1,"tempC":100,"reverse":false,
       "accessory":"BLADE","pulses":0,"summary":"20 min · 100 °C · vitesse 1"},"needsReview":true}],
     "limits":{"minServings":1,"maxServings":20,"maxTotalMinutes":600,"maxGrams":5000,"maxTitle":200,"maxLine":300,
      "maxStepText":1500,"maxIngredients":100,"maxSteps":60,"maxBodyBytes":196608},
     "settings":{"kinds":[]}}
    """#

    func testCopyRecipeIsPostAndGoldenDecode() async throws {
        install { _ in (200, Data(Self.copyReply.utf8)) }
        let copy = try await client().copyRecipe("lidl-soupe")
        let request = try received("/api/recipes/lidl-soupe/copy")
        XCTAssertEqual(request.httpMethod, "POST")
        assertBearer(request)
        XCTAssertEqual(bodyData(request) ?? Data(), Data())

        XCTAssertEqual(copy.id, "perso-soupe-de-legumes-lx3k2a")
        XCTAssertEqual(copy.version, "9f2c41d07a5be318")
        XCTAssertEqual(copy.title, "Soupe de légumes")
        XCTAssertEqual(copy.servings, 4)
        XCTAssertEqual(copy.totalMinutes, 40)
        XCTAssertEqual(copy.difficulty, 1)
        XCTAssertEqual(copy.ingredients.map(\.title), ["", "Pour servir"])
        XCTAssertEqual(copy.ingredients.map(\.items), [["2 carottes", "500 g eau"], ["10 cl crème"]])
        XCTAssertEqual(copy.steps.count, 2)
        XCTAssertEqual(copy.steps[0].index, 0)
        XCTAssertNil(copy.steps[0].machine)
        XCTAssertEqual(copy.steps[1].index, 1)
        XCTAssertEqual(copy.steps[1].machine?.program, "manuel")
        XCTAssertEqual(copy.steps[1].machine?.seconds, 1200)
        XCTAssertEqual(copy.steps[1].machine?.summary, "20 min · 100 °C · vitesse 1")
        XCTAssertTrue(copy.steps[1].needsReview)
        XCTAssertEqual(copy.limits.maxSteps, 60)
        XCTAssertEqual(copy.limits.maxBodyBytes, 196_608)
    }

    func testCopyRecipeIsLenient() async throws {
        // Missing fields, wrong types and a null list take defaults; a malformed step is dropped, not fatal.
        install { _ in (200, Data(#"{"id":"perso-x","title":42,"ingredients":null,"steps":[{"text":"ok"},"junk"],"limits":{"maxSteps":0}}"#.utf8)) }
        let copy = try await client().copyRecipe("lidl-x")
        XCTAssertEqual(copy.id, "perso-x")
        XCTAssertEqual(copy.title, "")
        XCTAssertEqual(copy.difficulty, 1)
        XCTAssertEqual(copy.ingredients, [])
        XCTAssertEqual(copy.steps.map(\.text), ["ok"])
        XCTAssertEqual(copy.limits.maxSteps, 60)
    }

    func testCopyAlreadyUserIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"already_user","message":"Déjà une recette perso"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "already_user", message: "Déjà une recette perso")) {
            _ = try await self.client().copyRecipe("perso-x")
        }
    }

    func testCopyUnknownRecipeIs404() async throws {
        install { _ in (404, Data(#"{"error":{"code":"not_found","message":"Recette introuvable"}}"#.utf8)) }
        await assertThrows(.http(status: 404, code: "not_found", message: "Recette introuvable")) {
            _ = try await self.client().copyRecipe("nope")
        }
    }
}
