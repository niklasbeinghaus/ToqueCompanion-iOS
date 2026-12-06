import CryptoKit
import Foundation

/// Proof that the robot at an address is this phone's robot, before the token is sent there.
/// Byte-exact with `CompanionProof.kt` and COMPANION.md §2.6:
///
///     key   = UTF-8 bytes of sha256Hex(token)          (64 lowercase hex characters, as text)
///     proof = lowercase hex of HMAC-SHA256(key, "toque-prove-1|" + nonce + "|" + robotId + "|" + localAddress)
public enum Proof {
    /// SHA-256 of the UTF-8 text, lowercase hex. The robot stores this value, not the token.
    public static func sha256Hex(_ text: String) -> String {
        hex(Data(SHA256.hash(data: Data(text.utf8))))
    }

    public static func compute(token: String, nonce: String, robotId: String, localAddress: String) -> String {
        let key = SymmetricKey(data: Data(sha256Hex(token).utf8))
        let message = Data("toque-prove-1|\(nonce)|\(robotId)|\(localAddress)".utf8)
        return hex(Data(HMAC<SHA256>.authenticationCode(for: message, using: key)))
    }

    /// True when `proof` is the proof for this token, nonce, robot and address. Compared in constant time.
    public static func check(token: String, nonce: String, robotId: String, localAddress: String, proof: String) -> Bool {
        constantTimeEquals(compute(token: token, nonce: nonce, robotId: robotId, localAddress: localAddress), proof)
    }

    /// A fresh nonce: 16 random bytes, 32 lowercase hex characters.
    public static func randomNonce() -> String {
        hex(Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }))
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// Same as the Kotlin one: no early exit, lengths compared too.
    static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var diff = x.count ^ y.count
        for i in 0..<max(x.count, y.count) {
            let p: UInt8 = i < x.count ? x[i] : 0
            let q: UInt8 = i < y.count ? y[i] : 0
            diff |= Int(p ^ q)
        }
        return diff == 0
    }
}
