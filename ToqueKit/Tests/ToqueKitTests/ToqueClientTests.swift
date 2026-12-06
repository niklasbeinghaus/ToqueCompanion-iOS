import XCTest
@testable import ToqueKit

final class ToqueClientTests: XCTestCase {
    let token = "t0k3n"
    let robotId = "a1b2c3d4e5f6"
    let phoneId = "ph_1"
    let host = "192.168.0.12"

    func paired() -> ToqueConfig {
        ToqueConfig(host: host, port: 8088, token: token, phoneId: phoneId, robotId: robotId)
    }

    /// Stub robot: proves correctly for `/api/prove`, and answers `route` for everything else.
    func install(_ route: @escaping @Sendable (URLRequest) -> (status: Int, body: Data)) {
        let robotId = self.robotId, token = self.token, host = self.host
        StubURLProtocol.reset { request in
            if request.url?.path == "/api/prove" {
                let nonce = (try? JSONSerialization.jsonObject(with: bodyData(request) ?? Data()) as? [String: String])?["nonce"] ?? ""
                let proof = Proof.compute(token: token, nonce: nonce, robotId: robotId, localAddress: host)
                return (200, Data(#"{"proof":"\#(proof)"}"#.utf8))
            }
            return route(request)
        }
    }

    func client(_ config: ToqueConfig? = nil) -> ToqueClient {
        ToqueClient(config: config ?? paired(), session: StubURLProtocol.session())
    }

    func testAuthorizationHeaderAndStateQuery() async throws {
        install { _ in (200, Data(#"{"revision":9}"#.utf8)) }
        let state = try await client().state(since: 5, wait: 20, quiet: true, replace: true)
        XCTAssertEqual(state.revision, 9)

        let requests = StubURLProtocol.recorded()
        let stateRequest = try XCTUnwrap(requests.first { $0.url?.path == "/api/state" })
        XCTAssertEqual(stateRequest.value(forHTTPHeaderField: "Authorization"), "Bearer t0k3n")
        XCTAssertEqual(stateRequest.httpMethod, "GET")
        let items = URLComponents(url: stateRequest.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.map { "\($0.name)=\($0.value ?? "")" }, ["since=5", "wait=20", "quiet=1", "replace=1"])
    }

    func testProveIsCalledBeforeTokenIsSentAndNotWithToken() async throws {
        install { _ in (200, Data(#"{"revision":1}"#.utf8)) }
        _ = try await client().state()
        let requests = StubURLProtocol.recorded()
        XCTAssertEqual(requests.first?.url?.path, "/api/prove")
        XCTAssertNil(requests.first?.value(forHTTPHeaderField: "Authorization"))
    }

    func testUnauthorizedIsTypedError() async throws {
        install { _ in
            (401, Data(#"{"error":{"code":"unauthorized","message":"Téléphone retiré"}}"#.utf8))
        }
        do {
            _ = try await client().robot()
            XCTFail("expected a 401")
        } catch let error as ToqueError {
            XCTAssertEqual(error, .http(status: 401, code: "unauthorized", message: "Téléphone retiré"))
            XCTAssertTrue(error.isUnauthorized)
        }
    }

    func testWrongProofRefusesToSendToken() async throws {
        StubURLProtocol.reset { request in
            request.url?.path == "/api/prove" ? (200, Data(#"{"proof":"00"}"#.utf8)) : (200, Data("{}".utf8))
        }
        do {
            _ = try await client().robot()
            XCTFail("expected robotNotProven")
        } catch let error as ToqueError {
            XCTAssertEqual(error, .robotNotProven)
        }
        XCTAssertFalse(StubURLProtocol.recorded().contains { $0.value(forHTTPHeaderField: "Authorization") != nil })
    }

    func testStartPostsJSONWithBearer() async throws {
        install { _ in (200, Data(#"{"ok":true,"revision":4}"#.utf8)) }
        let reply = try await client().start(StartRequest(seconds: 30))
        XCTAssertEqual(reply.revision, 4)
        let post = try XCTUnwrap(StubURLProtocol.recorded().first { $0.url?.path == "/api/machine/start" })
        XCTAssertEqual(post.httpMethod, "POST")
        XCTAssertEqual(post.value(forHTTPHeaderField: "Authorization"), "Bearer t0k3n")
    }

    func testErrorWithoutEnvelopeGetsHttpCode() async throws {
        install { _ in (409, Data("not json".utf8)) }
        do {
            _ = try await client().pause()
            XCTFail("expected 409")
        } catch let error as ToqueError {
            XCTAssertEqual(error, .http(status: 409, code: "http_409", message: ""))
        }
    }

    /// A pairing reply from a robot with id `robot`, token "new-token".
    static func pairReply(robot: String) -> (status: Int, body: Data) {
        (200, Data(#"{"token":"new-token","phone":{"id":"ph_9","name":"Phone","number":2},"robot":{"id":"\#(robot)","name":"Robot"}}"#.utf8))
    }

    func unpaired() -> ToqueClient {
        ToqueClient(config: ToqueConfig(host: host, port: 8088), session: StubURLProtocol.session())
    }

    func testPairWithCodeKeepsTokenWhenRobotIdIsExpected() async throws {
        let robot = robotId
        StubURLProtocol.reset { _ in Self.pairReply(robot: robot) }
        let client = unpaired()
        let reply = try await client.pair(code: "123456", expectedRobotId: robotId)
        XCTAssertEqual(reply.robot.id, robotId)
        let config = await client.config
        XCTAssertEqual(config.token, "new-token")
        XCTAssertEqual(config.robotId, robotId)
    }

    func testPairWithCodeRefusesAnotherRobotAndKeepsNothing() async throws {
        StubURLProtocol.reset { _ in Self.pairReply(robot: "ffffffffffff") }
        let client = unpaired()
        do {
            _ = try await client.pair(code: "123456", expectedRobotId: robotId)
            XCTFail("expected robotIdMismatch")
        } catch let error as ToqueError {
            XCTAssertEqual(error, .robotIdMismatch)
        }
        let config = await client.config
        XCTAssertNil(config.token)
        XCTAssertNil(config.phoneId)
        XCTAssertNil(config.robotId)
    }
}
