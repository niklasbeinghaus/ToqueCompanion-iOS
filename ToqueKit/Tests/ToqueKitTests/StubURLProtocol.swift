import Foundation
import Synchronization

/// A URLProtocol that answers from a handler, so the client can be tested with no robot.
/// The handler and the recorded requests live in a Mutex: the protocol runs on URLSession's own queues.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> (status: Int, body: Data)

    struct Store {
        var handler: Handler?
        var requests: [URLRequest] = []
        /// Content-Type of every answer (the image tests set "image/png"); JSON by default.
        var contentType = "application/json"
    }

    static let store = Mutex(Store())

    static func reset(_ handler: @escaping Handler) {
        store.withLock { $0 = Store(handler: handler) }
    }

    static func recorded() -> [URLRequest] {
        store.withLock { $0.requests }
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = self.request
        let answer: (status: Int, body: Data, contentType: String) = StubURLProtocol.store.withLock { store in
            store.requests.append(request)
            let answer: (status: Int, body: Data) = store.handler?(request) ?? (500, Data())
            return (answer.status, answer.body, store.contentType)
        }
        if answer.status < 0 {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": answer.contentType])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Body of a request, read back from the stub (URLSession may move it to a stream).
func bodyData(_ request: URLRequest) -> Data? {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 1024)
    while stream.hasBytesAvailable {
        let n = stream.read(&buffer, maxLength: buffer.count)
        if n <= 0 { break }
        data.append(buffer, count: n)
    }
    return data
}
