import Foundation
import Synchronization
import Testing
@testable import BabyTabs

private let elsa = UUID(uuidString: "11111111-0000-0000-0000-000000000001")!
private let elsaPath = "/api/v1/babies/11111111-0000-0000-0000-000000000001"
private let feedId = "bbbbbbbb-0000-0000-0000-000000000001"

private let householdJSON = #"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[],"babies":[{"id":"\#(elsa.uuidString.lowercased())","name":"Elsa","birthDate":"2026-07-01","avatarColor":"sage"}],"preferences":{"trackSleep":true,"trackFeed":true,"trackDiaper":true,"trackVitaminD":true,"trackDevelopment":true,"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}}"#

private func d(_ iso: String) -> Date { APIDate.parse(iso)! }
private func iso(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle()) }

private func session(left: Int = 0, right: Int = 0, side: BreastSide = .left, startedAt: String? = "2026-07-30T09:50:00Z", paused: Bool = false, id: String = feedId) -> BreastSession {
    BreastSession(eventId: id, isActive: true, leftMinutes: left, rightMinutes: right, currentSide: side, currentSideStartedAt: startedAt.map(d), isPaused: paused)
}

/// The backend's breastfeed state for one baby. Writes follow the server's rules loosely (enough
/// for the screen); `overrides` answers the next request to a path instead, GETs included.
private final class FakeBackend: Sendable {
    struct State {
        var session: BreastSession?
        var recommendation = "null"
        var overrides: [String: Reply] = [:]
    }

    let state = Mutex(State())

    func responder(_ request: URLRequest) throws -> Reply? {
        let path = request.url!.path()
        let method = request.httpMethod ?? "GET"
        return try state.withLock { s in
            if let reply = s.overrides.removeValue(forKey: path) {
                if reply.status == 0 { throw URLError(.notConnectedToInternet) }
                return reply
            }
            let events = "/api/v1/events/\(feedId)/feeds/breast"
            switch (method, path) {
            case ("GET", "/api/v1/households/current"): return .json(householdJSON)
            case ("GET", "/api/v1/auth/antiforgery"): return .token
            case ("GET", "\(elsaPath)/today"): return .json(todayJSON(s.session))
            case ("GET", "\(elsaPath)/events"): return .json("[]")
            case ("GET", "\(elsaPath)/feeds/breast/recommendation"): return .json(#"{"side":\#(s.recommendation)}"#)
            case ("POST", "\(elsaPath)/feeds/breast/start"):
                let body = try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
                let side = BreastSide(rawValue: body?["side"] as? String ?? "") ?? .left
                s.session = session(side: side, startedAt: "2026-07-30T10:00:00Z")
                return .json(sessionJSON(s.session!))
            case ("POST", "\(events)/switch"):
                guard var current = s.session else { return .problem(status: 404) }
                current.leftMinutes += current.currentSide == .left ? 5 : 0
                current.rightMinutes += current.currentSide == .right ? 5 : 0
                current.currentSide = current.currentSide == .left ? .right : .left
                current.currentSideStartedAt = d("2026-07-30T10:05:00Z")
                s.session = current
                return .json(sessionJSON(current))
            case ("POST", "\(events)/pause"):
                guard var current = s.session else { return .problem(status: 404) }
                current.leftMinutes += current.currentSide == .left ? 2 : 0
                current.rightMinutes += current.currentSide == .right ? 2 : 0
                current.currentSideStartedAt = nil
                current.isPaused = true
                s.session = current
                return .json(sessionJSON(current))
            case ("POST", "\(events)/resume"):
                guard var current = s.session else { return .problem(status: 404) }
                current.currentSideStartedAt = d("2026-07-30T10:08:00Z")
                current.isPaused = false
                s.session = current
                return .json(sessionJSON(current))
            case ("POST", "\(events)/finish"):
                guard let current = s.session else { return .problem(status: 404) }
                s.session = nil
                return .json(#"{"id":"\#(feedId)","type":"breast","startTime":"2026-07-30T09:50:00+00:00","endTime":"2026-07-30T10:10:00+00:00","notes":null,"detail":{"kind":"breastfeed","durationMinutes":\#(current.leftMinutes + current.rightMinutes),"leftMinutes":\#(current.leftMinutes),"rightMinutes":\#(current.rightMinutes),"isActive":false,"segments":[]},"loggedByName":"Ann"}"#)
            default: return Reply(status: 404)
            }
        }
    }

    private func sessionJSON(_ s: BreastSession) -> String {
        #"{"eventId":"\#(s.eventId)","isActive":true,"leftMinutes":\#(s.leftMinutes),"rightMinutes":\#(s.rightMinutes),"currentSide":"\#(s.currentSide?.rawValue ?? "left")","currentSideStartedAt":\#(s.currentSideStartedAt.map { "\"\(iso($0))\"" } ?? "null"),"isPaused":\#(s.isPaused)}"#
    }

    private func todayJSON(_ session: BreastSession?) -> String {
        let feed = session.map { s in
            #"{"kind":"breastfeed","eventId":"\#(s.eventId)","at":"2026-07-30T09:50:00+00:00","isActive":true,"leftMinutes":\#(s.leftMinutes),"rightMinutes":\#(s.rightMinutes),"currentSide":"\#(s.currentSide?.rawValue ?? "left")","currentSideStartedAt":\#(s.currentSideStartedAt.map { "\"\(iso($0))\"" } ?? "null"),"isPaused":\#(s.isPaused)}"#
        } ?? "null"
        return #"{"lastSleep":null,"lastFeed":\#(feed),"lastDiaper":null,"diaperCounts":{"total":0,"pee":0,"poop":0,"empty":0},"vitaminD":null}"#
    }
}

/// A `Reply` with status 0 makes the fake fail without a response (unreachable).
private let unreachable = Reply(status: 0)

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BreastfeedModelTests {
    private let defaults = UserDefaults(suiteName: "breast-\(UUID().uuidString)")!
    private let backend = FakeBackend()
    private let stub: Stub
    private let now = d("2026-07-30T10:00:00Z")

    init() {
        let backend = backend
        stub = Stub { try backend.responder($0) }
    }

    private func loadedStore() async -> TodayStore {
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults)
        let now = now
        let store = TodayStore(session: session, defaults: defaults, clock: { now })
        await store.start()
        return store
    }

    private var todayReads: Int { stub.requests(to: "\(elsaPath)/today").count }

    private func running(_ model: BreastfeedModel) -> BreastSession? {
        guard case .running(let session) = model.phase else { return nil }
        return session
    }

    // MARK: Live totals (the page's `sideTotals`)

    @Test func theOpenSegmentAddsItsRoundedMinutesToTheCurrentSide() {
        let s = session(left: 3, right: 4, side: .left, startedAt: "2026-07-30T10:00:00Z")
        #expect(BreastfeedRules.currentSideElapsed(s, now: d("2026-07-30T10:02:31Z")) == 151)
        let totals = BreastfeedRules.totals(s, now: d("2026-07-30T10:02:31Z"))
        #expect(totals == BreastfeedRules.Totals(left: 6, right: 4))
        #expect(totals.total == 10)
    }

    @Test func halfAMinuteRoundsUpLikeMathRound() {
        let s = session(side: .right, startedAt: "2026-07-30T10:00:00Z")
        #expect(BreastfeedRules.totals(s, now: d("2026-07-30T10:01:30Z")) == BreastfeedRules.Totals(left: 0, right: 2))
        #expect(BreastfeedRules.totals(s, now: d("2026-07-30T10:01:29Z")) == BreastfeedRules.Totals(left: 0, right: 1))
    }

    @Test func aPausedSessionShowsOnlyBankedMinutes() {
        let s = session(left: 3, right: 2, side: .right, startedAt: nil, paused: true)
        #expect(BreastfeedRules.currentSideElapsed(s, now: now) == 0)
        #expect(BreastfeedRules.totals(s, now: now) == BreastfeedRules.Totals(left: 3, right: 2))
    }

    @Test func aStartAheadOfTheDeviceClockNeverCountsBackwards() {
        let s = session(left: 1, startedAt: "2026-07-30T10:00:30Z")
        #expect(BreastfeedRules.currentSideElapsed(s, now: now) == 0)
        #expect(BreastfeedRules.totals(s, now: now).left == 1)
    }

    // MARK: Start order (AC1)

    @Test func theSuggestedSideComesFirstAndNullMeansLeft() {
        #expect(BreastfeedRules.startOrder(suggested: .right) == [.right, .left])
        #expect(BreastfeedRules.startOrder(suggested: .left) == [.left, .right])
        #expect(BreastfeedRules.startOrder(suggested: nil) == [.left, .right])
    }

    @Test func feedShowsTheRecommendation() async {
        backend.state.withLock { $0.recommendation = #""right""# }
        let feed = BreastStartModel(store: await loadedStore())
        await feed.load()
        #expect(feed.showsSuggestion && feed.suggested == .right)
        #expect(feed.order == [.right, .left])
        #expect(!feed.opensRunning)
    }

    @Test func aNullRecommendationSuggestsLeft() async {
        let feed = BreastStartModel(store: await loadedStore())
        await feed.load()
        #expect(feed.showsSuggestion && feed.suggested == .left)
        #expect(feed.order == [.left, .right])
    }

    @Test func aFailedRecommendationShowsLeftFirstAndNoBanner() async {
        backend.state.withLock { $0.overrides["\(elsaPath)/feeds/breast/recommendation"] = .problem(status: 500) }
        let feed = BreastStartModel(store: await loadedStore())
        await feed.load()
        #expect(!feed.showsSuggestion)
        #expect(feed.order == [.left, .right])
        #expect(feed.error == nil)
    }

    @Test func feedRedirectsToARunningSession() async {
        let store = await loadedStore()
        backend.state.withLock { $0.session = session() }
        let feed = BreastStartModel(store: store)
        await feed.load()
        #expect(feed.opensRunning)
    }

    // MARK: Start and the hand-off (breastfeed.test.ts)

    @Test func startHandsTheSessionToTheRunningScreenWithoutATodayRead() async {
        let store = await loadedStore()
        let feed = BreastStartModel(store: store)
        await feed.start(.right)
        #expect(feed.opensRunning && feed.starting == nil && feed.error == nil)
        let reads = todayReads
        let model = BreastfeedModel(store: store)
        await model.load()
        #expect(todayReads == reads)
        #expect(running(model)?.currentSide == .right)
        #expect(running(model)?.currentSideStartedAt == d("2026-07-30T10:00:00Z"))
    }

    @Test func withNoHandOffTheScreenReadsTheServer() async {
        backend.state.withLock { $0.session = session(left: 4, right: 1, side: .right, startedAt: "2026-07-30T09:58:00Z") }
        let store = await loadedStore()
        let reads = todayReads
        let model = BreastfeedModel(store: store)
        await model.load()
        #expect(todayReads == reads + 1)
        #expect(running(model) == session(left: 4, right: 1, side: .right, startedAt: "2026-07-30T09:58:00Z"))
    }

    @Test func theHandOffIsConsumedOnce() async {
        let store = await loadedStore()
        store.stashStartedBreastSession(session(side: .right))
        #expect(store.takeStartedBreastSession() != nil)
        #expect(store.takeStartedBreastSession() == nil)
        // A later visit reads the server: here the session was finished elsewhere meanwhile.
        store.stashStartedBreastSession(session())
        let first = BreastfeedModel(store: store)
        await first.load()
        let reads = todayReads
        let later = BreastfeedModel(store: store)
        await later.load()
        #expect(todayReads == reads + 1)
        #expect(later.phase == .gone)
    }

    @Test func theNewestHandOffWins() async {
        let store = await loadedStore()
        store.stashStartedBreastSession(session(id: "f1"))
        store.stashStartedBreastSession(session(id: "f2"))
        #expect(store.takeStartedBreastSession()?.eventId == "f2")
    }

    @Test func noHandOffIsReportedWhenNoneWasStashed() async {
        #expect(await loadedStore().takeStartedBreastSession() == nil)
    }

    // Edge: D1.
    @Test func startingWhileOneRunsOpensItQuietly() async {
        let store = await loadedStore()
        backend.state.withLock {
            $0.session = session(side: .right)
            $0.overrides["\(elsaPath)/feeds/breast/start"] = .problem(status: 409, detail: "An active breastfeed session already exists for this baby.")
        }
        let feed = BreastStartModel(store: store)
        await feed.start(.left)
        #expect(feed.opensRunning && feed.error == nil)
        #expect(store.takeStartedBreastSession() == nil)
        let model = BreastfeedModel(store: store)
        await model.load()
        #expect(running(model)?.currentSide == .right)
    }

    @Test func aFailedStartStaysOnFeedWithItsMessage() async {
        let store = await loadedStore()
        backend.state.withLock { $0.overrides["\(elsaPath)/feeds/breast/start"] = .problem(status: 503) }
        let feed = BreastStartModel(store: store)
        await feed.start(.left)
        #expect(!feed.opensRunning && feed.starting == nil)
        #expect(feed.error == .failed(status: 503))
        #expect(store.takeStartedBreastSession() == nil)
    }

    // MARK: Actions

    private func runningModel(_ start: BreastSession = session()) async -> (TodayStore, BreastfeedModel) {
        backend.state.withLock { $0.session = start }
        let store = await loadedStore()
        let model = BreastfeedModel(store: store)
        await model.load()
        return (store, model)
    }

    @Test func switchShowsTheServersNewSegmentAndRefreshesToday() async {
        let (store, model) = await runningModel()
        let reads = todayReads
        await model.perform(.switch)
        #expect(running(model) == session(left: 5, side: .right, startedAt: "2026-07-30T10:05:00Z"))
        #expect(todayReads == reads + 1)
        guard case .loaded(let today) = store.content else { Issue.record("Today not loaded"); return }
        #expect(today.activeBreastfeed?.currentSide == .right)
        #expect(model.pending == nil && model.error == nil)
    }

    @Test func pauseThenResumeStayOnTheSameSide() async {
        let (_, model) = await runningModel()
        await model.perform(.pause)
        #expect(running(model) == session(left: 2, side: .left, startedAt: nil, paused: true))
        await model.perform(.resume)
        #expect(running(model) == session(left: 2, side: .left, startedAt: "2026-07-30T10:08:00Z"))
    }

    @Test func finishShowsTheServersTotals() async {
        let (_, model) = await runningModel(session(left: 7, right: 4, side: .right))
        await model.finish()
        #expect(model.phase == .saved(BreastfeedModel.SavedBreastfeed(durationMinutes: 11, leftMinutes: 7, rightMinutes: 4)))
    }

    // MARK: Conflicts (AC8)

    @Test(arguments: [BreastfeedAction.switch, .pause, .resume])
    func aConflictShowsTheRefreshedSessionWithTheMessage(_ action: BreastfeedAction) async {
        let (_, model) = await runningModel()
        let elsewhere = session(left: 6, side: .left, startedAt: nil, paused: true)
        backend.state.withLock {
            $0.session = elsewhere
            $0.overrides["/api/v1/events/\(feedId)/feeds/breast/\(action.rawValue)"] = .problem(status: 409)
        }
        await model.perform(action)
        #expect(running(model) == elsewhere)
        #expect(model.error == .breastfeedChanged)
        #expect(model.pending == nil)
    }

    @Test func aConflictWithTheSessionFinishedElsewhereGoesBackToToday() async {
        let (_, model) = await runningModel()
        backend.state.withLock {
            $0.session = nil
            $0.overrides["/api/v1/events/\(feedId)/feeds/breast/pause"] = .problem(status: 409)
        }
        await model.perform(.pause)
        #expect(model.phase == .gone)
    }

    @Test func finishingAFinishedSessionGoesBackToToday() async {
        let (store, model) = await runningModel()
        backend.state.withLock {
            $0.session = nil
            $0.overrides["/api/v1/events/\(feedId)/feeds/breast/finish"] = .problem(status: 409)
        }
        let reads = todayReads
        await model.finish()
        #expect(model.phase == .gone && model.error == nil)
        #expect(todayReads == reads + 1)
        guard case .loaded(let today) = store.content else { Issue.record("Today not loaded"); return }
        #expect(today.activeBreastfeed == nil)
    }

    @Test(arguments: ["switch", "pause", "resume", "finish"])
    func aDeletedSessionGoesBackToToday(_ action: String) async {
        let (_, model) = await runningModel()
        backend.state.withLock {
            $0.session = nil
            $0.overrides["/api/v1/events/\(feedId)/feeds/breast/\(action)"] = .problem(status: 404)
        }
        if let sessionAction = BreastfeedAction(rawValue: action) {
            await model.perform(sessionAction)
        } else {
            await model.finish()
        }
        #expect(model.phase == .gone && model.error == nil)
    }

    @Test func unreachableKeepsTheStateAndShowsTheMessage() async {
        let (_, model) = await runningModel()
        backend.state.withLock { $0.overrides["/api/v1/events/\(feedId)/feeds/breast/pause"] = unreachable }
        await model.perform(.pause)
        #expect(running(model) == session())
        #expect(model.error == .unreachable)
        #expect(model.pending == nil)
    }

    @Test func aServerErrorOnFinishKeepsTheSession() async {
        let (_, model) = await runningModel()
        backend.state.withLock { $0.overrides["/api/v1/events/\(feedId)/feeds/breast/finish"] = .problem(status: 500) }
        await model.finish()
        #expect(running(model) == session())
        #expect(model.error == .failed(status: 500))
    }

    @Test func signedOutSaysNothing() async {
        let (_, model) = await runningModel()
        backend.state.withLock { $0.overrides["/api/v1/events/\(feedId)/feeds/breast/switch"] = Reply(status: 401) }
        await model.perform(.switch)
        #expect(model.error == .signedOut)
        #expect(model.error?.message == nil)
    }

    // Edge: back from the background, or opened while paused on another device.
    @Test func reloadPicksUpAPauseMadeElsewhere() async {
        let (_, model) = await runningModel()
        let paused = session(left: 3, side: .left, startedAt: nil, paused: true)
        backend.state.withLock { $0.session = paused }
        await model.reload()
        #expect(running(model) == paused)
    }

    @Test func reloadAfterAFinishElsewhereGoesBackToToday() async {
        let (_, model) = await runningModel()
        backend.state.withLock { $0.session = nil }
        await model.reload()
        #expect(model.phase == .gone)
    }

    @Test func reloadLeavesTheSavedConfirmationAlone() async {
        let (_, model) = await runningModel()
        await model.finish()
        await model.reload()
        guard case .saved = model.phase else { Issue.record("expected saved, got \(model.phase)"); return }
    }
}
