import Foundation

/// The text of the robot's pairing QR code, `toque://pair?v=1&h=…&p=…&s=…&r=…[&n=…]`.
/// Rules as in `PairingPayload.kt`: anything malformed gives nil.
public struct PairingPayload: Equatable, Sendable {
    public let host: String
    public let port: Int
    /// One-time pairing secret, 32 lowercase hex.
    public let secret: String
    /// Stable robot id, 12 lowercase hex.
    public let robotId: String
    public let name: String
    public let version: Int

    public init(host: String, port: Int, secret: String, robotId: String, name: String = "", version: Int = 1) {
        self.host = host
        self.port = port
        self.secret = secret
        self.robotId = robotId
        self.name = name
        self.version = version
    }

    static let prefix = "toque://pair?"
    static let maxLength = 200
    static let maxName = 32

    public static func parse(_ text: String) -> PairingPayload? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count <= maxLength, t.hasPrefix(prefix) else { return nil }
        guard let q = parseQuery(String(t.dropFirst(prefix.count))) else { return nil }

        guard let v = q["v"].flatMap({ Int($0) }), v >= 1 else { return nil }
        guard let host = q["h"], isIPv4(host) else { return nil }
        guard let port = q["p"].flatMap({ Int($0) }), (1...65535).contains(port) else { return nil }
        guard let secret = q["s"], secret.count == 32, isLowerHex(secret) else { return nil }
        guard let robot = q["r"], robot.count == 12, isLowerHex(robot) else { return nil }
        let name = String((q["n"] ?? "").prefix(maxName))
        return PairingPayload(host: host, port: port, secret: secret, robotId: robot, name: name, version: v)
    }

    /// `k=v&k=v`: the first occurrence of a key wins, `+` is a space, values are percent-decoded.
    /// Nil when a value is not valid percent-encoding.
    static func parseQuery(_ raw: String) -> [String: String]? {
        var out: [String: String] = [:]
        for pair in raw.split(separator: "&", omittingEmptySubsequences: true) {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let key = decode(String(parts[0])) else { return nil }
            let value = parts.count > 1 ? decode(String(parts[1])) : ""
            guard let value else { return nil }
            if out[key] == nil { out[key] = value }
        }
        return out
    }

    private static func decode(_ s: String) -> String? {
        s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
    }

    /// Strict dotted quad, no leading zeros (the Kotlin regex: 0–255 per part).
    static func isIPv4(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber) else { return false }
            if part.count > 1 && part.first == "0" { return false }
            return (Int(part) ?? 256) <= 255
        }
    }

    static func isLowerHex(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }
}
