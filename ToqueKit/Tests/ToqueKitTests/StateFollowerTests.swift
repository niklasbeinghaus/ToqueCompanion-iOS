import XCTest
@testable import ToqueKit

final class StateFollowerTests: XCTestCase {
    func testBackoffSequence() {
        let values = (1...7).map { StateFollower.backoffMilliseconds(failures: $0) }
        XCTAssertEqual(values, [1_000, 2_000, 4_000, 8_000, 15_000, 15_000, 15_000])
    }

    func testUnauthorizedEndsStreamWithEvent() async {
        let robotId = "a1b2c3d4e5f6", token = "t0k3n", host = "192.168.0.12"
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/prove" {
                let nonce = (try? JSONSerialization.jsonObject(with: bodyData(request) ?? Data()) as? [String: String])?["nonce"] ?? ""
                let proof = Proof.compute(token: token, nonce: nonce, robotId: robotId, localAddress: host)
                return (200, Data(#"{"proof":"\#(proof)"}"#.utf8))
            }
            return (401, Data(#"{"error":{"code":"unauthorized","message":"no"}}"#.utf8))
        }
        let client = ToqueClient(config: ToqueConfig(host: host, token: token, phoneId: "ph", robotId: robotId),
                                 session: StubURLProtocol.session())
        var events: [StateEvent] = []
        for await event in StateFollower(client: client, wait: 1).events() {
            events.append(event)
        }
        XCTAssertEqual(events, [.unauthorized])
    }
}
