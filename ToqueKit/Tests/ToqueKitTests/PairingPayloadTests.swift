import XCTest
@testable import ToqueKit

final class PairingPayloadTests: XCTestCase {
    let secret = "0123456789abcdef0123456789abcdef"

    func valid(_ extra: String = "") -> String {
        "toque://pair?v=1&h=192.168.0.12&p=8088&s=\(secret)&r=a1b2c3d4e5f6\(extra)"
    }

    func testValidPayload() throws {
        let p = try XCTUnwrap(PairingPayload.parse(valid("&n=Cuisine+Niklas")))
        XCTAssertEqual(p.host, "192.168.0.12")
        XCTAssertEqual(p.port, 8088)
        XCTAssertEqual(p.secret, secret)
        XCTAssertEqual(p.robotId, "a1b2c3d4e5f6")
        XCTAssertEqual(p.name, "Cuisine Niklas")
        XCTAssertEqual(p.version, 1)
    }

    func testMissingVersionIsNil() {
        XCTAssertNil(PairingPayload.parse("toque://pair?h=192.168.0.12&p=8088&s=\(secret)&r=a1b2c3d4e5f6"))
    }

    func testVersionZeroIsNil() {
        XCTAssertNil(PairingPayload.parse(valid().replacingOccurrences(of: "v=1", with: "v=0")))
    }

    func testGarbageIsNil() {
        XCTAssertNil(PairingPayload.parse("hello world"))
        XCTAssertNil(PairingPayload.parse("toque://pair?v=1&h=999.1.1.1&p=8088&s=\(secret)&r=a1b2c3d4e5f6"))
        XCTAssertNil(PairingPayload.parse("toque://pair?v=1&h=192.168.0.12&p=0&s=\(secret)&r=a1b2c3d4e5f6"))
        XCTAssertNil(PairingPayload.parse("toque://pair?v=1&h=192.168.0.12&p=8088&s=XYZ&r=a1b2c3d4e5f6"))
        XCTAssertNil(PairingPayload.parse("toque://pair?v=1&h=192.168.0.12&p=8088&s=\(secret)&r=a1b2c3d4e5f6&n=%ZZ"))
    }

    /// Malformed inputs, one rule each: every one must give nil, and the reason is in the label.
    func testMalformedInputsAreRejected() {
        let rest = "&p=8088&s=\(secret)&r=a1b2c3d4e5f6"
        let cases: [(label: String, text: String)] = [
            ("v empty", "toque://pair?v=&h=192.168.0.12\(rest)"),
            ("v zero", "toque://pair?v=0&h=192.168.0.12\(rest)"),
            ("host missing", "toque://pair?v=1\(rest)"),
            ("port 0", "toque://pair?v=1&h=192.168.0.12&p=0&s=\(secret)&r=a1b2c3d4e5f6"),
            ("port 65536", "toque://pair?v=1&h=192.168.0.12&p=65536&s=\(secret)&r=a1b2c3d4e5f6"),
            ("secret 31 hex", "toque://pair?v=1&h=192.168.0.12&p=8088&s=\(String(secret.dropLast()))&r=a1b2c3d4e5f6"),
            ("secret uppercase", "toque://pair?v=1&h=192.168.0.12&p=8088&s=\(secret.uppercased())&r=a1b2c3d4e5f6"),
            ("robot id 11 hex", "toque://pair?v=1&h=192.168.0.12&p=8088&s=\(secret)&r=a1b2c3d4e5f"),
            ("robot id not hex", "toque://pair?v=1&h=192.168.0.12&p=8088&s=\(secret)&r=g1b2c3d4e5f6"),
            ("leading zero octet", "toque://pair?v=1&h=192.168.01.12&p=8088&s=\(secret)&r=a1b2c3d4e5f6"),
            ("octet 256", "toque://pair?v=1&h=256.168.0.12&p=8088&s=\(secret)&r=a1b2c3d4e5f6"),
            ("too long overall", "toque://pair?v=1&h=192.168.0.12&p=8088&s=\(secret)&r=a1b2c3d4e5f6&n=\(String(repeating: "x", count: 200))"),
        ]
        for c in cases {
            XCTAssertNil(PairingPayload.parse(c.text), c.label)
        }
    }

    func testBoundaryInputsAreAccepted() throws {
        let max = try XCTUnwrap(PairingPayload.parse("toque://pair?v=1&h=255.255.255.255&p=65535&s=\(secret)&r=a1b2c3d4e5f6"))
        XCTAssertEqual(max.host, "255.255.255.255")
        XCTAssertEqual(max.port, 65535)
        let min = try XCTUnwrap(PairingPayload.parse("toque://pair?v=1&h=0.0.0.0&p=1&s=\(secret)&r=a1b2c3d4e5f6"))
        XCTAssertEqual(min.port, 1)
    }

    func testOverLongNameIsCutToThirtyTwo() throws {
        let p = try XCTUnwrap(PairingPayload.parse(valid("&n=" + String(repeating: "n", count: 40))))
        XCTAssertEqual(p.name, String(repeating: "n", count: 32))
    }

    func testFirstOccurrenceOfAKeyWins() throws {
        let p = try XCTUnwrap(PairingPayload.parse(valid("&n=First&n=Second")))
        XCTAssertEqual(p.name, "First")
        let q = try XCTUnwrap(PairingPayload.parse("toque://pair?v=1&v=2&h=192.168.0.12&h=10.0.0.1&p=8088&s=\(secret)&r=a1b2c3d4e5f6"))
        XCTAssertEqual(q.version, 1)
        XCTAssertEqual(q.host, "192.168.0.12")
    }

    func testPercentAndPlusDecoding() throws {
        let p = try XCTUnwrap(PairingPayload.parse(valid("&n=A%2BB+C%41")))
        XCTAssertEqual(p.name, "A+B CA")
    }
}
