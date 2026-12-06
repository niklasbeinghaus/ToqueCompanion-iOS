import XCTest
@testable import ToqueKit

final class RequestBodyTests: XCTestCase {
    private func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testStartDefaults() throws {
        let body = try json(StartRequest())
        XCTAssertEqual(body as NSDictionary, [
            "seconds": 60, "tempC": 0, "speed": 2, "reverse": false, "accessory": "BLADE",
        ] as NSDictionary)
    }

    func testPairRequestSendsOnlyPresentField() throws {
        XCTAssertEqual(try json(PairRequest(code: "123456")) as NSDictionary, ["code": "123456"] as NSDictionary)
        XCTAssertEqual(try json(PairRequest(secret: "abc")) as NSDictionary, ["secret": "abc"] as NSDictionary)
    }
}
