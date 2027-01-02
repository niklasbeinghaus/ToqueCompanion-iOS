import Foundation

/// Everything the client can throw. Nothing fails silently: a 401 is `.http(status: 401, …)`.
public enum ToqueError: Error, Equatable, Sendable {
    /// The robot answered with an error status. `code` and `message` come from its error envelope; when the body
    /// is not an envelope, `code` is "http_<status>" and `message` is empty.
    case http(status: Int, code: String, message: String)
    /// The body was not the JSON the contract describes.
    case decoding(String)
    /// No answer at all (connection, timeout, cancelled).
    case transport(String)
    /// The address did not prove it is this phone's robot, so the token was not sent.
    case robotNotProven
    /// The reply to pairing names another robot than the QR code.
    case robotIdMismatch
    /// An authenticated call before pairing.
    case notPaired
    /// The config cannot form a URL (for example an empty host).
    case invalidConfig

    public var isUnauthorized: Bool {
        if case .http(status: 401, _, _) = self { return true }
        return false
    }

    /// No answer from the robot at all; the call can succeed once it is reachable again.
    public var isOffline: Bool {
        switch self {
        case .transport, .robotNotProven: return true
        default: return false
        }
    }
}
