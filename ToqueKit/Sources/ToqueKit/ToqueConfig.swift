import Foundation

/// What the phone needs to reach its robot. Value type; storing it (keychain) is the app's job, not this package's.
/// `token`, `phoneId` and `robotId` are nil until pairing has happened.
public struct ToqueConfig: Codable, Equatable, Sendable {
    public static let defaultPort = 8088

    /// IPv4 literal on the LAN (a hostname also works, but the proof then checks the text it was given).
    public var host: String
    public var port: Int
    public var token: String?
    public var phoneId: String?
    public var robotId: String?

    public init(host: String, port: Int = ToqueConfig.defaultPort, token: String? = nil, phoneId: String? = nil, robotId: String? = nil) {
        self.host = host
        self.port = port
        self.token = token
        self.phoneId = phoneId
        self.robotId = robotId
    }
}
