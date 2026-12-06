import XCTest
import Synchronization
@testable import ToqueKit

/// The recipe routes of COMPANION.md §3 against a stub robot: exact request lines, bearer, bounded image read,
/// lenient decoding of the documented examples, and the typed errors.
final class RecipesTests: XCTestCase {
    let token = "t0k3n"
    let robotId = "a1b2c3d4e5f6"
    let host = "192.168.0.12"

    func client() -> ToqueClient {
        ToqueClient(config: ToqueConfig(host: host, port: 8088, token: token, phoneId: "ph_1", robotId: robotId),
                    session: StubURLProtocol.session())
    }

    /// Stub robot: proves correctly for `/api/prove`, answers `route` for everything else.
    func install(contentType: String = "application/json", _ route: @escaping @Sendable (URLRequest) -> (status: Int, body: Data)) {
        let robotId = robotId, token = token, host = host
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/prove" {
                let nonce = (try? JSONSerialization.jsonObject(with: bodyData(request) ?? Data()) as? [String: String])?["nonce"] ?? ""
                let proof = Proof.compute(token: token, nonce: nonce, robotId: robotId, localAddress: host)
                return (200, Data(#"{"proof":"\#(proof)"}"#.utf8))
            }
            return route(request)
        }
        StubURLProtocol.store.withLock { $0.contentType = contentType }
    }

    /// The request the stub received for `path` (the last one, the proof excluded).
    func received(_ path: String) throws -> URLRequest {
        try XCTUnwrap(StubURLProtocol.recorded().last { $0.url?.path == path })
    }

    /// The raw request target, as sent: path and query with their percent-encoding.
    func target(_ request: URLRequest) -> String {
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        return components.percentEncodedPath + (components.percentEncodedQuery.map { "?" + $0 } ?? "")
    }

    func assertBearer(_ request: URLRequest, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer \(token)", file: file, line: line)
    }

    /// The body as a JSON object, with its exact keys (a strict contract: no other field).
    func jsonBody(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData(request) ?? Data()) as? [String: Any])
    }

    // MARK: - Request lines

    func testRecipesQueryEncodesEachParameterStrictly() async throws {
        install { _ in (200, Data(#"{"total":0,"offset":20,"items":[]}"#.utf8)) }
        _ = try await client().recipes(RecipeQuery(text: "crème+fraîche & œufs", filter: .favorites, offset: 20, limit: 48))
        let request = try received("/api/recipes")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.httpBody)
        assertBearer(request)
        XCTAssertEqual(target(request),
                       "/api/recipes?q=cr%C3%A8me%2Bfra%C3%AEche%20%26%20%C5%93ufs&filter=favorites&offset=20&limit=48")
    }

    func testRecipesOmitsEmptyParameters() async throws {
        install { _ in (200, Data(#"{"total":0,"offset":0,"items":[]}"#.utf8)) }
        _ = try await client().recipes(RecipeQuery(text: "", filter: nil, category: "", offset: nil, limit: nil))
        XCTAssertEqual(target(try received("/api/recipes")), "/api/recipes")
    }

    func testRecipesCategoryFilterSendsCategory() async throws {
        install { _ in (200, Data(#"{"total":0,"offset":0,"items":[]}"#.utf8)) }
        _ = try await client().recipes(RecipeQuery(filter: .category, category: "Soupes"))
        XCTAssertEqual(target(try received("/api/recipes")), "/api/recipes?filter=category&category=Soupes")
    }

    func testRecipeDetailPathIsOneEncodedSegment() async throws {
        install { _ in (200, Data(#"{"id":"perso-a/b"}"#.utf8)) }
        _ = try await client().recipe("perso-a/b")
        let request = try XCTUnwrap(StubURLProtocol.recorded().last { $0.url?.absoluteString.contains("/api/recipes/perso-a") == true })
        XCTAssertEqual(target(request), "/api/recipes/perso-a%2Fb")
        XCTAssertEqual(request.httpMethod, "GET")
        assertBearer(request)
    }

    func testRecipeBaseParameter() async throws {
        install { _ in (200, Data(#"{"id":"x"}"#.utf8)) }
        _ = try await client().recipe("perso-x", base: true)
        XCTAssertEqual(target(try received("/api/recipes/perso-x")), "/api/recipes/perso-x?base=1")
    }

    func testSetServingsPostsExactBody() async throws {
        install { _ in (200, Data(#"{"id":"perso-x","servings":6}"#.utf8)) }
        let detail = try await client().setServings("perso-x", 6)
        XCTAssertEqual(detail.id, "perso-x")
        let request = try received("/api/recipes/perso-x/servings")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
        assertBearer(request)
        XCTAssertEqual(try jsonBody(request) as NSDictionary, ["servings": 6] as NSDictionary)
    }

    func testSetFavoritePostsExactBody() async throws {
        install { _ in (200, Data(#"{"id":"perso-x","favorite":false}"#.utf8)) }
        let reply = try await client().setFavorite("perso-x", false)
        XCTAssertEqual(reply.id, "perso-x")
        XCTAssertFalse(reply.favorite)
        let request = try received("/api/recipes/perso-x/favorite")
        XCTAssertEqual(request.httpMethod, "POST")
        assertBearer(request)
        XCTAssertEqual(try jsonBody(request) as NSDictionary, ["favorite": false] as NSDictionary)
    }

    func testSendWaitingPostsOnlyRecipeId() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":84}"#.utf8)) }
        let reply = try await client().sendWaiting(recipeId: "perso-veloute-de-potimarron")
        XCTAssertEqual(reply.revision, 84)
        let request = try received("/api/waiting")
        XCTAssertEqual(request.httpMethod, "POST")
        assertBearer(request)
        XCTAssertEqual(try jsonBody(request) as NSDictionary,
                       ["recipeId": "perso-veloute-de-potimarron"] as NSDictionary)
    }

    func testRemoveWaitingIsDelete() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":86}"#.utf8)) }
        let reply = try await client().removeWaiting()
        XCTAssertEqual(reply.revision, 86)
        let request = try received("/api/waiting")
        XCTAssertEqual(request.httpMethod, "DELETE")
        assertBearer(request)
    }

    func testStopRecipeIsPostWithEmptyBody() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":90}"#.utf8)) }
        let reply = try await client().stopRecipe()
        XCTAssertEqual(reply.ok, true)
        let request = try received("/api/session/stop")
        XCTAssertEqual(request.httpMethod, "POST")
        assertBearer(request)
        XCTAssertEqual(bodyData(request) ?? Data(), Data())
    }

    // MARK: - Image

    func testRecipeImageReturnsBytesAndContentType() async throws {
        let bytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        install(contentType: "image/png") { _ in (200, bytes) }
        let (data, type) = try await client().recipeImage("perso-x")
        XCTAssertEqual(data, bytes)
        XCTAssertEqual(type, "image/png")
        let request = try received("/api/recipes/perso-x/image")
        XCTAssertEqual(request.httpMethod, "GET")
        assertBearer(request)
    }

    func testRecipeImageAcceptsExactlyTheLimit() async throws {
        let limit = ToqueClient.maxRecipeImageBytes
        install(contentType: "image/jpeg") { _ in (200, Data(count: limit)) }
        let (data, _) = try await client().recipeImage("perso-x")
        XCTAssertEqual(data.count, limit)
    }

    func testRecipeImageOverTheLimitIsRefused() async throws {
        let limit = ToqueClient.maxRecipeImageBytes
        install(contentType: "image/jpeg") { _ in (200, Data(count: limit + 1)) }
        do {
            _ = try await client().recipeImage("perso-x")
            XCTFail("expected the size limit to refuse the image")
        } catch let error as ToqueError {
            guard case .decoding(let message) = error else { return XCTFail("got \(error)") }
            XCTAssertTrue(message.contains("\(limit)-byte limit"), message)
        }
    }

    func testRecipeImageWithoutImageIs404() async throws {
        install { _ in (404, Data(#"{"error":{"code":"not_found","message":"Pas d'image"}}"#.utf8)) }
        do {
            _ = try await client().recipeImage("perso-x")
            XCTFail("expected 404")
        } catch let error as ToqueError {
            XCTAssertEqual(error, .http(status: 404, code: "not_found", message: "Pas d'image"))
        }
    }

    // MARK: - Lenient decoding of the documented examples (COMPANION.md §3)

    /// The GET /api/recipes example, verbatim, plus what a newer robot may add: an unknown field on the page and
    /// on the card, and a card without `rating`.
    static let pageJSON = #"""
    {"total":25,"offset":0,"items":[{"id":"perso-veloute-de-potimarron","title":"Velouté de potimarron","category":"Soupes",
     "totalMinutes":35,"favorite":true,"user":true,"hasImage":true,"machineSteps":3,"rating":0}],
     "filters":[{"filter":"all"},{"filter":"recent"},{"filter":"frequent"},{"filter":"favorites"},{"filter":"user"},
      {"filter":"quick"},{"filter":"category","category":"Desserts"},{"filter":"category","category":"Soupes"}]}
    """#

    func testRecipePageGoldenDecodes() throws {
        let page = try JSONDecoder().decode(RecipePage.self, from: Data(Self.pageJSON.utf8))
        XCTAssertEqual(page.total, 25)
        XCTAssertEqual(page.offset, 0)
        XCTAssertEqual(page.items, [RecipeCard(id: "perso-veloute-de-potimarron", title: "Velouté de potimarron",
                                               category: "Soupes", totalMinutes: 35, favorite: true, user: true,
                                               hasImage: true, machineSteps: 3, rating: 0)])
        XCTAssertEqual(page.filters?.count, 8)
        XCTAssertEqual(page.filters?[6], CatalogChip(filter: "category", category: "Desserts"))
        XCTAssertEqual(page.filters?[0], CatalogChip(filter: "all", category: ""))
    }

    func testRecipePageLenientWithUnknownFieldsAndMissingOptional() throws {
        let json = #"""
        {"total":1,"offset":40,"futureTotal":9,"items":[{"id":"pate-a-pizza","title":"Pâte à pizza","shiny":{"x":1},
          "totalMinutes":"n/a","favorite":true},{"id":"broken"}, 7]}
        """#
        let page = try JSONDecoder().decode(RecipePage.self, from: Data(json.utf8))
        XCTAssertEqual(page.total, 1)
        XCTAssertEqual(page.offset, 40)
        // A card with a wrong type keeps its defaults; a non-object element is dropped (Kotlin's mapNotNull).
        XCTAssertEqual(page.items.map(\.id), ["pate-a-pizza", "broken"])
        XCTAssertEqual(page.items[0].totalMinutes, 0)
        XCTAssertTrue(page.items[0].favorite)
        XCTAssertNil(page.filters, "a later page has no filters")
    }

    func testRecipePageFiltersNullIsNil() throws {
        let page = try JSONDecoder().decode(RecipePage.self, from: Data(#"{"total":0,"filters":null}"#.utf8))
        XCTAssertNil(page.filters)
    }

    /// The GET /api/recipes/{id} example, verbatim.
    static let detailJSON = #"""
    {"id":"perso-veloute-de-potimarron","title":"Velouté de potimarron","category":"Soupes","servings":4,"servingUnit":"",
     "prepMinutes":10,"totalMinutes":35,"difficulty":1,"favorite":true,"user":true,"author":"","rating":0,"ratingCount":0,"hasImage":true,
     "ingredients":[{"title":"","items":[{"qty":"20","unit":"g","name":"Beurre","note":"","display":"20 g Beurre"}]}],
     "steps":[{"index":2,"text":"Faire revenir l'oignon.","machine":{"program":"manuel","seconds":180,"speed":1,"tempC":100,
       "reverse":false,"accessory":"BLADE","pulses":0,"summary":"3 min · 100 °C · vitesse 1"},"weigh":null,"needsReview":false,"hotBlendOnRobot":false}]}
    """#

    func testRecipeDetailGoldenDecodes() throws {
        let detail = try JSONDecoder().decode(RecipeDetail.self, from: Data(Self.detailJSON.utf8))
        XCTAssertEqual(detail.id, "perso-veloute-de-potimarron")
        XCTAssertEqual(detail.servings, 4)
        XCTAssertEqual(detail.difficulty, 1)
        XCTAssertTrue(detail.user)
        XCTAssertEqual(detail.ingredients, [IngredientGroupWire(title: "", items: [
            IngredientWire(qty: "20", unit: "g", name: "Beurre", note: "", display: "20 g Beurre")])])
        XCTAssertEqual(detail.steps.count, 1)
        XCTAssertEqual(detail.steps[0].index, 2)
        XCTAssertEqual(detail.steps[0].machine?.program, "manuel")
        XCTAssertEqual(detail.steps[0].machine?.tempC, 100)
        XCTAssertNil(detail.steps[0].weigh)
        // Absent on this example (a robot from before those fields): defaults.
        XCTAssertEqual(detail.baseServings, 0)
        XCTAssertEqual(detail.source, "")
        XCTAssertFalse(detail.ownSettings)
    }

    func testRecipeDetailLenientWithExtraFieldsAndMissingOptional() throws {
        // `baseServings`, `language`, `source` missing; an unknown field at each level; difficulty 0 (older robot).
        let json = #"""
        {"id":"lidl-1","title":"Soupe","servings":2,"difficulty":0,"futureFlag":true,
         "ingredients":[{"title":"Légumes","items":[{"qty":"1","name":"Carotte","extra":1}],"extraGroup":2}],
         "steps":[{"index":0,"text":"Mixer.","machine":{"program":"manuel","seconds":60,"futureKey":"x"},"weigh":{"label":"Eau","grams":500},"newThing":5},
                  {"index":1,"text":"Servir."}],
         "minServings":1,"maxServings":4,"source":"mealie","ownSettings":true}
        """#
        let detail = try JSONDecoder().decode(RecipeDetail.self, from: Data(json.utf8))
        XCTAssertEqual(detail.id, "lidl-1")
        XCTAssertEqual(detail.difficulty, 1, "difficulty below 1 reads as 1")
        XCTAssertEqual(detail.baseServings, 0)
        XCTAssertEqual(detail.minServings, 1)
        XCTAssertEqual(detail.maxServings, 4)
        XCTAssertEqual(detail.language, "")
        XCTAssertEqual(detail.source, "mealie", "the raw value is kept; the reader decides what an unknown one means")
        XCTAssertTrue(detail.ownSettings)
        XCTAssertEqual(detail.ingredients.first?.title, "Légumes")
        XCTAssertEqual(detail.ingredients.first?.items.first?.name, "Carotte")
        XCTAssertEqual(detail.steps.count, 2)
        XCTAssertEqual(detail.steps[0].machine?.seconds, 60)
        XCTAssertEqual(detail.steps[1].machine, nil)
        XCTAssertEqual(detail.steps[1].text, "Servir.")
    }

    func testSetServingsDecodesDetailReply() async throws {
        install { _ in (200, Data(Self.detailJSON.utf8)) }
        let detail = try await client().setServings("perso-veloute-de-potimarron", 4)
        XCTAssertEqual(detail.title, "Velouté de potimarron")
    }

    func testRecipesDecodesPageThroughClient() async throws {
        install { _ in (200, Data(Self.pageJSON.utf8)) }
        let page = try await client().recipes(RecipeQuery(filter: .all))
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(target(try received("/api/recipes")), "/api/recipes?filter=all")
    }

    // MARK: - Typed errors

    func testRecipeNotFoundIsTypedHttpError() async throws {
        install { _ in (404, Data(#"{"error":{"code":"not_found","message":"Recette inconnue"}}"#.utf8)) }
        await assertThrows(.http(status: 404, code: "not_found", message: "Recette inconnue")) {
            _ = try await self.client().recipe("nope")
        }
    }

    func testServingsRangeIs400() async throws {
        install { _ in (400, Data(#"{"error":{"code":"servings_range","message":"Hors limites","field":"servings"}}"#.utf8)) }
        await assertThrows(.http(status: 400, code: "servings_range", message: "Hors limites")) {
            _ = try await self.client().setServings("perso-x", 99)
        }
    }

    func testNoServingsIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"no_servings","message":"Pas de nombre de personnes"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "no_servings", message: "Pas de nombre de personnes")) {
            _ = try await self.client().setServings("perso-x", 2)
        }
    }

    func testFavoriteUnsupportedIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"unsupported","message":"Non"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "unsupported", message: "Non")) {
            _ = try await self.client().setFavorite("perso-x", true)
        }
    }

    func testRemoveWaitingNoneIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"no_waiting","message":"Aucune recette en attente"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "no_waiting", message: "Aucune recette en attente")) {
            _ = try await self.client().removeWaiting()
        }
    }

    func testStopRecipeNoneIs409() async throws {
        install { _ in (409, Data(#"{"error":{"code":"no_recipe","message":"Aucune recette en cours"}}"#.utf8)) }
        await assertThrows(.http(status: 409, code: "no_recipe", message: "Aucune recette en cours")) {
            _ = try await self.client().stopRecipe()
        }
    }

    func testUnauthorizedOnRecipeRoute() async throws {
        install { _ in (401, Data(#"{"error":{"code":"unauthorized","message":"Téléphone retiré"}}"#.utf8)) }
        do {
            _ = try await client().recipes()
            XCTFail("expected 401")
        } catch let error as ToqueError {
            XCTAssertTrue(error.isUnauthorized)
        }
    }

    func testErrorBodyThatIsNotEnvelopeGivesHttpCode() async throws {
        install { _ in (409, Data("<html>busy</html>".utf8)) }
        await assertThrows(.http(status: 409, code: "http_409", message: "")) {
            _ = try await self.client().sendWaiting(recipeId: "perso-x")
        }
    }

    /// Asserts that `operation` throws exactly `expected`.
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
}

// Memberwise initialisers for the golden comparisons (the wire types decode, they are not built by the phone).
private extension RecipeCard {
    init(id: String, title: String, category: String, totalMinutes: Int, favorite: Bool, user: Bool,
         hasImage: Bool, machineSteps: Int, rating: Double) {
        self.init()
        self.id = id; self.title = title; self.category = category; self.totalMinutes = totalMinutes
        self.favorite = favorite; self.user = user; self.hasImage = hasImage
        self.machineSteps = machineSteps; self.rating = rating
    }
}

private extension CatalogChip {
    init(filter: String, category: String) {
        self.init()
        self.filter = filter
        self.category = category
    }
}

private extension IngredientWire {
    init(qty: String, unit: String, name: String, note: String, display: String) {
        self.init()
        self.qty = qty; self.unit = unit; self.name = name; self.note = note; self.display = display
    }
}

private extension IngredientGroupWire {
    init(title: String, items: [IngredientWire]) {
        self.init()
        self.title = title
        self.items = items
    }
}
