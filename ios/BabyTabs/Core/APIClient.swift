import Foundation

nonisolated enum HTTPMethod: String, Sendable {
    case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"
}

/// Every failure the API client reports. Task cancellation is thrown as `CancellationError`, never
/// as one of these.
nonisolated enum APIError: Error, Equatable {
    case signedOut
    case rateLimited
    /// 5xx, whatever the body (a proxy's HTML 502 included).
    case server(status: Int)
    /// 400/422; the problem details' `errors` keys verbatim, empty without a problem body.
    case validation(fieldErrors: [String: [String]], detail: String?)
    /// No HTTP response at all.
    case unreachable(URLError.Code)
    case http(status: Int, detail: String?)
    /// A 2xx body that doesn't decode as the expected type.
    case decoding
}

/// The hand-written client for `/api/v1`: JSON over `URLSession`, the cookie session, CSRF and error
/// mapping. Cookies are handled here rather than by URLSession so a stub `URLProtocol` (which
/// bypasses URLSession's own cookie handling) can prove them; the behavior against the real backend
/// is the same.
actor APIClient {
    static let requestTimeout: TimeInterval = 15
    static let jsonDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = APIDate.parse(value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO-8601 instant: \(value)")
            }
            return date
        }
        return decoder
    }()
    static let jsonEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return encoder
    }()

    /// A session that leaves cookies to the client: it neither sends nor stores them itself.
    static func makeSession(_ configuration: URLSessionConfiguration = .default) -> URLSession {
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }

    let baseURL: URL
    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage
    /// The CSRF token, in memory only. Holding the fetch rather than its value lets concurrent first
    /// mutations share one request.
    private var csrfFetch: Task<String, Error>?

    init(baseURL: URL, session: URLSession = makeSession(), cookieStorage: HTTPCookieStorage = .shared) {
        self.baseURL = baseURL
        self.session = session
        self.cookieStorage = cookieStorage
    }

    /// The raw 2xx response, for non-JSON endpoints such as `/health/live`; non-2xx throws `APIError`.
    func data(_ method: HTTPMethod = .get, _ path: String, query: [URLQueryItem] = [], body: (any Encodable & Sendable)? = nil) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: baseURL.appending(path: "api/v1" + path).appending(queryItems: query))
        request.httpMethod = method.rawValue
        request.timeoutInterval = Self.requestTimeout
        if let body {
            request.httpBody = try Self.jsonEncoder.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let mutating = method != .get
        if mutating {
            request.setValue(try await csrfToken(), forHTTPHeaderField: Self.csrfHeader)
        }
        var (data, response) = try await perform(request)
        // A stale token (the antiforgery cookie expired or was cleared) gets one fresh try, like
        // the PWA's `csrfFetch`.
        if mutating, Self.isAntiforgeryFailure(status: response.statusCode, body: data) {
            invalidateCSRFToken()
            request.setValue(try await csrfToken(), forHTTPHeaderField: Self.csrfHeader)
            (data, response) = try await perform(request)
        }
        if let error = Self.error(status: response.statusCode, body: data) {
            throw error
        }
        return (data, response)
    }

    func request<Response: Decodable & Sendable>(_ method: HTTPMethod = .get, _ path: String, query: [URLQueryItem] = [], body: (any Encodable & Sendable)? = nil, as type: Response.Type = Response.self) async throws -> Response {
        let (data, _) = try await data(method, path, query: query, body: body)
        do {
            return try Self.jsonDecoder.decode(Response.self, from: data)
        } catch is DecodingError {
            throw APIError.decoding
        }
    }

    /// For endpoints that answer with no content; whatever body comes back is ignored.
    func send(_ method: HTTPMethod, _ path: String, query: [URLQueryItem] = [], body: (any Encodable & Sendable)? = nil) async throws {
        _ = try await data(method, path, query: query, body: body)
    }

    /// One reachability check (PWA `probeServer`): true only when the server answered 2xx; never
    /// throws. Bypasses every cache, so a stored success can't report a dead server as up.
    func probe() async -> Bool {
        var request = URLRequest(url: baseURL.appending(path: "api/v1" + Reachability.probePath))
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = Self.requestTimeout
        guard let (_, response) = try? await perform(request) else { return false }
        return (200..<300).contains(response.statusCode)
    }

    /// Drops the cached CSRF token. ASP.NET binds it to the signed-in user, so call this after
    /// sign-in and sign-out.
    func invalidateCSRFToken() {
        csrfFetch = nil
    }

    /// Forgets the session on this device: the API host's cookies and the cached CSRF token.
    func clearSession() {
        for cookie in cookieStorage.cookies(for: baseURL) ?? [] {
            cookieStorage.deleteCookie(cookie)
        }
        invalidateCSRFToken()
    }

    private struct AntiforgeryToken: Decodable, Sendable {
        let token: String
    }

    private static let csrfHeader = "X-CSRF-TOKEN"

    private func csrfToken() async throws -> String {
        if let csrfFetch {
            return try await csrfFetch.value
        }
        let fetch = Task { try await request(.get, "/auth/antiforgery", as: AntiforgeryToken.self).token }
        csrfFetch = fetch
        do {
            return try await fetch.value
        } catch {
            // A failed fetch isn't cached: the next mutation tries again.
            if csrfFetch == fetch { csrfFetch = nil }
            throw error
        }
    }

    /// One round trip with the stored cookies attached and `Set-Cookie` stored; no status mapping.
    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        let url = request.url!
        if let cookies = cookieStorage.cookies(for: url), !cookies.isEmpty {
            for (field, value) in HTTPCookie.requestHeaderFields(with: cookies) {
                request.setValue(value, forHTTPHeaderField: field)
            }
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            try Task.checkCancellation()
            throw APIError.unreachable(error.code)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.unreachable(.badServerResponse)
        }

        if let fields = http.allHeaderFields as? [String: String] {
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
                cookieStorage.setCookie(cookie)
            }
        }
        return (data, http)
    }

    private struct Problem: Decodable {
        let detail: String?
        let errors: [String: [String]]?
    }

    private static func isAntiforgeryFailure(status: Int, body: Data) -> Bool {
        status == 400 && (try? jsonDecoder.decode(Problem.self, from: body))?.detail == "Antiforgery token validation failed."
    }

    private static func error(status: Int, body: Data) -> APIError? {
        let problem = try? jsonDecoder.decode(Problem.self, from: body)
        switch status {
        case 200..<300: return nil
        case 401: return .signedOut
        case 429: return .rateLimited
        case 500..<600: return .server(status: status)
        case 400, 422: return .validation(fieldErrors: problem?.errors ?? [:], detail: problem?.detail)
        default: return .http(status: status, detail: problem?.detail)
        }
    }
}

/// ISO-8601 instants as the backend writes them: System.Text.Json's `DateTimeOffset` format, with
/// 0–7 fractional digits (trailing zeros trimmed) and `Z` or a `±hh:mm` offset.
nonisolated enum APIDate {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func parse(_ value: String) -> Date? {
        let pattern = /([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(\.[0-9]{1,7})?(Z|[+-][0-9]{2}:[0-9]{2})/
        guard let m = value.wholeMatch(of: pattern),
              let year = Int(m.1), let month = Int(m.2), let day = Int(m.3),
              let hour = Int(m.4), let minute = Int(m.5), let second = Int(m.6)
        else { return nil }
        // The round trip rejects impossible parts (month 13, hour 24, Feb 30) that `date(from:)`
        // would otherwise roll over into a different, valid instant.
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let wall = utc.date(from: parts),
              utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: wall) == parts
        else { return nil }
        let fraction = m.7.flatMap { Double("0" + $0) } ?? 0
        var offset = 0
        if m.8 != "Z" {
            let sign = m.8.first == "-" ? -1 : 1
            guard let hours = Int(m.8.dropFirst().prefix(2)), let minutes = Int(m.8.suffix(2)),
                  hours < 24, minutes < 60
            else { return nil }
            offset = sign * (hours * 3600 + minutes * 60)
        }
        return Date(timeIntervalSince1970: wall.timeIntervalSince1970 - Double(offset) + fraction)
    }
}
