import Foundation
import Testing
@testable import BabyTabs

private struct Empty: Decodable, Sendable {}
private struct Payload: Codable, Sendable, Equatable { let name: String }

struct APIClientRequestTests {
    @Test func buildsTheURLUnderAPIv1WithTheQuery() async throws {
        let stub = Stub(routes: ["/api/v1/events": .json("[]")])
        _ = try await stub.client().data(.get, "/events", query: [URLQueryItem(name: "date", value: "2026-07-15")])
        #expect(stub.requests.first?.url?.absoluteString == "http://stub.test/api/v1/events?date=2026-07-15")
    }

    @Test func returnsAPlainTextBodyAsIs() async throws {
        let stub = Stub(routes: ["/api/v1/health/live": Reply(body: Data("Healthy".utf8))])
        let (data, response) = try await stub.client().data(.get, "/health/live")
        #expect(String(decoding: data, as: UTF8.self) == "Healthy")
        #expect(response.statusCode == 200)
    }

    @Test func sendsAJSONBody() async throws {
        let stub = Stub(routes: ["/api/v1/things": Reply(status: 204)])
        try await stub.client().send(.post, "/things", body: Payload(name: "Elsa"))
        let request = try #require(stub.requests(to: "/api/v1/things").first)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(try JSONDecoder().decode(Payload.self, from: request.httpBody ?? Data()) == Payload(name: "Elsa"))
    }

    @Test func timesOutAfter15Seconds() async throws {
        let stub = Stub(routes: ["/api/v1/x": .json("{}")])
        _ = try await stub.client().data(.get, "/x")
        #expect(stub.requests.first?.timeoutInterval == 15)
    }
}

// AC1
struct APIClientCookieTests {
    private static let setCookie = "babytabs_auth=session-abc; expires=Fri, 01 Jan 2100 00:00:00 GMT; path=/; httponly; samesite=lax"

    @Test func storesSetCookieAndSendsItOnTheNextRequest() async throws {
        let stub = Stub(routes: [
            "/api/v1/auth/verify-code": .json("{}", headers: ["Set-Cookie": Self.setCookie]),
            "/api/v1/auth/me": .json("{}"),
        ])
        let client = stub.client()
        _ = try await client.data(.get, "/auth/verify-code")
        _ = try await client.data(.get, "/auth/me")

        let me = try #require(stub.requests(to: "/api/v1/auth/me").first)
        #expect(me.value(forHTTPHeaderField: "Cookie") == "babytabs_auth=session-abc")
        let stored = try #require(stub.cookies.cookies?.first { $0.name == "babytabs_auth" })
        #expect(stored.isSessionOnly == false)
    }

    @Test func aNewClientOnTheSameStorageCarriesTheCookie() async throws {
        let stub = Stub(routes: [
            "/api/v1/auth/verify-code": .json("{}", headers: ["Set-Cookie": Self.setCookie]),
            "/api/v1/auth/me": .json("{}"),
        ])
        _ = try await stub.client().data(.get, "/auth/verify-code")
        _ = try await stub.client().data(.get, "/auth/me")

        let me = try #require(stub.requests(to: "/api/v1/auth/me").first)
        #expect(me.value(forHTTPHeaderField: "Cookie") == "babytabs_auth=session-abc")
    }

    @Test func sendsNoCookieHeaderWhenNoneIsStored() async throws {
        let stub = Stub(routes: ["/api/v1/x": .json("{}")])
        _ = try await stub.client().data(.get, "/x")
        #expect(stub.requests.first?.value(forHTTPHeaderField: "Cookie") == nil)
    }
}

// AC3
struct APIClientErrorMappingTests {
    static let cases: [(String, Reply, APIError)] = [
        ("401", .problem(status: 401), .signedOut),
        ("429", Reply(status: 429), .rateLimited),
        ("500", .problem(status: 500), .server(status: 500)),
        ("502 HTML", Reply(status: 502, headers: ["Content-Type": "text/html"], body: Data("<html>Bad Gateway</html>".utf8)), .server(status: 502)),
        ("503 empty", Reply(status: 503), .server(status: 503)),
        ("400 with errors", .problem(status: 400, errors: ["Email": ["Email is required."]]), .validation(fieldErrors: ["Email": ["Email is required."]], detail: nil)),
        ("422 with errors", .problem(status: 422, detail: "Invalid.", errors: ["Name": ["Too long."]]), .validation(fieldErrors: ["Name": ["Too long."]], detail: "Invalid.")),
        ("400 without a problem body", Reply(status: 400), .validation(fieldErrors: [:], detail: nil)),
        ("404", .problem(status: 404, detail: "No such baby."), .http(status: 404, detail: "No such baby.")),
        ("403 empty", Reply(status: 403), .http(status: 403, detail: nil)),
    ]

    @Test(arguments: cases)
    func mapsTheStatus(name: String, reply: Reply, expected: APIError) async {
        let stub = Stub { _ in reply }
        await #expect(throws: expected) { _ = try await stub.client().data(.get, "/x") }
    }

    @Test(arguments: [URLError.Code.cannotConnectToHost, .timedOut, .notConnectedToInternet])
    func mapsATransportFailureToUnreachable(code: URLError.Code) async {
        let stub = Stub { _ in throw URLError(code) }
        await #expect(throws: APIError.unreachable(code)) { _ = try await stub.client().data(.get, "/x") }
    }

    @Test func aCancelledURLErrorIsCancellationNotUnreachable() async {
        let stub = Stub { _ in throw URLError(.cancelled) }
        await #expect(throws: CancellationError.self) { _ = try await stub.client().data(.get, "/x") }
    }

    @Test(.timeLimit(.minutes(1)))
    func cancellingTheTaskThrowsCancellationError() async throws {
        let stub = Stub { _ in nil }  // never answers
        let client = stub.client()
        let task = Task { try await client.data(.get, "/x") }
        let deadline = ContinuousClock.now + .seconds(5)
        while stub.requests.isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }

    @Test func aMalformed2xxBodyIsDecoding() async {
        let stub = Stub(routes: ["/api/v1/x": .json(#"{"name": 42}"#)])
        await #expect(throws: APIError.decoding) { _ = try await stub.client().request(.get, "/x", as: Payload.self) }
    }

    @Test func anEmpty2xxBodyIsSuccessWhenNoContentIsExpected() async throws {
        let stub = Stub(routes: ["/api/v1/x": Reply(status: 204)])
        try await stub.client().send(.delete, "/x")
    }
}

// AC4
struct APIDateCodingTests {
    private struct Event: Decodable { let at: Date }

    private func decode(_ value: String) throws -> Date {
        try APIClient.jsonDecoder.decode(Event.self, from: Data(#"{"at":"\#(value)","unknownField":[1,2,3]}"#.utf8)).at
    }

    // 2026-07-29T10:00:00Z
    private static let base = 1_785_319_200.0

    @Test(arguments: [
        ("2026-07-29T10:00:00Z", base),
        ("2026-07-29T10:00:00+00:00", base),
        ("2026-07-29T12:00:00+02:00", base),
        ("2026-07-29T08:30:00-01:30", base),
        ("2026-07-29T10:00:00.123Z", base + 0.123),
        ("2026-07-29T10:00:00.5+00:00", base + 0.5),
        ("2026-07-29T12:00:00.1234567+02:00", base + 0.1234567),
    ])
    func decodesISO8601WithOffsetsAndFractions(value: String, expected: TimeInterval) throws {
        let decoded = try decode(value)
        #expect(abs(decoded.timeIntervalSince1970 - expected) < 0.000_001)
    }

    @Test(arguments: ["2026-07-29", "2026-07-29T10:00:00", "yesterday", "2026-07-29T10:00:00.12345678Z"])
    func rejectsANonInstant(value: String) {
        #expect(throws: DecodingError.self) { try decode(value) }
    }

    // Right shape, impossible parts: rejected rather than rolled over into another instant.
    @Test(arguments: [
        "2026-13-45T25:61:00Z", "2026-02-30T10:00:00Z", "2026-07-29T24:00:00Z",
        "2026-07-29T10:60:00Z", "2026-07-29T10:00:60Z", "2026-07-29T10:00:00+24:00", "2026-07-29T10:00:00+02:60",
    ])
    func rejectsImpossibleParts(value: String) {
        #expect(throws: DecodingError.self) { try decode(value) }
    }

    @Test func encodesUTCWithMilliseconds() throws {
        struct Out: Encodable { let at: Date }
        let date = Date(timeIntervalSince1970: 1_784_154_600)  // 2026-07-15T22:30:00Z
        let json = try APIClient.jsonEncoder.encode(Out(at: date))
        #expect(String(decoding: json, as: UTF8.self) == #"{"at":"2026-07-15T22:30:00.000Z"}"#)
        let fractional = try APIClient.jsonEncoder.encode(Out(at: date.addingTimeInterval(0.25)))
        #expect(String(decoding: fractional, as: UTF8.self) == #"{"at":"2026-07-15T22:30:00.250Z"}"#)
    }

    @Test func aResponseWithUnknownFieldsDecodes() async throws {
        let stub = Stub(routes: ["/api/v1/x": .json(#"{"name":"Elsa","createdAt":"2026-07-29T10:00:00+00:00","extra":{"nested":true}}"#)])
        let payload = try await stub.client().request(.get, "/x", as: Payload.self)
        #expect(payload == Payload(name: "Elsa"))
    }
}
