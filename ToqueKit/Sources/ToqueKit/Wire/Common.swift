import Foundation

// Wire types shared by several routes. Mirrors core/.../companion/Wire.kt. Decode-only: the phone never
// writes these (requests are in Requests.swift). Every field has the default Wire.kt's fromMap gives.

/// Who did something: the robot, or a phone. `isSelf` is true on the phone that is reading.
public struct Origin: Decodable, Equatable, Sendable {
    public var kind = "robot"
    public var phoneId = ""
    public var name = ""
    public var isSelf = false

    public init() {}

    enum CodingKeys: String, CodingKey { case kind, phoneId, name, isSelf = "self" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.value(.kind, kind)
        if kind.isEmpty { kind = "robot" }
        phoneId = c.value(.phoneId, phoneId)
        name = c.value(.name, name)
        isSelf = c.value(.isSelf, isSelf)
    }
}

public struct RobotWire: Decodable, Equatable, Sendable {
    public var id = ""
    public var name = ""
    public var appVersion = ""
    public var language = "fr"
    public var protocolVersion = 0
    /// "#RRGGBB" or "" when unknown (older robot).
    public var accent = ""
    /// "dark", "light" or "" when unknown.
    public var theme = ""
    public var anyAccent = false
    /// Robot profile id: "mc-connect", "mc-smart", or "" when unknown.
    public var model = ""

    public init() {}

    enum CodingKeys: String, CodingKey {
        case id, name, appVersion, language, accent, theme, anyAccent, model
        case protocolVersion = "protocol"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id)
        name = c.value(.name, name)
        appVersion = c.value(.appVersion, appVersion)
        language = c.value(.language, language)
        if language.isEmpty { language = "fr" }
        protocolVersion = c.value(.protocolVersion, protocolVersion)
        accent = c.value(.accent, accent)
        theme = c.value(.theme, theme)
        anyAccent = c.value(.anyAccent, anyAccent)
        model = c.value(.model, model)
    }
}

public struct PhoneWire: Decodable, Equatable, Sendable {
    public var id = ""
    public var number = 0
    public var name = ""
    public var pairedAt = 0
    public var lastSeenAt = 0
    /// "qr" or "code".
    public var method = ""
    /// The name the owner or the phone gave, without the "Téléphone N" default. Empty when none.
    public var label = ""
    public var readOnly = false
    /// The default name this phone would take without `label`. Empty when no label.
    public var defaultName = ""

    public init() {}

    enum CodingKeys: String, CodingKey {
        case id, number, name, pairedAt, lastSeenAt, method, label, readOnly, defaultName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id)
        number = c.value(.number, number)
        name = c.value(.name, name)
        pairedAt = c.value(.pairedAt, pairedAt)
        lastSeenAt = c.value(.lastSeenAt, lastSeenAt)
        method = c.value(.method, method)
        label = c.value(.label, label)
        readOnly = c.value(.readOnly, readOnly)
        defaultName = c.value(.defaultName, defaultName)
    }
}

/// Reply of POST /api/pair. The token is sent once; the client keeps it.
public struct PairReply: Decodable, Equatable, Sendable {
    public var token = ""
    public var phone = PhoneWire()
    public var robot = RobotWire()

    public init() {}

    enum CodingKeys: String, CodingKey { case token, phone, robot }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        token = c.value(.token, token)
        phone = c.value(.phone, phone)
        robot = c.value(.robot, robot)
    }
}

/// Reply of GET /api/hello, unauthenticated: only enough to recognise a Toque robot.
public struct Hello: Decodable, Equatable, Sendable {
    public var service = ""
    public var protocolVersion = 0
    public var pairing = false

    public init() {}

    enum CodingKeys: String, CodingKey { case service, protocolVersion = "protocol", pairing }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        service = c.value(.service, service)
        protocolVersion = c.value(.protocolVersion, protocolVersion)
        pairing = c.value(.pairing, pairing)
    }
}

/// Reply of GET /api/robot: the robot and the phone asking (checks that it is the right robot).
public struct WhoAmI: Decodable, Equatable, Sendable {
    public var robot = RobotWire()
    public var phone = PhoneWire()

    public init() {}

    enum CodingKeys: String, CodingKey { case robot, phone }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        robot = c.value(.robot, robot)
        phone = c.value(.phone, phone)
    }
}

/// Reply of POST /api/prove: `proof` is 64 lowercase hex.
public struct ProveReply: Decodable, Equatable, Sendable {
    public var proof = ""

    public init() {}

    enum CodingKeys: String, CodingKey { case proof }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        proof = c.value(.proof, proof)
    }
}

/// Reply of the commands (pause, resume, stop, clear, schedule…): `{"ok":true,"revision":N}`.
public struct CommandReply: Decodable, Equatable, Sendable {
    public var ok = true
    public var revision = 0

    public init() {}

    enum CodingKeys: String, CodingKey { case ok, revision }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = c.value(.ok, ok)
        revision = c.value(.revision, revision)
    }
}

/// The error envelope `{"error":{"code":…,"message":…,"field":…,"step":…}}`. Only `code` and `message` reach
/// `ToqueError` (see the notes in the README); `field` and `step` are decoded so they are not lost silently.
public struct APIErrorEnvelope: Decodable, Equatable, Sendable {
    public var error = APIErrorBody()

    public init() {}

    enum CodingKeys: String, CodingKey { case error }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        error = c.value(.error, error)
    }
}

public struct APIErrorBody: Decodable, Equatable, Sendable {
    public var code = ""
    public var message = ""
    public var field = ""
    /// Rank of the refused step, -1 when the error is not about a step.
    public var step = -1

    public init() {}

    enum CodingKeys: String, CodingKey { case code, message, field, step }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.value(.code, code)
        message = c.value(.message, message)
        field = c.value(.field, field)
        step = c.value(.step, step)
    }
}
