import Foundation
import Synchronization
import Testing
@testable import BabyTabs

private let elsa = UUID(uuidString: "11111111-0000-0000-0000-000000000001")!
private let maja = UUID(uuidString: "22222222-0000-0000-0000-000000000002")!

private func babyJSON(_ id: UUID, _ name: String) -> String {
    #"{"id":"\#(id.uuidString.lowercased())","name":"\#(name)","birthDate":"2026-07-01","avatarColor":"sage"}"#
}

/// Elsa first, Maja newest, unless `babies` says otherwise.
private func householdJSON(_ babies: [(UUID, String)] = [(elsa, "Elsa"), (maja, "Maja")], trackDiaper: Bool = true) -> String {
    #"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[],"babies":[\#(babies.map { babyJSON($0.0, $0.1) }.joined(separator: ","))],"preferences":{"trackSleep":true,"trackFeed":true,"trackDiaper":\#(trackDiaper),"trackVitaminD":true,"trackDevelopment":true,"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}}"#
}

/// A `/today` whose diaper total encodes the baby and date it answered for, so a test can tell
/// which request's answer was applied.
private func todayJSON(total: Int) -> String {
    #"{"lastSleep":null,"lastFeed":null,"lastDiaper":null,"suggestedNextBreastSide":null,"diaperCounts":{"total":\#(total),"pee":0,"poop":0,"empty":0},"vitaminD":null}"#
}

private func eventsJSON(id: String) -> String {
    #"[{"id":"\#(id)","type":"bottle","startTime":"2026-07-30T10:00:00+00:00","endTime":"2026-07-30T10:00:00+00:00","notes":null,"detail":{"kind":"bottle","amountMl":90},"loggedByName":"Ann","dayMinutes":null}]"#
}

/// The fake API: answers `/today` and `/events` per baby and date; `/events` rows are named
/// `<baby name>-<date>`.
private final class FakeAPI: Sendable {
    let household = Mutex(householdJSON())
    let failDays = Mutex(false)
    /// The day reads answer this status instead (a server error).
    let failStatus = Mutex<Int?>(nil)
    /// `/health/live`: up unless a test takes it down.
    let healthUp = Mutex(true)
    let slowDate = Mutex<String?>(nil)
    let missingBaby = Mutex<UUID?>(nil)

    func responder(_ request: URLRequest) throws -> Reply? {
        let url = request.url!
        let path = url.path()
        if path == "/api/v1/households/current" { return .json(household.withLock { $0 }) }
        if path == "/api/v1/health/live" { return Reply(status: healthUp.withLock { $0 } ? 200 : 503) }
        let date = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "date" }?.value ?? "?"
        for (id, name) in [(elsa, "Elsa"), (maja, "Maja")] where path.contains(id.uuidString.lowercased()) {
            if missingBaby.withLock({ $0 }) == id { return .problem(status: 404) }
            if failDays.withLock({ $0 }) { throw URLError(.notConnectedToInternet) }
            if let status = failStatus.withLock({ $0 }) { return .problem(status: status) }
            if slowDate.withLock({ $0 }) == date { Thread.sleep(forTimeInterval: 0.6) }
            if path.hasSuffix("/today") { return .json(todayJSON(total: name == "Elsa" ? 1 : 2)) }
            if path.hasSuffix("/events") { return .json(eventsJSON(id: "\(name)-\(date)")) }
        }
        return Reply(status: 404)
    }
}

private final class Clock: Sendable {
    let now: Mutex<Date>
    init(_ iso: String) { now = Mutex(APIDate.parse(iso)!) }
    func set(_ iso: String) { now.withLock { $0 = APIDate.parse(iso)! } }
    func advance(_ seconds: TimeInterval) { now.withLock { $0 = $0.addingTimeInterval(seconds) } }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TodayStoreTests {
    private let defaults = UserDefaults(suiteName: "today-\(UUID().uuidString)")!
    private let api = FakeAPI()
    private let stub: Stub
    /// 12:00 Stockholm on 2026-07-30.
    private let clock = Clock("2026-07-30T10:00:00Z")

    init() {
        let api = api
        stub = Stub { try api.responder($0) }
    }

    private let connectivity = Connectivity()

    private func store() -> TodayStore {
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults, connectivity: connectivity)
        let clock = clock
        return TodayStore(session: session, defaults: defaults, clock: { clock.now.withLock { $0 } })
    }

    private func shownRows(_ store: TodayStore) -> [String]? {
        guard case .loaded(let model) = store.content else { return nil }
        return model.events.map(\.id)
    }

    private func dayRequests() -> [String] {
        stub.requests.compactMap { request in
            let url = request.url!
            guard url.path().contains("/babies/") else { return nil }
            return "\(url.lastPathComponent)?\(url.query() ?? "")"
        }
    }

    @Test func startShowsTheNewestBabysTodayAskingBothEndpointsForTheSameDate() async {
        let store = store()
        await store.start()
        #expect(store.selectedBaby?.name == "Maja")
        #expect(store.followsToday && store.selectedDate == "2026-07-30")
        #expect(shownRows(store) == ["Maja-2026-07-30"])
        #expect(Set(dayRequests()) == ["today?date=2026-07-30", "events?date=2026-07-30"])
        #expect(store.preferences?.vitaminDWarningHour == 12)
    }

    @Test func aStoredBabyIsShownAndAnUnknownOneFallsBackToTheNewest() async {
        defaults.set(elsa.uuidString, forKey: TodayStore.selectedBabyKey)
        let first = store()
        await first.start()
        #expect(first.selectedBaby?.name == "Elsa")

        defaults.set(UUID().uuidString, forKey: TodayStore.selectedBabyKey)
        let second = store()
        await second.start()
        #expect(second.selectedBaby?.name == "Maja")
    }

    @Test func previousAndNextDayRefetchTheSameDateFromBothEndpoints() async {
        let store = store()
        await store.start()
        await store.showPreviousDay()
        #expect(!store.followsToday && store.selectedDate == "2026-07-29")
        #expect(shownRows(store) == ["Maja-2026-07-29"])
        #expect(dayRequests().suffix(2).sorted() == ["events?date=2026-07-29", "today?date=2026-07-29"])

        await store.showNextDay()
        #expect(store.followsToday && store.selectedDate == "2026-07-30")
        #expect(shownRows(store) == ["Maja-2026-07-30"])
    }

    /// A log from the bar on a past day comes back to today, so its row shows (SWF-25).
    @Test func showTodayReturnsFromAPastDay() async {
        let store = store()
        await store.start()
        await store.showPreviousDay()
        await store.showToday()
        #expect(store.followsToday && store.selectedDate == "2026-07-30")
        #expect(shownRows(store) == ["Maja-2026-07-30"])
    }

    @Test func showTodayDoesNothingOnToday() async {
        let store = store()
        await store.start()
        let before = stub.requests.count
        await store.showToday()
        #expect(store.followsToday && stub.requests.count == before)
    }

    @Test func nextDayDoesNothingOnToday() async {
        let store = store()
        await store.start()
        let before = stub.requests.count
        await store.showNextDay()
        #expect(store.selectedDate == "2026-07-30" && stub.requests.count == before)
    }

    @Test func switchingBabyKeepsTheDayAndSurvivesARelaunch() async {
        let store = store()
        await store.start()
        await store.showPreviousDay()
        await store.selectBaby(elsa)
        #expect(store.selectedBaby?.name == "Elsa")
        #expect(shownRows(store) == ["Elsa-2026-07-29"])

        let relaunched = self.store()
        await relaunched.start()
        #expect(relaunched.selectedBaby?.name == "Elsa")
    }

    @Test func aFailedQuietRefreshKeepsTheData() async {
        let store = store()
        await store.start()
        api.failDays.withLock { $0 = true }
        await store.refresh()
        #expect(shownRows(store) == ["Maja-2026-07-30"])
    }

    @Test func aFailedDaySwitchShowsTheError() async {
        let store = store()
        await store.start()
        api.failDays.withLock { $0 = true }
        await store.showPreviousDay()
        #expect(store.content == .failed(.unreachable))
        #expect(store.selectedDate == "2026-07-29")
    }

    @Test func aFailedFirstLoadShowsTheErrorAndCanBeRetried() async {
        api.failDays.withLock { $0 = true }
        let store = store()
        await store.start()
        #expect(store.content == .failed(.unreachable))
        api.failDays.withLock { $0 = false }
        await store.start()
        #expect(shownRows(store) == ["Maja-2026-07-30"])
    }

    // MARK: Unreachable (I9)

    private func isUnreachable(_ store: TodayStore) -> Bool {
        if case .unreachable(.unreachable) = store.session.screen { return true }
        return false
    }

    private func probes() -> Int { stub.requests(to: "/api/v1/health/live").count }

    // AC4: the backend went away mid-session; a probe confirms it.
    @Test func aConfirmedUnreachableRefreshShowsTheUnreachableScreen() async {
        let store = store()
        await store.start()
        api.failDays.withLock { $0 = true }
        api.healthUp.withLock { $0 = false }
        await store.refresh()
        #expect(isUnreachable(store))
        #expect(probes() == 1)
    }

    @Test func aConfirmedUnreachableFirstLoadOrDaySwitchShowsTheUnreachableScreen() async {
        api.failDays.withLock { $0 = true }
        api.healthUp.withLock { $0 = false }
        let store = store()
        await store.start()
        #expect(isUnreachable(store))

        let switching = self.store()
        api.failDays.withLock { $0 = false }
        await switching.start()
        api.failDays.withLock { $0 = true }
        await switching.showPreviousDay()
        #expect(isUnreachable(switching))
    }

    // AC5: the probe answers, so it was not the network: Today keeps its own behavior.
    @Test func anUnreachableReadWhoseProbeSucceedsStaysOnToday() async {
        let store = store()
        await store.start()
        api.failDays.withLock { $0 = true }
        await store.refresh()
        #expect(!isUnreachable(store))
        #expect(probes() == 1)
        #expect(shownRows(store) == ["Maja-2026-07-30"])
        await store.showPreviousDay()
        #expect(!isUnreachable(store))
        #expect(store.content == .failed(.unreachable))
    }

    // AC5: a server that answers is reachable; no probe is even sent.
    @Test func aServerErrorNeverShowsTheUnreachableScreen() async {
        api.healthUp.withLock { $0 = false }
        let store = store()
        await store.start()
        api.failStatus.withLock { $0 = 500 }
        await store.refresh()
        #expect(shownRows(store) == ["Maja-2026-07-30"])
        await store.showPreviousDay()
        #expect(store.content == .failed(.failed(status: 500)))
        #expect(!isUnreachable(store))
        #expect(probes() == 0)
    }

    // AC6: offline, a failed read keeps what is on screen; it doesn't probe.
    @Test func anOfflineReadFailureKeepsTheScreen() async {
        let store = store()
        await store.start()
        connectivity.update(false)
        api.failDays.withLock { $0 = true }
        api.healthUp.withLock { $0 = false }
        await store.refresh()
        #expect(!isUnreachable(store))
        #expect(shownRows(store) == ["Maja-2026-07-30"])
        #expect(probes() == 0)
    }

    @Test func aRemovedBabyFallsBackToTheNewestRemainingOne() async {
        defaults.set(maja.uuidString, forKey: TodayStore.selectedBabyKey)
        let store = store()
        await store.start()
        // The other caregiver removed Maja.
        api.missingBaby.withLock { $0 = maja }
        api.household.withLock { $0 = householdJSON([(elsa, "Elsa")]) }
        await store.refresh()
        #expect(store.babies.map(\.name) == ["Elsa"])
        #expect(store.selectedBaby?.name == "Elsa")
        #expect(shownRows(store) == ["Elsa-2026-07-30"])
    }

    @Test func onlyTheLatestSelectionIsApplied() async throws {
        let store = store()
        await store.start()
        api.slowDate.withLock { $0 = "2026-07-29" }
        async let slow: Void = store.showPreviousDay()
        try await Task.sleep(for: .milliseconds(150))
        await store.showNextDay()
        await slow
        #expect(store.selectedDate == "2026-07-30")
        #expect(shownRows(store) == ["Maja-2026-07-30"])
    }

    @Test func todayIsReResolvedAtTheNextRefreshAfterMidnight() async {
        clock.set("2026-07-30T21:59:00Z") // 23:59 Stockholm
        let store = store()
        await store.start()
        #expect(store.selectedDate == "2026-07-30")
        clock.set("2026-07-30T22:01:00Z") // 00:01 on the 31st
        await store.refresh()
        #expect(store.selectedDate == "2026-07-31")
        #expect(shownRows(store) == ["Maja-2026-07-31"])
    }

    @Test func aParkedPastDayStaysPutAcrossMidnight() async {
        clock.set("2026-07-30T21:59:00Z")
        let store = store()
        await store.start()
        await store.showPreviousDay()
        clock.set("2026-07-30T22:01:00Z")
        await store.refresh()
        #expect(store.selectedDate == "2026-07-29")
    }

    @Test func aResumeRefetchesOnlyWhenTheDataIsStale() async {
        let store = store()
        await store.start()
        let before = stub.requests.count
        clock.advance(20)
        await store.refreshIfStale()
        #expect(stub.requests.count == before)
        clock.advance(20)
        await store.refreshIfStale()
        #expect(stub.requests.count > before)
    }

    @Test func aRefreshRereadsThePreferences() async {
        let store = store()
        await store.start()
        #expect(store.preferences?.trackDiaper == true)
        api.household.withLock { $0 = householdJSON(trackDiaper: false) }
        await store.refresh()
        #expect(store.preferences?.trackDiaper == false)
    }

    @Test func a401SignsOut() async {
        let stub = Stub(routes: [
            "/api/v1/households/current": .json(householdJSON()),
            "/api/v1/babies/\(maja.uuidString.lowercased())/today": .problem(status: 401),
            "/api/v1/babies/\(maja.uuidString.lowercased())/events": .problem(status: 401),
        ])
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        let store = TodayStore(session: session, defaults: defaults)
        await store.start()
        #expect(session.screen == .signIn)
    }
}
