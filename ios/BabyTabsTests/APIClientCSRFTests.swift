import Foundation
import Synchronization
import Testing
@testable import BabyTabs

/// AC2. The antiforgery route hands out `csrf-1`, `csrf-2`, … so a test can tell a refetch apart.
struct APIClientCSRFTests {
    private static let tokenPath = "/api/v1/auth/antiforgery"
    private static let antiforgeryFailure = Reply.problem(status: 400, detail: "Antiforgery token validation failed.")

    /// `mutation` answers the mutation by attempt number (1-based); `token` answers the token fetch.
    private func stub(token: (@Sendable (Int) throws -> Reply)? = nil, mutation: @escaping @Sendable (Int) -> Reply = { _ in Reply(status: 204) }) -> Stub {
        let counts = Mutex<[String: Int]>([:])
        return Stub { request in
            let path = request.url!.path()
            let n = counts.withLock { $0[path, default: 0] += 1; return $0[path]! }
            if path == Self.tokenPath {
                return try token?(n) ?? .json(#"{"token":"csrf-\#(n)"}"#)
            }
            return mutation(n)
        }
    }

    private func csrfHeaders(_ stub: Stub, _ path: String = "/api/v1/x") -> [String?] {
        stub.requests(to: path).map { $0.value(forHTTPHeaderField: "X-CSRF-TOKEN") }
    }

    @Test(arguments: [HTTPMethod.post, .put, .patch, .delete])
    func mutationsCarryTheToken(method: HTTPMethod) async throws {
        let stub = stub()
        try await stub.client().send(method, "/x")
        #expect(csrfHeaders(stub) == ["csrf-1"])
    }

    @Test func getCarriesNoTokenAndFetchesNone() async throws {
        let stub = stub()
        _ = try await stub.client().data(.get, "/x")
        #expect(csrfHeaders(stub) == [nil])
        #expect(stub.requests(to: Self.tokenPath).isEmpty)
    }

    @Test func theTokenIsFetchedOnceForManyMutations() async throws {
        let stub = stub()
        let client = stub.client()
        for _ in 0..<3 { try await client.send(.post, "/x") }
        #expect(stub.requests(to: Self.tokenPath).count == 1)
        #expect(csrfHeaders(stub) == ["csrf-1", "csrf-1", "csrf-1"])
    }

    @Test func concurrentFirstMutationsShareOneFetch() async throws {
        let stub = stub()
        let client = stub.client()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<5 { group.addTask { try await client.send(.post, "/x") } }
            try await group.waitForAll()
        }
        #expect(stub.requests(to: Self.tokenPath).count == 1)
        #expect(csrfHeaders(stub) == Array(repeating: "csrf-1", count: 5))
    }

    @Test func anAntiforgeryFailureRefetchesAndRetriesOnce() async throws {
        let stub = stub(mutation: { $0 == 1 ? Self.antiforgeryFailure : Reply(status: 204) })
        try await stub.client().send(.post, "/x")
        #expect(stub.requests(to: Self.tokenPath).count == 2)
        #expect(csrfHeaders(stub) == ["csrf-1", "csrf-2"])
    }

    @Test func aSecondAntiforgeryFailureSurfacesWithoutAThirdAttempt() async throws {
        let stub = stub(mutation: { _ in Self.antiforgeryFailure })
        await #expect(throws: APIError.validation(fieldErrors: [:], detail: "Antiforgery token validation failed.")) {
            try await stub.client().send(.post, "/x")
        }
        #expect(stub.requests(to: "/api/v1/x").count == 2)
    }

    @Test(arguments: [
        Reply.problem(status: 400, errors: ["Name": ["Required."]]),
        Reply.problem(status: 422, detail: "Antiforgery token validation failed."),
        Reply.problem(status: 401),
    ])
    func otherFailuresAreNotRetried(reply: Reply) async {
        let stub = stub(mutation: { _ in reply })
        await #expect(throws: APIError.self) { try await stub.client().send(.post, "/x") }
        #expect(stub.requests(to: "/api/v1/x").count == 1)
        #expect(stub.requests(to: Self.tokenPath).count == 1)
    }

    @Test func aFailedTokenFetchFailsTheMutationAndIsNotCached() async throws {
        let stub = stub(token: { n in
            if n == 1 { throw URLError(.cannotConnectToHost) }
            if n == 2 { return Reply(status: 503) }
            return .json(#"{"token":"csrf-\#(n)"}"#)
        })
        let client = stub.client()
        await #expect(throws: APIError.unreachable(.cannotConnectToHost)) { try await client.send(.post, "/x") }
        await #expect(throws: APIError.server(status: 503)) { try await client.send(.post, "/x") }
        try await client.send(.post, "/x")
        #expect(csrfHeaders(stub) == ["csrf-3"])
    }

    @Test func invalidatingTheTokenRefetchesItOnTheNextMutation() async throws {
        let stub = stub()
        let client = stub.client()
        try await client.send(.post, "/x")
        await client.invalidateCSRFToken()
        try await client.send(.post, "/x")
        #expect(csrfHeaders(stub) == ["csrf-1", "csrf-2"])
    }
}
