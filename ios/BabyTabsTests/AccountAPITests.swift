import Foundation
import Testing
@testable import BabyTabs

private let meJSON = #"{"id":"6a1f5f0e-1c84-4d8e-9a43-1d1c1f6f2b10","email":"a@example.com","name":null,"language":"en","household":null}"#
private let householdJSON = #"""
{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[{"userId":"6a1f5f0e-1c84-4d8e-9a43-1d1c1f6f2b10","name":"Ann","isAdmin":true,"joinedAt":"2026-07-29T10:00:00+00:00"}],
 "babies":[{"id":"5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f","name":"Elsa","birthDate":"2026-07-01","avatarColor":"peach"}],
 "preferences":{"trackSleep":true,"trackFeed":true,"trackDiaper":true,"trackVitaminD":true,"trackDevelopment":true,"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}}
"""#

private func body(_ request: URLRequest?) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: request?.httpBody ?? Data())) as? [String: Any]
}

@Suite(.timeLimit(.minutes(1)))
struct AccountAPITests {
    @Test func verifySendsEmailAndCodeAndDecodesMe() async throws {
        let stub = Stub(routes: ["/api/v1/auth/verify": .json(meJSON)])
        let me = try await stub.client().verifyLoginCode(email: "a@example.com", code: "123456")
        #expect(me.name == nil && me.household == nil && me.language == "en")
        let sent = body(stub.requests(to: "/api/v1/auth/verify").first)
        #expect(sent?["email"] as? String == "a@example.com")
        #expect(sent?["code"] as? String == "123456")
    }

    // The anonymous antiforgery token is bound to no user, so the first mutation after sign-in
    // must fetch a new one.
    @Test func verifyDropsTheAnonymousCSRFToken() async throws {
        let stub = Stub(routes: ["/api/v1/auth/verify": .json(meJSON), "/api/v1/auth/me": .json(meJSON)])
        let client = stub.client()
        _ = try await client.verifyLoginCode(email: "a@example.com", code: "123456")
        _ = try await client.updateMe(name: "Ann", language: "en")
        #expect(stub.requests(to: "/api/v1/auth/antiforgery").count == 2)
    }

    @Test func updateMeSendsBothFields() async throws {
        let stub = Stub(routes: ["/api/v1/auth/me": .json(meJSON)])
        _ = try await stub.client().updateMe(name: "Ann", language: "sv")
        let request = try #require(stub.requests(to: "/api/v1/auth/me").first)
        #expect(request.httpMethod == "PATCH")
        #expect(body(request)?["name"] as? String == "Ann")
        #expect(body(request)?["language"] as? String == "sv")
    }

    @Test func householdDecodesInviteCodeAndBabies() async throws {
        let stub = Stub(routes: ["/api/v1/households/current": .json(householdJSON)])
        let household = try await stub.client().currentHousehold()
        #expect(household.inviteCode == "ABCD-EFGH")
        #expect(household.babies.map(\.name) == ["Elsa"])
        #expect(household.babies.first?.avatarColor == .peach)
    }

    @Test func addBabySendsANullDueDate() async throws {
        let stub = Stub(routes: ["/api/v1/babies": .json("{}")])
        try await stub.client().addBaby(NewBaby(name: "Elsa", birthDate: "2026-07-01", dueDate: nil, avatarColor: .sage))
        let sent = try #require(body(stub.requests(to: "/api/v1/babies").first))
        #expect(sent["name"] as? String == "Elsa")
        #expect(sent["birthDate"] as? String == "2026-07-01")
        #expect(sent["dueDate"] is NSNull)
        #expect(sent["avatarColor"] as? String == "sage")
    }

    @Test func clearSessionDropsTheHostsCookies() async throws {
        let stub = Stub(routes: ["/api/v1/auth/verify": .json(meJSON, headers: ["Set-Cookie": "babytabs_auth=abc; path=/; httponly"])])
        let client = stub.client()
        _ = try await client.verifyLoginCode(email: "a@example.com", code: "123456")
        #expect(stub.cookies.cookies?.isEmpty == false)
        await client.clearSession()
        #expect(stub.cookies.cookies?.isEmpty ?? true)
    }
}

// AC7
@Suite(.timeLimit(.minutes(1)))
struct FlowErrorMappingTests {
    private static func failure(_ reply: Reply?, _ call: @Sendable (APIClient) async throws -> Void) async -> (any Error)? {
        let stub = Stub { _ in
            guard let reply else { throw URLError(.cannotConnectToHost) }
            return reply
        }
        do {
            try await call(stub.client())
            return nil
        } catch {
            return error
        }
    }

    @Test(arguments: [
        (Reply(status: 429), FlowError.tooManyRequests),
        (.problem(status: 502), .sendFailed),
        (.problem(status: 422, errors: ["email": ["Email is not valid."]]), .invalidEmail),
        (nil, .unreachable),
        (.problem(status: 500), .failed(status: 500)),
        (.problem(status: 404), .failed(status: 404)),
    ] as [(Reply?, FlowError)])
    func requestCode(reply: Reply?, expected: FlowError) async throws {
        let error = try #require(await Self.failure(reply) { try await $0.requestLoginCode(email: "a@example.com") })
        #expect(FlowError.requestCode(error) == expected)
    }

    @Test(arguments: [
        (Reply.problem(status: 401), FlowError.invalidCode),
        (Reply(status: 429), .tooManyAttempts),
        (.problem(status: 503), .failed(status: 503)),
    ])
    func verify(reply: Reply, expected: FlowError) async throws {
        let error = try #require(await Self.failure(reply) { _ = try await $0.verifyLoginCode(email: "a@example.com", code: "123456") })
        #expect(FlowError.verify(error) == expected)
    }

    @Test(arguments: [
        (Reply.problem(status: 404), FlowError.joinNotFound),
        (.problem(status: 409), .conflict),
        (.problem(status: 401), .signedOut),
        (.problem(status: 500), .failed(status: 500)),
    ])
    func join(reply: Reply, expected: FlowError) async throws {
        let error = try #require(await Self.failure(reply) { _ = try await $0.joinHousehold(code: "ABCD-EFGH") })
        #expect(FlowError.join(error) == expected)
    }

    @Test func createConflict() async throws {
        let error = try #require(await Self.failure(.problem(status: 409)) { _ = try await $0.createHousehold() })
        #expect(FlowError.general(error) == .conflict)
    }

    @Test(arguments: [
        (Reply.problem(status: 422, errors: ["dueDate": ["Due date must be within 60 days of the birth date."]]), FlowError.dueDateRange),
        (.problem(status: 422, errors: ["birthDate": ["The birth date is in the future."]]), .birthDateFuture),
        (.problem(status: 422, errors: ["avatarColor": ["Avatar color is not a recognised value."]]), .failed(status: nil)),
        (.problem(status: 409), .conflict),
    ])
    func addBaby(reply: Reply, expected: FlowError) async throws {
        let error = try #require(await Self.failure(reply) {
            try await $0.addBaby(NewBaby(name: "Elsa", birthDate: "2026-07-01", dueDate: nil, avatarColor: .sage))
        })
        #expect(FlowError.addBaby(error) == expected)
    }

    @Test func messagesAreSilentOnlyForRouterHandledErrors() {
        #expect(FlowError.signedOut.message == nil)
        #expect(FlowError.conflict.message == nil)
        #expect(FlowError.invalidCode.message != nil)
    }
}
