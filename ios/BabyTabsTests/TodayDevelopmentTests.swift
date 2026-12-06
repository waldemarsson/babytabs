import Foundation
import Synchronization
import Testing
@testable import BabyTabs

// AC6: Today's development card inputs — the selected baby's due date and leap marks.

private let elsa = UUID(uuidString: "11111111-0000-0000-0000-000000000001")!
private let maja = UUID(uuidString: "22222222-0000-0000-0000-000000000002")!
private let today = "2026-07-30"

private func babyJSON(_ id: UUID, _ name: String, birthDate: String, dueDate: String? = nil) -> String {
    let due = dueDate.map { #","dueDate":"\#($0)""# } ?? ""
    return #"{"id":"\#(id.uuidString.lowercased())","name":"\#(name)","birthDate":"\#(birthDate)","avatarColor":"sage"\#(due)}"#
}

/// Elsa born 2026-06-30 (day 30 today: leap 1 ongoing), Maja born 2026-07-20 (day 10: nothing yet).
private final class FakeAPI: Sendable {
    let trackDevelopment = Mutex(true)
    let failDevelopment = Mutex(false)

    func responder(_ request: URLRequest) throws -> Reply? {
        let path = request.url!.path()
        let babies = [babyJSON(elsa, "Elsa", birthDate: "2026-06-30"), babyJSON(maja, "Maja", birthDate: "2026-07-20")]
        if path == "/api/v1/households/current" {
            let track = trackDevelopment.withLock { $0 }
            return .json(#"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[],"babies":[\#(babies.joined(separator: ","))],"preferences":{"trackSleep":true,"trackFeed":true,"trackDiaper":true,"trackVitaminD":true,"trackDevelopment":\#(track),"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}}"#)
        }
        if failDevelopment.withLock({ $0 }) { return .problem(status: 500) }
        if path == "/api/v1/babies/\(elsa.uuidString.lowercased())" {
            return .json(babyJSON(elsa, "Elsa", birthDate: "2026-06-30", dueDate: "2026-07-07"))
        }
        if path == "/api/v1/babies/\(maja.uuidString.lowercased())" { return .json(babyJSON(maja, "Maja", birthDate: "2026-07-20")) }
        if path.hasSuffix("/leaps") {
            let marks = path.contains(maja.uuidString.lowercased())
                ? #"[{"leapNumber":7,"mark":"inProgress","markedAt":"2026-07-29T10:00:00Z","markedByName":"Ann"}]"#
                : "[]"
            return .json(#"{"marks":\#(marks)}"#)
        }
        if path.hasSuffix("/today") {
            return .json(#"{"lastSleep":null,"lastFeed":null,"lastDiaper":null,"suggestedNextBreastSide":null,"diaperCounts":{"total":0,"pee":0,"poop":0,"empty":0},"vitaminD":null}"#)
        }
        if path.hasSuffix("/events") { return .json("[]") }
        return Reply(status: 404)
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TodayDevelopmentTests {
    private let defaults = UserDefaults(suiteName: "today-dev-\(UUID().uuidString)")!
    private let api = FakeAPI()
    private let stub: Stub

    init() {
        let api = api
        stub = Stub { try api.responder($0) }
    }

    private func store() -> TodayStore {
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        // 12:00 Stockholm on 2026-07-30.
        return TodayStore(session: session, defaults: defaults, clock: { APIDate.parse("2026-07-30T10:00:00Z")! })
    }

    private func developmentRequests() -> [String] {
        stub.requests.compactMap { request in
            let path = request.url!.path()
            return path.hasSuffix("/leaps") || path.hasSuffix(elsa.uuidString.lowercased()) || path.hasSuffix(maja.uuidString.lowercased()) ? path : nil
        }
    }

    @Test func theCardCountsFromTheDueDateAndAppliesTheMarks() async {
        defaults.set(elsa.uuidString, forKey: TodayStore.selectedBabyKey)
        let store = store()
        await store.start()
        await store.loadDevelopment()
        // Due 2026-07-07: day 23, week 3, leap 1 five days off.
        let card = store.developmentCard(today: today)
        #expect(card?.note?.note.key == "week3")
        #expect(card?.leap?.number == 1)
        #expect(card?.leap?.daysUntilStart == 5)
    }

    @Test func theCardRecomputesForTheSelectedBaby() async {
        let store = store()
        await store.start()
        await store.loadDevelopment()
        // Maja (newest): day 10, and her leap 7 is marked in progress.
        #expect(store.developmentCard(today: today)?.note?.note.key == "week1")
        #expect(store.developmentCard(today: today)?.leap?.number == 7)

        await store.selectBaby(elsa)
        // Before Elsa's own read, her card ignores Maja's marks and due date.
        #expect(store.developmentCard(today: today)?.leap?.number == 1)
        #expect(store.developmentCard(today: today)?.note?.note.key == "week4")
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today)?.note?.note.key == "week3")
    }

    @Test func aFailedReadIsSilentAndFallsBackToTheBirthDate() async {
        defaults.set(elsa.uuidString, forKey: TodayStore.selectedBabyKey)
        api.failDevelopment.withLock { $0 = true }
        let store = store()
        await store.start()
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today)?.note?.note.key == "week4")
        #expect(store.developmentCard(today: today)?.leap?.number == 1)
        #expect(store.tileError == nil)
    }

    @Test func trackingOffHidesTheCardAndFetchesNothing() async {
        api.trackDevelopment.withLock { $0 = false }
        let store = store()
        await store.start()
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today) == nil)
        #expect(developmentRequests().isEmpty)
    }
}
