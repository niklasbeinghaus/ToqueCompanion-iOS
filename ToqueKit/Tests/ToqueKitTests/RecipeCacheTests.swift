import XCTest
@testable import ToqueKit

/// Offline favourites with pending-state replay: local cache + pending store in one JSON file,
/// last local change wins, replay once through `setFavorite`, refusal handling and persistence.
@MainActor
final class RecipeCacheTests: XCTestCase {
    let token = "t0k3n"
    let robotId = "a1b2c3d4e5f6"
    let host = "192.168.0.12"

    private func makeCacheURL() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("RecipeCacheTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir.appendingPathComponent("recipe-cache.json")
    }

    private func client() -> ToqueClient {
        ToqueClient(config: ToqueConfig(host: host, port: 8088, token: token, phoneId: "ph_1", robotId: robotId),
                    session: StubURLProtocol.session())
    }

    /// Stub robot: proves correctly for `/api/prove`, answers `route` for everything else.
    private func install(_ route: @escaping @Sendable (URLRequest) -> (status: Int, body: Data)) {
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

    private func card(id: String, favorite: Bool) throws -> RecipeCard {
        try JSONDecoder().decode(RecipeCard.self, from: Data(#"{"id":"\#(id)","favorite":\#(favorite)}"#.utf8))
    }

    private func detail(id: String, favorite: Bool) throws -> RecipeDetail {
        try JSONDecoder().decode(RecipeDetail.self, from: Data(#"{"id":"\#(id)","favorite":\#(favorite)}"#.utf8))
    }

    // MARK: - Offline toggle and last local change wins

    func testOfflineFavoriteToggleFlipsCachedCardAndDetailWithoutNetwork() throws {
        let cache = RecipeCache(fileURL: makeCacheURL())
        let serverCard = try card(id: "creme-brulee", favorite: false)
        let serverDetail = try detail(id: "creme-brulee", favorite: false)
        cache.store(cards: [serverCard])
        cache.store(detail: serverDetail)

        StubURLProtocol.reset { _ in (500, Data()) }

        cache.recordFavorite(id: "creme-brulee", on: true)

        XCTAssertEqual(cache.pendingFavorite(for: "creme-brulee"), true)
        XCTAssertEqual(cache.applyTo(card: serverCard).favorite, true)
        XCTAssertEqual(cache.applyTo(detail: serverDetail).favorite, true)
        XCTAssertTrue(StubURLProtocol.recorded().isEmpty)

        cache.recordFavorite(id: "creme-brulee", on: false)

        XCTAssertEqual(cache.pendingFavorite(for: "creme-brulee"), false)
        XCTAssertEqual(cache.applyTo(card: serverCard).favorite, false)
        XCTAssertEqual(cache.applyTo(detail: serverDetail).favorite, false)
        XCTAssertTrue(StubURLProtocol.recorded().isEmpty)
    }

    func testPendingOverlayReadsTrueOverServerFalse() throws {
        let cache = RecipeCache(fileURL: makeCacheURL())
        cache.recordFavorite(id: "veloute", on: true)

        let serverCard = try card(id: "veloute", favorite: false)
        let serverDetail = try detail(id: "veloute", favorite: false)

        XCTAssertEqual(cache.applyTo(card: serverCard).favorite, true)
        XCTAssertEqual(cache.applyTo(detail: serverDetail).favorite, true)
        XCTAssertEqual(cache.applyTo(card: try card(id: "other", favorite: false)).favorite, false)
    }

    // MARK: - Persistence

    func testCacheAndPendingFavoritesSurviveFreshLoad() throws {
        let url = makeCacheURL()
        let cache = RecipeCache(fileURL: url)
        let serverCard = try card(id: "creme-brulee", favorite: false)
        let serverDetail = try detail(id: "creme-brulee", favorite: false)
        cache.store(cards: [serverCard])
        cache.store(detail: serverDetail)
        cache.recordFavorite(id: "creme-brulee", on: true)

        let reloaded = RecipeCache(fileURL: url)

        XCTAssertEqual(reloaded.pendingFavorite(for: "creme-brulee"), true)
        XCTAssertEqual(reloaded.applyTo(card: serverCard).favorite, true)
        XCTAssertEqual(reloaded.applyTo(detail: serverDetail).favorite, true)
    }

    // MARK: - Replay on reconnect

    func testReplaySendsEachPendingFavoriteOnceAndReconciles() async throws {
        let cache = RecipeCache(fileURL: makeCacheURL())
        let cardA = try card(id: "creme-brulee", favorite: false)
        let cardB = try card(id: "veloute", favorite: true)
        cache.store(cards: [cardA, cardB])
        cache.store(detail: try detail(id: "creme-brulee", favorite: false))
        cache.recordFavorite(id: "creme-brulee", on: true)
        cache.recordFavorite(id: "veloute", on: false)

        install { request in
            let path = request.url?.path ?? ""
            let id = path
                .replacingOccurrences(of: "/api/recipes/", with: "")
                .replacingOccurrences(of: "/favorite", with: "")
            let body = bodyData(request).flatMap {
                (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any]
            }
            let on = (body?["favorite"] as? Bool ?? false) ? "true" : "false"
            return (200, Data(#"{"id":"\#(id)","favorite":\#(on)}"#.utf8))
        }

        let failures = await cache.replayPendingFavorites(with: client())

        XCTAssertTrue(failures.isEmpty)
        XCTAssertNil(cache.pendingFavorite(for: "creme-brulee"))
        XCTAssertNil(cache.pendingFavorite(for: "veloute"))
        XCTAssertEqual(cache.applyTo(card: cardA).favorite, true)
        XCTAssertEqual(cache.applyTo(card: cardB).favorite, false)

        let favoriteRequests = StubURLProtocol.recorded().filter { $0.url?.path.hasSuffix("/favorite") == true }
        XCTAssertEqual(favoriteRequests.count, 2)
        XCTAssertEqual(Set(favoriteRequests.compactMap { $0.url?.path }),
                       ["/api/recipes/creme-brulee/favorite", "/api/recipes/veloute/favorite"])
    }

    func testReplayRefusalClearsPendingAndSurfacesExistingTextWithoutRetryLoop() async throws {
        for (status, code) in [(404, "not_found"), (409, "unsupported")] {
            try await assertReplayRefusal(status: status, code: code)
        }
    }

    private func assertReplayRefusal(status: Int, code: String) async throws {
        let cache = RecipeCache(fileURL: makeCacheURL())
        let serverCard = try card(id: "perso-x", favorite: false)
        cache.store(cards: [serverCard])
        cache.recordFavorite(id: "perso-x", on: true)

        install { _ in
            (status, Data(#"{"error":{"code":"\#(code)","message":"refused"}}"#.utf8))
        }

        let failures = await cache.replayPendingFavorites(with: client())

        XCTAssertEqual(failures, [FavoriteSyncFailure(recipeId: "perso-x",
                                                      error: .http(status: status, code: code, message: "refused"))])
        XCTAssertNil(cache.pendingFavorite(for: "perso-x"))
        XCTAssertEqual(RobotText.error(failures[0].error), RobotText.refusal(code: code, message: "refused"))

        let before = StubURLProtocol.recorded().filter { $0.url?.path.hasSuffix("/favorite") == true }.count
        XCTAssertEqual(before, 1)

        let second = await cache.replayPendingFavorites(with: client())
        let after = StubURLProtocol.recorded().filter { $0.url?.path.hasSuffix("/favorite") == true }.count

        XCTAssertTrue(second.isEmpty)
        XCTAssertEqual(after, before)
    }

    func testReplayTransientHttpStatusKeepsPendingAndStopsRound() async throws {
        let cache = RecipeCache(fileURL: makeCacheURL())
        cache.store(cards: [try card(id: "first", favorite: false), try card(id: "second", favorite: false)])
        cache.recordFavorite(id: "first", on: true)
        cache.recordFavorite(id: "second", on: true)

        install { _ in (500, Data(#"{"error":{"code":"busy","message":"busy"}}"#.utf8)) }

        let failures = await cache.replayPendingFavorites(with: client())

        XCTAssertTrue(failures.isEmpty)
        XCTAssertEqual(cache.pendingFavorite(for: "first"), true)
        XCTAssertEqual(cache.pendingFavorite(for: "second"), true)
        let favoriteRequests = StubURLProtocol.recorded().filter { $0.url?.path.hasSuffix("/favorite") == true }
        XCTAssertEqual(favoriteRequests.count, 1, "a transient status ends the replay round and keeps the entry")
    }

    func testClearAllDropsCachedRecipesAndPendingFavorites() throws {
        let cache = RecipeCache(fileURL: makeCacheURL())
        cache.store(cards: [try card(id: "creme-brulee", favorite: false)])
        cache.store(detail: try detail(id: "creme-brulee", favorite: false))
        cache.recordFavorite(id: "creme-brulee", on: true)

        cache.clearAll()

        XCTAssertTrue(cache.cachedCards.isEmpty)
        XCTAssertNil(cache.cachedDetail(for: "creme-brulee"))
        XCTAssertNil(cache.pendingFavorite(for: "creme-brulee"))
    }

    func testReplayTransportFailureKeepsPendingAndStopsRound() async throws {
        let cache = RecipeCache(fileURL: makeCacheURL())
        cache.store(cards: [try card(id: "first", favorite: false), try card(id: "second", favorite: false)])
        cache.recordFavorite(id: "first", on: true)
        cache.recordFavorite(id: "second", on: true)

        install { _ in (-1, Data()) }

        let failures = await cache.replayPendingFavorites(with: client())

        XCTAssertTrue(failures.isEmpty)
        XCTAssertEqual(cache.pendingFavorite(for: "first"), true)
        XCTAssertEqual(cache.pendingFavorite(for: "second"), true)
        let favoriteRequests = StubURLProtocol.recorded().filter { $0.url?.path.hasSuffix("/favorite") == true }
        XCTAssertEqual(favoriteRequests.count, 1, "a transport failure ends the replay round")
    }
}
