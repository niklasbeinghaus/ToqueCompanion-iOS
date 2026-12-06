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
}
