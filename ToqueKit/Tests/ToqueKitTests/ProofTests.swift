import XCTest
@testable import ToqueKit

final class ProofTests: XCTestCase {
    // Vector derived independently with openssl and Python, not copied from the Kotlin tests.
    // key = utf8(sha256Hex("t0k3n")) = b81c829a…c039a ; message = "toque-prove-1|nonce|robotId|address"
    let token = "t0k3n"
    let nonce = "0123456789abcdef0123456789abcdef"
    let robotId = "a1b2c3d4e5f6"
    let address = "192.168.0.12"

    func testTokenHashVector() {
        XCTAssertEqual(Proof.sha256Hex(token), "b81c829ac55e858ea27c2a4014d2a073a189ef391f1c85d4214f857d4d5c039a")
    }

    func testProofFixedVector() {
        XCTAssertEqual(
            Proof.compute(token: token, nonce: nonce, robotId: robotId, localAddress: address),
            "4f3dcee43c1f4a2b0276ba31b332afe3b73b6a5de0cea10181d5b41299c22f3e")
    }

    func testCheckAcceptsAndRejects() {
        let good = Proof.compute(token: token, nonce: nonce, robotId: robotId, localAddress: address)
        XCTAssertTrue(Proof.check(token: token, nonce: nonce, robotId: robotId, localAddress: address, proof: good))
        XCTAssertFalse(Proof.check(token: token, nonce: nonce, robotId: robotId, localAddress: "192.168.0.13", proof: good))
        XCTAssertFalse(Proof.check(token: token, nonce: nonce, robotId: robotId, localAddress: address, proof: String(good.dropLast())))
        XCTAssertFalse(Proof.check(token: "other", nonce: nonce, robotId: robotId, localAddress: address, proof: good))
    }

    func testRandomNonceShape() {
        let n = Proof.randomNonce()
        XCTAssertEqual(n.count, 32)
        XCTAssertTrue(PairingPayload.isLowerHex(n))
        XCTAssertNotEqual(n, Proof.randomNonce())
    }
}
