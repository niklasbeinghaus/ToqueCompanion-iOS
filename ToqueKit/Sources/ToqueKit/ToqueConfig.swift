import Foundation

/// What the phone needs to reach its robot. Value type; storing it (keychain) is the app's job, not this package's.
/// `token`, `phoneId` and `robotId` are nil until pairing has happened.
public struct ToqueConfig: Codable, Equatable, Sendable {
    public static let defaultPort = 8088

    /// IPv4 literal on the LAN. A hostname does **not** work: the robot refuses a `Host` header that is a
    /// domain name (anti-DNS-rebinding, `CompanionApi.hostAllowed`), so a VPN must expose an IP, e.g. a
    /// Tailscale `100.x` address rather than its MagicDNS name. The proof is computed over this same text.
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
