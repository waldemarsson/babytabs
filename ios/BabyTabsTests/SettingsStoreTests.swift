import Foundation
import Synchronization
import Testing
@testable import BabyTabs

private let ann = "6a1f5f0e-1c84-4d8e-9a43-1d1c1f6f2b10"
private let bo = UUID(uuidString: "7b2e1d0c-3f4a-4b5c-9d8e-1f2a3b4c5d6e")!
private let meJSON = #"{"id":"\#(ann)","email":"a@example.com","name":"Ann","language":"en","household":{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","memberCount":2,"babyCount":1}}"#

private func householdJSON(trackSleep: Bool = true, members: String = #"{"userId":"\#(ann)","name":"Ann","isAdmin":true,"joinedAt":"2026-07-29T10:00:00Z"},{"userId":"7b2e1d0c-3f4a-4b5c-9d8e-1f2a3b4c5d6e","name":"Bo","isAdmin":false,"joinedAt":"2026-08-01T10:00:00Z"}"#) -> String {
    #"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[\#(members)],"babies":[],"preferences":{"trackSleep":\#(trackSleep),"trackFeed":true,"trackDiaper":true,"trackVitaminD":true,"trackDevelopment":true,"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}}"#
}

/// The fake API: the household as stored, `PUT preferences` answering `putReply` when set.
private final class FakeAPI: Sendable {
    let household = Mutex(householdJSON())
    let putReply = Mutex<Reply?>(nil)
    let removeReply = Mutex<Reply?>(nil)

    func responder(_ request: URLRequest) -> Reply? {
        switch (request.httpMethod, request.url!.path()) {
        case (_, "/api/v1/auth/antiforgery"): return .token
        case (_, "/api/v1/auth/me"): return .json(meJSON)
        case ("GET", "/api/v1/households/current"): return .json(household.withLock { $0 })
        case ("PUT", "/api/v1/households/current/preferences"):
            if let reply = putReply.withLock({ $0 }) { return reply }
            let sent = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
            household.withLock { $0 = householdJSON(trackSleep: sent?["trackSleep"] as? Bool ?? true) }
            return .json(household.withLock { $0 })
        case ("DELETE", let path) where path.hasPrefix("/api/v1/households/members/"):
            if let reply = removeReply.withLock({ $0 }) { return reply }
            household.withLock { $0 = householdJSON(members: #"{"userId":"\#(ann)","name":"Ann","isAdmin":true,"joinedAt":"2026-07-29T10:00:00Z"}"#) }
            return Reply()
        default: return Reply(status: 404)
        }
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SettingsStoreTests {
    private let api = FakeAPI()
    private let stub: Stub
    private let defaults = UserDefaults(suiteName: "settings-store-\(UUID().uuidString)")!

    init() {
        let api = api
        stub = Stub { api.responder($0) }
    }

    private func store() async -> SettingsStore {
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        await session.start()
        let store = SettingsStore(session: session)
        await store.load()
        return store
    }

    @Test func loadsTheHouseholdAndWhoIsAdmin() async throws {
        let store = await store()
        #expect(store.household?.members.count == 2)
        #expect(store.isAdmin)
        #expect(!store.isSoleMember && !store.canDelete)
    }

    @Test func aSavedToggleKeepsTheServersSet() async throws {
        let store = await store()
        var next = try #require(store.household?.preferences)
        next.trackSleep = false
        await store.setPreferences(next)
        #expect(store.household?.preferences?.trackSleep == false)
        #expect(!store.preferencesFailed && !store.savingPreferences)
    }

    // AC5: a failed save puts the previous set back and shows `tracking.saveError`.
    @Test func aFailedSaveRestoresThePreviousSet() async throws {
        api.putReply.withLock { $0 = .problem(status: 500) }
        let store = await store()
        var next = try #require(store.household?.preferences)
        next.trackSleep = false
        await store.setPreferences(next)
        #expect(store.household?.preferences?.trackSleep == true)
        #expect(store.preferencesFailed)
        #expect(!store.savingPreferences)
    }

    @Test func removingAMemberRefreshesTheList() async throws {
        let store = await store()
        await store.remove(bo)
        #expect(store.household?.members.count == 1)
        #expect(store.error == nil)
        #expect(store.canDelete)
    }

    // A race (Bo already left elsewhere): the server's message shows and the list refreshes.
    @Test func aRefusedRemoveShowsTheServersMessageAndStays() async throws {
        api.removeReply.withLock { $0 = .problem(status: 404, detail: "User is not a member of this household.") }
        let store = await store()
        await store.remove(bo)
        #expect(store.error == .rejected("User is not a member of this household."))
        #expect(store.session.screen == .home)
        #expect(store.removingUserId == nil)
    }
}
