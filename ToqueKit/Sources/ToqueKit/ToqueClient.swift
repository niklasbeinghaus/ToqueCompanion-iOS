import Foundation

/// Client of the robot's companion API (COMPANION.md). An actor, so the proof state and the config can change
/// safely across the tasks that share it.
///
/// Token rule (§2.2, §2.6): an authenticated call first proves that the address is this phone's robot. The token is
/// never sent to an address that has not proved it, and the proof is redone after any network error.
public actor ToqueClient {
    public private(set) var config: ToqueConfig
    private let session: URLSession
    private let readTimeout: TimeInterval
    /// "host:port" of the address that last proved to be this phone's robot. Nil after a network error.
    private var provenAddress: String?

    /// - Parameters:
    ///   - session: inject a session with a `URLProtocol` to test without a robot.
    ///   - readTimeout: seconds for a request; a long poll adds its `wait` on top.
    public init(config: ToqueConfig, session: URLSession = .shared, readTimeout: TimeInterval = 10) {
        self.config = config
        self.session = session
        self.readTimeout = readTimeout
    }

    /// Points the client at another address (the robot changed its IP). The next call proves it again.
    public func retarget(host: String, port: Int? = nil) {
        config.host = host
        if let port { config.port = port }
        provenAddress = nil
    }

    // MARK: - Without a token

    public func hello() async throws -> Hello {
        try decode(Hello.self, from: await send("GET", "/api/hello", timeout: readTimeout))
    }

    /// Pairs with the six-digit code shown on the robot. Keeps the token, phone id and robot id.
    public func pair(code: String) async throws -> PairReply {
        try await postPair(PairRequest(code: code))
    }

    /// Pairs with the QR code. Takes its address and port, and refuses a robot whose id is not the one in the code.
    public func pair(_ payload: PairingPayload) async throws -> PairReply {
        config.host = payload.host
        config.port = payload.port
        let reply = try await postPair(PairRequest(secret: payload.secret))
        guard reply.robot.id == payload.robotId else {
            config.token = nil
            config.phoneId = nil
            config.robotId = nil
            throw ToqueError.robotIdMismatch
        }
        return reply
    }

    /// The proof exchange (§2.6): the robot's proof for `nonce`, computed with the robot's own address view.
    public func prove(nonce: String) async throws -> ProveReply {
        guard let phoneId = config.phoneId else { throw ToqueError.notPaired }
        let body = try encode(ProveRequest(phoneId: phoneId, nonce: nonce))
        return try decode(ProveReply.self, from: await send("POST", "/api/prove", body: body, timeout: readTimeout))
    }

    // MARK: - With the token

    public func robot() async throws -> WhoAmI {
        try decode(WhoAmI.self, from: await authed("GET", "/api/robot"))
    }

    /// The state. With `since`, waits until the revision moves past it (at most `wait` seconds).
    /// `quiet`: telemetry alone (temperature, weight) does not end the wait. `replace`: this wait replaces the
    /// previous one from the same phone, so use it from a single follower only.
    public func state(since: Int? = nil, wait: Int = 20, quiet: Bool = false, replace: Bool = false) async throws -> StateWire {
        var query: [URLQueryItem] = []
        if let since {
            query.append(URLQueryItem(name: "since", value: String(since)))
            query.append(URLQueryItem(name: "wait", value: String(wait)))
            if quiet { query.append(URLQueryItem(name: "quiet", value: "1")) }
            if replace { query.append(URLQueryItem(name: "replace", value: "1")) }
        }
        let timeout = readTimeout + (since == nil ? 0 : TimeInterval(wait))
        return try decode(StateWire.self, from: await authed("GET", "/api/state", query: query, timeout: timeout))
    }

    /// Journal lines with a number above `after` (0: the most recent `limit`), newest first.
    public func journal(after: Int = 0, limit: Int = 100) async throws -> JournalPage {
        let query = [URLQueryItem(name: "after", value: String(after)), URLQueryItem(name: "limit", value: String(limit))]
        return try decode(JournalPage.self, from: await authed("GET", "/api/journal", query: query))
    }

    public func pause() async throws -> CommandReply { try await command("/api/machine/pause") }
    public func resume() async throws -> CommandReply { try await command("/api/machine/resume") }
    public func stop() async throws -> CommandReply { try await command("/api/machine/stop") }

    /// Starts a manual cooking. The only command here that starts anything; the robot checks every rule again.
    public func start(_ req: StartRequest) async throws -> CommandReply {
        try await command("/api/machine/start", body: try encode(req))
    }

    /// Arms a scheduled manual cooking (POST /api/schedule). Replaces an armed one.
    public func arm(_ req: ScheduleRequest) async throws -> CommandReply {
        try await command("/api/schedule", body: try encode(req))
    }

    /// Disarms the scheduled start (DELETE /api/schedule). The robot answers 409 `no_schedule` if none is armed.
    public func cancelSchedule() async throws -> CommandReply {
        try decode(CommandReply.self, from: await authed("DELETE", "/api/schedule"))
    }

    // MARK: - Recipes (COMPANION.md §3, "Recettes")

    /// Largest recipe image the robot sends (`MAX_IMAGE_BYTES`, 4 MiB). A larger answer is refused.
    public static let maxRecipeImageBytes = 4 * 1024 * 1024

    /// The catalogue page for `query`: GET /api/recipes.
    public func recipes(_ query: RecipeQuery = RecipeQuery()) async throws -> RecipePage {
        try decode(RecipePage.self, from: await authed("GET", "/api/recipes", query: query.items))
    }

    /// The sheet of one recipe: GET /api/recipes/{id}. `base`: the recipe at its own number of people (`?base=1`),
    /// with the user's corrections; nothing is saved.
    public func recipe(_ id: String, base: Bool = false) async throws -> RecipeDetail {
        let query = base ? [URLQueryItem(name: "base", value: "1")] : []
        return try decode(RecipeDetail.self, from: await authed("GET", recipePath(id), query: query))
    }

    /// The image bytes and their `Content-Type` (`image/jpeg`, `image/png` or `image/webp`): GET /api/recipes/{id}/image.
    /// Authenticated, so it goes through the client. Throws `.http(404, …)` when the recipe has no image, and
    /// `.decoding` when the answer is larger than `maxRecipeImageBytes`.
    public func recipeImage(_ id: String) async throws -> (Data, String) {
        try await ensureProven()
        guard let token = config.token else { throw ToqueError.notPaired }
        let request = try makeRequest("GET", recipePath(id) + "/image", query: [], body: nil, token: token, timeout: readTimeout)
        let limit = Self.maxRecipeImageBytes
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch {
            provenAddress = nil
            throw ToqueError.transport(error.localizedDescription)
        }
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        do {
            if status >= 400 {
                var body = Data()
                for try await byte in bytes {
                    if body.count >= 64 * 1024 { break }
                    body.append(byte)
                }
                let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: body)
                throw ToqueError.http(status: status, code: envelope?.error.code ?? "http_\(status)",
                                      message: envelope?.error.message ?? "")
            }
            if let declared = http?.value(forHTTPHeaderField: "Content-Length").flatMap(Int.init), declared > limit {
                throw ToqueError.decoding("recipe image of \(declared) bytes, over the \(limit)-byte limit")
            }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else {
                    throw ToqueError.decoding("recipe image over the \(limit)-byte limit")
                }
                data.append(byte)
            }
            let contentType = http?.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
            return (data, contentType)
        } catch let error as ToqueError {
            throw error
        } catch {
            provenAddress = nil
            throw ToqueError.transport(error.localizedDescription)
        }
    }

    /// Sets the number of people of a recipe, saved on the robot: POST /api/recipes/{id}/servings. Replies the sheet
    /// at the new number. Errors: 400 `servings_range`, 409 `no_servings`, 409 `cooking`, 404 `not_found`.
    public func setServings(_ id: String, _ servings: Int) async throws -> RecipeDetail {
        let body = try encode(ServingsRequest(servings: servings))
        return try decode(RecipeDetail.self, from: await authed("POST", recipePath(id) + "/servings", body: body))
    }

    /// Sets the favourite star of a recipe, saved on the robot: POST /api/recipes/{id}/favorite.
    /// Errors: 404 `not_found`, 409 `unsupported` (see `can.favorite`).
    public func setFavorite(_ id: String, _ on: Bool) async throws -> FavoriteReply {
        let body = try encode(FavoriteRequest(favorite: on))
        return try decode(FavoriteReply.self, from: await authed("POST", recipePath(id) + "/favorite", body: body))
    }

    /// Sends a recipe to the robot's home screen, where it waits: POST /api/waiting. Nothing starts; another one
    /// replaces it. Errors: 400 (no id), 404 `not_found`.
    public func sendWaiting(recipeId: String) async throws -> CommandReply {
        try await command("/api/waiting", body: try encode(SendRecipeRequest(recipeId: recipeId)))
    }

    /// Removes the waiting recipe: DELETE /api/waiting. Errors: 409 `no_waiting` when nothing waits.
    public func removeWaiting() async throws -> CommandReply {
        try decode(CommandReply.self, from: await authed("DELETE", "/api/waiting"))
    }

    /// Stops the guided recipe open on the robot (its « Arrêter la recette »): POST /api/session/stop.
    /// Errors: 409 `no_recipe` when none is open.
    public func stopRecipe() async throws -> CommandReply {
        try await command("/api/session/stop")
    }

    /// Tares the scale: POST /api/machine/tare, empty body. Errors: 409 `link` when the base is not ready.
    public func tare() async throws -> CommandReply { try await command("/api/machine/tare") }

    /// Closes the ended job shown on the robot (its OK button): POST /api/machine/clear, empty body.
    /// Errors: 409 `nothing_ended` when no finished or stopped job is shown (also on a second call).
    public func clear() async throws -> CommandReply { try await command("/api/machine/clear") }

    /// Changes the running or paused manual cooking: POST /api/machine/adjust. The robot checks everything again;
    /// its refusal codes come back as `ToqueError.http`. Errors: 400 `bad_request` (out of bounds, or not a number).
    public func adjust(_ req: AdjustRequest) async throws -> CommandReply {
        try await command("/api/machine/adjust", body: try encode(req))
    }

    /// « Ma version » of a Lidl or Mealie recipe: POST /api/recipes/{id}/copy, empty body. Replies the copy as stored.
    /// Errors: 404 `not_found`, 409 `already_user`, 409 `busy`.
    public func copyRecipe(_ id: String) async throws -> EditableRecipe {
        try decode(EditableRecipe.self, from: await authed("POST", recipePath(id) + "/copy", body: Data()))
    }

    /// `/api/recipes/{id}`, with the id as one percent-encoded segment: an id may contain an encoded "/".
    private func recipePath(_ id: String) -> String {
        "/api/recipes/" + (id.addingPercentEncoding(withAllowedCharacters: Self.unreserved) ?? id)
    }

    /// RFC 3986 unreserved characters: the only ones left unencoded in a path segment or a query value.
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    // MARK: - Appearance and this phone (COMPANION.md §3, POST /api/robot/appearance, /api/phones/me)

    /// Changes the robot's colour and/or theme: POST /api/robot/appearance. `accent`: `#RRGGBB`, one of the robot's
    /// colours (or any wheel colour when `robot.anyAccent`); `theme`: `dark` or `light`. nil leaves it unchanged.
    /// Errors: 400 `bad_request` (nothing applied), 409 `busy` (a programme or a screen is open), 409 `unsupported`.
    public func setAppearance(accent: String? = nil, theme: String? = nil) async throws -> CommandReply {
        try await command("/api/robot/appearance", body: try encode(AppearanceRequest(accent: accent, theme: theme)))
    }

    /// Gives this phone a name on the robot: POST /api/phones/me, body `{"name": …}`. Replies this phone as the robot
    /// now knows it. Errors: 400 `bad_request` (name over 200 characters), 405 `method_not_allowed` (older robot).
    public func renamePhone(_ name: String) async throws -> PhoneWire {
        try decode(PhoneWire.self, from: await authed("POST", "/api/phones/me", body: try encode(RenamePhoneRequest(name: name))))
    }

    /// Removes this phone from the robot ("Oublier"): DELETE /api/phones/me. The token is dead afterwards.
    public func forgetThisPhone() async throws -> CommandReply {
        try decode(CommandReply.self, from: await authed("DELETE", "/api/phones/me"))
    }

    // MARK: - Proof

    private func ensureProven() async throws {
        if provenAddress == address { return }
        guard try await verify() else { throw ToqueError.robotNotProven }
    }

    /// True when the configured address proves it is this phone's robot. False when another device answers.
    private func verify() async throws -> Bool {
        guard let token = config.token, let robotId = config.robotId else { return false }
        let nonce = Proof.randomNonce()
        let reply: ProveReply
        do {
            reply = try await prove(nonce: nonce)
        } catch let error as ToqueError {
            if case .http = error { return false }
            throw error
        }
        let ok = Proof.check(token: token, nonce: nonce, robotId: robotId, localAddress: config.host, proof: reply.proof)
        if ok { provenAddress = address }
        return ok
    }

    private var address: String { "\(config.host):\(config.port)" }

    // MARK: - Helpers

    private func postPair(_ req: PairRequest) async throws -> PairReply {
        let reply = try decode(PairReply.self, from: await send("POST", "/api/pair", body: try encode(req), timeout: readTimeout))
        config.token = reply.token
        config.phoneId = reply.phone.id
        config.robotId = reply.robot.id
        provenAddress = nil
        return reply
    }

    private func command(_ path: String, body: Data? = nil) async throws -> CommandReply {
        try decode(CommandReply.self, from: await authed("POST", path, body: body ?? Data()))
    }

    /// A request with the bearer token, after the proof.
    private func authed(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
                        timeout: TimeInterval? = nil) async throws -> Data {
        try await ensureProven()
        guard let token = config.token else { throw ToqueError.notPaired }
        return try await send(method, path, query: query, body: body, token: token, timeout: timeout ?? readTimeout)
    }

    private func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
                      token: String? = nil, timeout: TimeInterval) async throws -> Data {
        let request = try makeRequest(method, path, query: query, body: body, token: token, timeout: timeout)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            // Network error: the address must prove itself again before the token is sent.
            provenAddress = nil
            throw ToqueError.transport(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status >= 400 {
            let envelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
            let code = envelope?.error.code ?? "http_\(status)"
            throw ToqueError.http(status: status, code: code, message: envelope?.error.message ?? "")
        }
        return data
    }

    private func makeRequest(_ method: String, _ path: String, query: [URLQueryItem], body: Data?,
                             token: String?, timeout: TimeInterval) throws -> URLRequest {
        guard !config.host.isEmpty else { throw ToqueError.invalidConfig }
        var components = URLComponents()
        components.scheme = "http"
        // An IPv6 literal needs brackets in a URL.
        components.host = config.host.contains(":") && !config.host.hasPrefix("[") ? "[\(config.host)]" : config.host
        components.port = config.port
        // `path` is already percent-encoded (ids are one segment). Query values are encoded strictly: URLComponents
        // would leave "+" and "&" unencoded inside a value. For the existing ASCII paths and values, nothing changes.
        components.percentEncodedPath = path
        components.percentEncodedQuery = query.isEmpty ? nil : query.map { item in
            let name = item.name.addingPercentEncoding(withAllowedCharacters: Self.unreserved) ?? item.name
            let value = (item.value ?? "").addingPercentEncoding(withAllowedCharacters: Self.unreserved) ?? ""
            return "\(name)=\(value)"
        }.joined(separator: "&")
        guard let url = components.url else { throw ToqueError.invalidConfig }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if method == "POST" {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = body ?? Data()
        }
        return request
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            provenAddress = nil
            throw ToqueError.decoding(String(describing: error))
        }
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        try JSONEncoder().encode(value)
    }
}
