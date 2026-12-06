import Foundation
import Testing
@testable import BabyTabs

private let babyId = UUID(uuidString: "5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f")!
private let memberId = UUID(uuidString: "7b2e1d0c-3f4a-4b5c-9d8e-1f2a3b4c5d6e")!
private let householdJSON = #"""
{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH",
 "members":[{"userId":"6a1f5f0e-1c84-4d8e-9a43-1d1c1f6f2b10","name":"Ann","isAdmin":true,"joinedAt":"2026-07-29T10:00:00+00:00"},
            {"userId":"7b2e1d0c-3f4a-4b5c-9d8e-1f2a3b4c5d6e","name":null,"isAdmin":false,"joinedAt":"2026-08-01T08:30:00.123+00:00"}],
 "babies":[{"id":"5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f","name":"Elsa","birthDate":"2026-07-01","avatarColor":"peach"}],
 "preferences":{"trackSleep":false,"trackFeed":true,"trackDiaper":true,"trackVitaminD":true,"trackDevelopment":true,"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}}
"""#
private let babyJSON = #"{"id":"5c3d0f7e-2a4b-4c1d-8e9f-0a1b2c3d4e5f","name":"Elsa","birthDate":"2026-07-01","dueDate":"2026-07-20","avatarColor":"peach"}"#
private let babyPath = "/api/v1/babies/\(babyId.uuidString.lowercased())"
private let allOn = HouseholdPreferences(
    trackSleep: true, trackFeed: true, trackDiaper: true, trackVitaminD: true, trackDevelopment: false,
    vitaminDWarningEnabled: true, vitaminDWarningHour: 9
)

private func body(_ request: URLRequest?) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: request?.httpBody ?? Data())) as? [String: Any]
}

// AC7: method, path, CSRF and body of every settings call.
@Suite(.timeLimit(.minutes(1)))
struct SettingsAPITests {
    @Test func householdDecodesMembersAndTheBabysMissingDueDate() async throws {
        let stub = Stub(routes: ["/api/v1/households/current": .json(householdJSON)])
        let household = try await stub.client().currentHousehold()
        #expect(household.members.map(\.name) == ["Ann", nil])
        #expect(household.members.map(\.isAdmin) == [true, false])
        #expect(household.members.last?.userId == memberId)
        #expect(household.members.first?.joinedAt == APIDate.parse("2026-07-29T10:00:00Z"))
        #expect(household.babies.first?.dueDate == nil)
    }

    @Test func babyReadsTheDueDate() async throws {
        let stub = Stub(routes: [babyPath: .json(babyJSON)])
        let baby = try await stub.client().baby(id: babyId)
        #expect(baby.dueDate == "2026-07-20")
        #expect(stub.requests(to: babyPath).first?.httpMethod == "GET")
    }

    @Test func rotateInvitePostsAndReturnsTheNewCode() async throws {
        let stub = Stub(routes: ["/api/v1/households/invite": .json(#"{"inviteCode":"WXYZ-2345"}"#)])
        let code = try await stub.client().rotateInviteCode()
        #expect(code == "WXYZ-2345")
        let request = try #require(stub.requests(to: "/api/v1/households/invite").first)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
    }

    @Test func leavePosts() async throws {
        let stub = Stub(routes: ["/api/v1/households/leave": Reply()])
        try await stub.client().leaveHousehold()
        let request = try #require(stub.requests(to: "/api/v1/households/leave").first)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
    }

    @Test func removeMemberDeletesByUserId() async throws {
        let path = "/api/v1/households/members/\(memberId.uuidString.lowercased())"
        let stub = Stub(routes: [path: Reply()])
        try await stub.client().removeMember(userId: memberId)
        let request = try #require(stub.requests(to: path).first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
    }

    @Test func deleteHouseholdDeletes() async throws {
        let stub = Stub(routes: ["/api/v1/households": Reply()])
        try await stub.client().deleteHousehold()
        let request = try #require(stub.requests(to: "/api/v1/households").first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
    }

    @Test func savePreferencesPutsTheFullSet() async throws {
        let stub = Stub(routes: ["/api/v1/households/current/preferences": .json(householdJSON)])
        let household = try await stub.client().savePreferences(allOn)
        #expect(household.preferences?.trackSleep == false)
        let request = try #require(stub.requests(to: "/api/v1/households/current/preferences").first)
        #expect(request.httpMethod == "PUT")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
        let sent = try #require(body(request))
        #expect(sent.count == 7)
        #expect(sent["trackSleep"] as? Bool == true)
        #expect(sent["trackDevelopment"] as? Bool == false)
        #expect(sent["vitaminDWarningEnabled"] as? Bool == true)
        #expect(sent["vitaminDWarningHour"] as? Int == 9)
    }

    // AC6: a whole-profile replace, the cleared due date sent as an explicit null.
    @Test func updateBabyPatchesAllFourFieldsWithANullDueDate() async throws {
        let stub = Stub(routes: [babyPath: .json(babyJSON)])
        try await stub.client().updateBaby(id: babyId, NewBaby(name: "Elsa B", birthDate: "2026-07-01", dueDate: nil, avatarColor: .blue))
        let request = try #require(stub.requests(to: babyPath).first)
        #expect(request.httpMethod == "PATCH")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
        let sent = try #require(body(request))
        #expect(Set(sent.keys) == ["name", "birthDate", "dueDate", "avatarColor"])
        #expect(sent["name"] as? String == "Elsa B")
        #expect(sent["birthDate"] as? String == "2026-07-01")
        #expect(sent["dueDate"] is NSNull)
        #expect(sent["avatarColor"] as? String == "blue")
    }

    @Test func removeBabyDeletes() async throws {
        let stub = Stub(routes: [babyPath: Reply()])
        try await stub.client().removeBaby(id: babyId)
        let request = try #require(stub.requests(to: babyPath).first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.value(forHTTPHeaderField: "X-CSRF-TOKEN") == "csrf-1")
    }
}

/// Household and baby rejections show under their section; none of them re-routes (spec edge case:
/// `authenticated` re-routes on `.conflict`, so a 409 here must never map to it).
@Suite(.timeLimit(.minutes(1)))
struct SettingsErrorMappingTests {
    private static func failure(_ reply: Reply, _ call: @Sendable (APIClient) async throws -> Void) async -> (any Error)? {
        let stub = Stub { _ in reply }
        do {
            try await call(stub.client())
            return nil
        } catch {
            return error
        }
    }

    @Test(arguments: [
        (Reply.problem(status: 409, detail: "Delete is only available when you're the sole member."), FlowError.rejected("Delete is only available when you're the sole member.")),
        (.problem(status: 409), .failed(status: 409)),
        (.problem(status: 403, detail: "You are not allowed to delete this household."), .rejected("You are not allowed to delete this household.")),
        (.problem(status: 404, detail: "No household was found for the current user."), .rejected("No household was found for the current user.")),
        (.problem(status: 422, detail: "Validation failed.", errors: ["name": ["Name must be at most 100 characters."]]), .rejected("Name must be at most 100 characters.")),
        (.problem(status: 401), .signedOut),
        (.problem(status: 500), .failed(status: 500)),
    ])
    func settings(reply: Reply, expected: FlowError) async throws {
        let error = try #require(await Self.failure(reply) { try await $0.deleteHousehold() })
        #expect(FlowError.settings(error) == expected)
    }

    @Test(arguments: [
        (Reply.problem(status: 422, errors: ["dueDate": ["Due date must be within 60 days of the birth date."]]), FlowError.dueDateRange),
        (.problem(status: 422, errors: ["birthDate": ["The birth date is in the future."]]), .birthDateFuture),
        (.problem(status: 404, detail: "Baby not found."), .rejected("Baby not found.")),
    ])
    func baby(reply: Reply, expected: FlowError) async throws {
        let error = try #require(await Self.failure(reply) {
            try await $0.updateBaby(id: babyId, NewBaby(name: "Elsa", birthDate: "2026-07-01", dueDate: nil, avatarColor: .sage))
        })
        #expect(FlowError.settingsBaby(error) == expected)
    }

    // The session keeps the screen on a household 409: no `/auth/me` re-route.
    @MainActor
    @Test func aHouseholdConflictDoesNotReroute() async throws {
        let stub = Stub(routes: ["/api/v1/households": .problem(status: 409, detail: "Delete is only available when you're the sole member.")])
        let defaults = UserDefaults(suiteName: "settings-\(UUID().uuidString)")!
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        await #expect(throws: FlowError.rejected("Delete is only available when you're the sole member.")) {
            try await session.deleteHousehold()
        }
        #expect(stub.requests(to: "/api/v1/auth/me").isEmpty)
    }

    @MainActor
    @Test func deletingTheHouseholdRoutesToTheHouseholdStep() async throws {
        let me = #"{"id":"6a1f5f0e-1c84-4d8e-9a43-1d1c1f6f2b10","email":"a@example.com","name":"Ann","language":"en","household":null}"#
        let stub = Stub(routes: ["/api/v1/households": Reply(), "/api/v1/auth/me": .json(me)])
        let defaults = UserDefaults(suiteName: "settings-\(UUID().uuidString)")!
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        try await session.deleteHousehold()
        #expect(session.screen == .household)
    }
}
