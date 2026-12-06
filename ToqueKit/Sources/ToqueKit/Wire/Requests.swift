import Foundation

// Request bodies the phone writes. Mirrors Wire.kt: PairRequest, ProveRequest, StartRequest, ScheduleRequest.

/// POST /api/pair body: exactly one of `code` (typed) or `secret` (from the QR code). Absent fields are not sent.
struct PairRequest: Encodable, Sendable {
    var code: String?
    var secret: String?

    init(code: String? = nil, secret: String? = nil) {
        self.code = code
        self.secret = secret
    }

    enum CodingKeys: String, CodingKey { case code, secret }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(code, forKey: .code)
        try c.encodeIfPresent(secret, forKey: .secret)
    }
}

/// POST /api/prove body. `nonce` is 32 lowercase hex, fresh each time.
struct ProveRequest: Encodable, Sendable {
    let phoneId: String
    let nonce: String
}

/// A manual cooking: the body of POST /api/machine/start, and the start part of POST /api/schedule.
public struct StartRequest: Encodable, Equatable, Sendable {
    public var seconds: Int
    /// 0 means no heating; otherwise a temperature from the robot's table.
    public var tempC: Int
    public var speed: Int
    public var reverse: Bool
    /// "BLADE" or "WHISK".
    public var accessory: String

    public init(seconds: Int = 60, tempC: Int = 0, speed: Int = 2, reverse: Bool = false, accessory: String = "BLADE") {
        self.seconds = seconds
        self.tempC = tempC
        self.speed = speed
        self.reverse = reverse
        self.accessory = accessory
    }

    enum CodingKeys: String, CodingKey { case seconds, tempC, speed, reverse, accessory }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(seconds, forKey: .seconds)
        try c.encode(tempC, forKey: .tempC)
        try c.encode(speed, forKey: .speed)
        try c.encode(reverse, forKey: .reverse)
        try c.encode(accessory, forKey: .accessory)
    }
}

/// POST /api/schedule body: a manual cooking plus `startAt`, the robot's wall clock in milliseconds.
/// Encoded flat, as `start.toMap() + ("startAt" to startAt)` on the robot.
public struct ScheduleRequest: Encodable, Equatable, Sendable {
    public var start: StartRequest
    public var startAt: Int

    public init(start: StartRequest, startAt: Int) {
        self.start = start
        self.startAt = startAt
    }

    enum CodingKeys: String, CodingKey { case seconds, tempC, speed, reverse, accessory, startAt }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(start.seconds, forKey: .seconds)
        try c.encode(start.tempC, forKey: .tempC)
        try c.encode(start.speed, forKey: .speed)
        try c.encode(start.reverse, forKey: .reverse)
        try c.encode(start.accessory, forKey: .accessory)
        try c.encode(startAt, forKey: .startAt)
    }
}

// Recipe request bodies and the catalogue query. Mirrors Wire.kt: ServingsRequest, FavoriteRequest, SendRecipeRequest.

/// POST /api/recipes/{id}/servings body: exactly `{"servings": n}`, an integer 1–99 (the robot answers 400 otherwise).
struct ServingsRequest: Encodable, Sendable {
    let servings: Int
}

/// POST /api/recipes/{id}/favorite body: exactly `{"favorite": true|false}`.
struct FavoriteRequest: Encodable, Sendable {
    let favorite: Bool
}

/// POST /api/waiting body: exactly `{"recipeId": "…"}`.
struct SendRecipeRequest: Encodable, Sendable {
    let recipeId: String
}

/// The `filter` of GET /api/recipes (COMPANION.md §3). `category` needs `RecipeQuery.category`.
public enum RecipeFilter: String, Equatable, Sendable, CaseIterable {
    case all, recent, frequent, favorites, user, community, mealie, quick, category
}

/// The parameters of GET /api/recipes. A parameter at its empty value (`""`, `nil`) is not sent.
/// The robot refuses a `category` given with another filter, and a `filter` of `category` without one (400).
public struct RecipeQuery: Equatable, Sendable {
    /// Free text, at most 100 characters (tolerant search).
    public var text: String
    public var filter: RecipeFilter?
    public var category: String
    /// 0–100000; the robot's default is 0.
    public var offset: Int?
    /// Clamped by the robot to 1–50; its default is 20.
    public var limit: Int?

    public init(text: String = "", filter: RecipeFilter? = nil, category: String = "", offset: Int? = nil, limit: Int? = nil) {
        self.text = text
        self.filter = filter
        self.category = category
        self.offset = offset
        self.limit = limit
    }

    /// The non-empty parameters, in the order of the contract's table.
    var items: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if !text.isEmpty { items.append(URLQueryItem(name: "q", value: text)) }
        if let filter { items.append(URLQueryItem(name: "filter", value: filter.rawValue)) }
        if !category.isEmpty { items.append(URLQueryItem(name: "category", value: category)) }
        if let offset { items.append(URLQueryItem(name: "offset", value: String(offset))) }
        if let limit { items.append(URLQueryItem(name: "limit", value: String(limit))) }
        return items
    }
}

/// POST /api/machine/adjust body. Kotlin: AdjustRequest.toMap, only the non-nil fields are sent, in this order:
/// speed, tempC, totalMs, addMs, reverse. At least one field; totalMs and addMs are exclusive (the robot refuses both).
public struct AdjustRequest: Encodable, Equatable, Sendable {
    /// 0–10 (0 heats without stirring).
    public var speed: Int?
    /// 0 (no heating) or a value of `limits.temperaturesC`.
    public var tempC: Int?
    /// New total duration in milliseconds (1 s – 99 min).
    public var totalMs: Int?
    /// Added to the current total, in milliseconds (negative to shorten).
    public var addMs: Int?
    /// true: reverse direction; false: normal direction.
    public var reverse: Bool?

    public init(speed: Int? = nil, tempC: Int? = nil, totalMs: Int? = nil, addMs: Int? = nil, reverse: Bool? = nil) {
        self.speed = speed
        self.tempC = tempC
        self.totalMs = totalMs
        self.addMs = addMs
        self.reverse = reverse
    }

    enum CodingKeys: String, CodingKey { case speed, tempC, totalMs, addMs, reverse }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(speed, forKey: .speed)
        try c.encodeIfPresent(tempC, forKey: .tempC)
        try c.encodeIfPresent(totalMs, forKey: .totalMs)
        try c.encodeIfPresent(addMs, forKey: .addMs)
        try c.encodeIfPresent(reverse, forKey: .reverse)
    }
}

/// POST /api/robot/appearance body: `accent` and/or `theme`, nothing else; an absent field is not sent.
/// Mirrors Wire.kt AppearanceRequest.
struct AppearanceRequest: Encodable, Sendable {
    var accent: String?
    var theme: String?

    enum CodingKeys: String, CodingKey { case accent, theme }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(accent, forKey: .accent)
        try c.encodeIfPresent(theme, forKey: .theme)
    }
}

/// POST /api/phones/me body: exactly `{"name": "…"}`. Mirrors Wire.kt RenamePhoneRequest.
struct RenamePhoneRequest: Encodable, Sendable {
    let name: String
}
