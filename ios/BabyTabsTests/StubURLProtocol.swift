import Foundation
import Synchronization
@testable import BabyTabs

/// A canned reply for one request. A responder returns `nil` to never answer (for cancellation)
/// and throws a `URLError` to fail without a response.
struct Reply: Sendable {
    var status = 200
    var headers: [String: String] = [:]
    var body = Data()

    static func json(_ json: String, status: Int = 200, headers: [String: String] = [:]) -> Reply {
        Reply(status: status, headers: headers.merging(["Content-Type": "application/json"]) { a, _ in a }, body: Data(json.utf8))
    }

    static func problem(status: Int, detail: String? = nil, errors: [String: [String]]? = nil) -> Reply {
        var object: [String: Any] = ["status": status, "title": "Problem"]
        object["detail"] = detail
        object["errors"] = errors
        let body = try! JSONSerialization.data(withJSONObject: object)
        return Reply(status: status, headers: ["Content-Type": "application/problem+json"], body: body)
    }

    static let token = Reply.json(#"{"token":"csrf-1"}"#)
}

/// One test's fake server. Each instance registers its responder under its own id, sent as a
/// header by its session, so Swift Testing can run tests in parallel without sharing a handler.
final class Stub: Sendable {
    typealias Responder = @Sendable (URLRequest) throws -> Reply?

    let id = UUID().uuidString
    let cookies = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: "stub-\(UUID().uuidString)")

    init(_ responder: @escaping Responder) {
        StubURLProtocol.responders.withLock { $0[id] = responder }
    }

    /// Answers by path; `/api/v1/auth/antiforgery` defaults to `Reply.token`, anything else 404s.
    convenience init(routes: [String: Reply]) {
        let routes = routes.merging(["/api/v1/auth/antiforgery": .token]) { mine, _ in mine }
        self.init { request in routes[request.url!.path()] ?? Reply(status: 404) }
    }

    deinit {
        StubURLProtocol.responders.withLock { $0[id] = nil }
    }

    var requests: [URLRequest] { Recorder.requests(id: id) }

    func requests(to path: String) -> [URLRequest] { requests.filter { $0.url?.path() == path } }

    func client(baseURL: URL = URL(string: "http://stub.test")!) -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.httpAdditionalHeaders = [StubURLProtocol.idHeader: id]
        return APIClient(baseURL: baseURL, session: APIClient.makeSession(configuration), cookieStorage: cookies)
    }
}

final class StubURLProtocol: URLProtocol {
    static let idHeader = "X-Stub-Id"
    static let responders = Mutex<[String: Stub.Responder]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var request = request
        if let stream = request.httpBodyStream {
            request.httpBody = Data(reading: stream)
        }
        guard let id = request.value(forHTTPHeaderField: Self.idHeader),
              let responder = Self.responders.withLock({ $0[id] })
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        Recorder.record(request, id: id)
        do {
            guard let reply = try responder(request) else { return }
            let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: reply.body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

/// Requests seen per stub id; `Stub.requests` reads its own slice.
enum Recorder {
    private static let seen = Mutex<[String: [URLRequest]]>([:])
    static func record(_ request: URLRequest, id: String) { seen.withLock { $0[id, default: []].append(request) } }
    static func requests(id: String) -> [URLRequest] { seen.withLock { $0[id] ?? [] } }
}

private extension Data {
    init(reading stream: InputStream) {
        self.init()
        stream.open()
        defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            append(buffer, count: count)
        }
    }
}
