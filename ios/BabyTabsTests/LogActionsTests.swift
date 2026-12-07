import Foundation
import Synchronization
import Testing
@testable import BabyTabs

private let elsa = UUID(uuidString: "11111111-0000-0000-0000-000000000001")!
private let elsaPath = "/api/v1/babies/11111111-0000-0000-0000-000000000001"
private let sleepId = "aaaaaaaa-0000-0000-0000-000000000001"

private let householdJSON = #"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[],"babies":[{"id":"\#(elsa.uuidString.lowercased())","name":"Elsa","birthDate":"2026-07-01","avatarColor":"sage"}],"preferences":{"trackSleep":true,"trackFeed":true,"trackDiaper":true,"trackVitaminD":true,"trackDevelopment":true,"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}}"#

private func iso(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle()) }

/// The backend's state for one baby, enough for the log actions: a sleep that runs or not, a
/// dose, the last bottle. `override` answers the next write to a path instead of the state.
private final class FakeBackend: Sendable {
    struct State {
        var sleepStart: Date?
        var sleepEnd: Date?
        var dose: Date?
        var bottleMl: Int?
        var overrides: [String: Reply] = [:]
    }

    let state = Mutex(State())
    /// Nothing answers while down; `/health/live` answers 200 otherwise.
    let down = Mutex(false)

    func responder(_ request: URLRequest) throws -> Reply? {
        let path = request.url!.path()
        let method = request.httpMethod ?? "GET"
        if down.withLock({ $0 }) { throw URLError(.cannotConnectToHost) }
        if path == "/api/v1/health/live" { return Reply(status: 200) }
        return state.withLock { s in
            if method != "GET", let reply = s.overrides.removeValue(forKey: path) { return reply }
            switch (method, path) {
            case ("GET", "/api/v1/households/current"): return .json(householdJSON)
            case ("GET", "/api/v1/auth/antiforgery"): return .token
            case ("GET", "\(elsaPath)/today"): return .json(todayJSON(s))
            case ("GET", "\(elsaPath)/events"): return .json("[]")
            case ("POST", "\(elsaPath)/sleep/start"):
                s.sleepStart = APIDate.parse("2026-07-30T09:00:00Z")
                s.sleepEnd = nil
                return .json(sleepEvent(s))
            case ("POST", "/api/v1/events/\(sleepId)/sleep/stop"):
                s.sleepEnd = APIDate.parse("2026-07-30T09:45:00Z")
                return .json(sleepEvent(s))
            case ("PATCH", "/api/v1/events/\(sleepId)"):
                let body = try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
                s.sleepStart = (body?["startTime"] as? String).flatMap(APIDate.parse)
                return .json(sleepEvent(s))
            case ("POST", "\(elsaPath)/vitamin-d"):
                s.dose = APIDate.parse("2026-07-30T09:50:00Z")
                return .json(#"{"id":"d1","type":"vitaminD","startTime":"2026-07-30T09:50:00+00:00","endTime":null,"notes":null,"detail":{"kind":"vitaminD","drops":5},"loggedByName":"Ann"}"#)
            case ("POST", "\(elsaPath)/feeds/bottle"):
                let body = try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
                s.bottleMl = body?["amountMl"] as? Int
                return .json(#"{"id":"b1","type":"bottle","startTime":"2026-07-30T09:50:00+00:00","endTime":null,"notes":null,"detail":{"kind":"bottle","amountMl":\#(s.bottleMl ?? 0)},"loggedByName":"Ann"}"#)
            default: return Reply(status: 404)
            }
        }
    }

    private func todayJSON(_ s: State) -> String {
        let sleep = s.sleepStart.map { start in
            #"{"eventId":"\#(sleepId)","isActive":\#(s.sleepEnd == nil),"startedAt":"\#(iso(start))","endedAt":\#(s.sleepEnd.map { "\"\(iso($0))\"" } ?? "null"),"durationMinutes":null}"#
        } ?? "null"
        let dose = s.dose.map { #"{"eventId":"d1","at":"\#(iso($0))","loggedByName":"Ann"}"# } ?? "null"
        let feed = s.bottleMl.map { #"{"kind":"bottle","at":"2026-07-30T09:50:00+00:00","amountMl":\#($0)}"# } ?? "null"
        return #"{"lastSleep":\#(sleep),"lastFeed":\#(feed),"lastDiaper":null,"diaperCounts":{"total":0,"pee":0,"poop":0,"empty":0},"vitaminD":\#(dose)}"#
    }

    private func sleepEvent(_ s: State) -> String {
        let start = s.sleepStart ?? Date(timeIntervalSince1970: 0)
        let minutes = s.sleepEnd.map { Int($0.timeIntervalSince(start) / 60) } ?? 0
        return #"{"id":"\#(sleepId)","type":"sleep","startTime":"\#(iso(start))","endTime":\#(s.sleepEnd.map { "\"\(iso($0))\"" } ?? "null"),"notes":null,"detail":{"kind":"sleep","durationMinutes":\#(minutes),"isActive":\#(s.sleepEnd == nil)},"loggedByName":"Ann"}"#
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogActionsTests {
    private let defaults = UserDefaults(suiteName: "log-\(UUID().uuidString)")!
    private let backend = FakeBackend()
    private let stub: Stub
    /// 12:00 Stockholm on 2026-07-30.
    private let now = APIDate.parse("2026-07-30T10:00:00Z")!

    init() {
        let backend = backend
        stub = Stub { try backend.responder($0) }
    }

    private let connectivity = Connectivity()

    private func loadedStore() async -> TodayStore {
        let session = AppSession(client: stub.client(), language: LanguageSetting(defaults: defaults), defaults: defaults, connectivity: connectivity)
        let now = now
        let store = TodayStore(session: session, defaults: defaults, clock: { now })
        await store.start()
        return store
    }

    private func model(_ store: TodayStore) -> TodayViewModel? {
        guard case .loaded(let model) = store.content else { return nil }
        return model
    }

    private func writes(_ path: String) -> Int {
        stub.requests(to: path).filter { $0.httpMethod != "GET" }.count
    }

    // MARK: Offline and unreachable (I9)

    // AC6
    @Test func offlineDisablesStartingASleepButNotStoppingOne() async {
        let store = await loadedStore()
        connectivity.update(false)
        #expect(store.sleepTileDisabled)
        await store.toggleSleep()
        #expect(writes("\(elsaPath)/sleep/start") == 0)

        connectivity.update(true)
        await store.toggleSleep()
        #expect(model(store)?.runningSleepId == sleepId)
        connectivity.update(false)
        #expect(!store.sleepTileDisabled)
        await store.toggleSleep()
        #expect(writes("/api/v1/events/\(sleepId)/sleep/stop") == 1)
    }

    // AC6
    @Test func offlineDisablesVitaminD() async {
        let store = await loadedStore()
        connectivity.update(false)
        #expect(store.vitaminDTileDisabled)
        await store.logVitaminD()
        #expect(writes("\(elsaPath)/vitamin-d") == 0)
    }

    // AC8
    @Test func connectivityReturningReenablesTheTiles() async {
        let store = await loadedStore()
        connectivity.update(false)
        #expect(store.sleepTileDisabled && store.vitaminDTileDisabled)
        connectivity.update(true)
        #expect(!store.sleepTileDisabled && !store.vitaminDTileDisabled)
        await store.logVitaminD()
        #expect(writes("\(elsaPath)/vitamin-d") == 1)
    }

    // AC10: a write that failed while unreachable is never queued or replayed on recovery.
    @Test func aWriteThatFailedWhileUnreachableIsNotRetriedOnRecovery() async {
        let store = await loadedStore()
        // Fetches the CSRF token, so the dose below reaches the (dead) network.
        await store.toggleSleep()
        backend.down.withLock { $0 = true }
        await store.logVitaminD()
        #expect(store.tileError == .unreachable)
        #expect(writes("\(elsaPath)/vitamin-d") == 1)
        if case .unreachable = store.session.screen {} else { Issue.record("no unreachable screen") }

        backend.down.withLock { $0 = false }
        await UnreachableModel(session: store.session).retry()
        #expect(writes("\(elsaPath)/vitamin-d") == 1)
        #expect(backend.state.withLock { $0.dose } == nil)
    }

    // MARK: Sleep tile (T3)

    @Test func theSleepTileStartsThenStops() async throws {
        let store = await loadedStore()
        await store.toggleSleep()
        #expect(model(store)?.runningSleepId == sleepId)
        #expect(model(store)?.runningSleepStartedAt == APIDate.parse("2026-07-30T09:00:00Z"))
        await store.toggleSleep()
        #expect(model(store)?.runningSleepStartedAt == nil)
        #expect(writes("/api/v1/events/\(sleepId)/sleep/stop") == 1)
        #expect(store.pendingTile == nil && store.tileError == nil)
    }

    // E1 + D1: started elsewhere while Today was stale.
    @Test func startingWhileOneRunsShowsTheMessageAndTheRunningSleep() async {
        let store = await loadedStore()
        backend.state.withLock {
            $0.sleepStart = APIDate.parse("2026-07-30T09:30:00Z")
            $0.overrides["\(elsaPath)/sleep/start"] = .problem(status: 409, detail: "An active sleep session already exists for this baby.")
        }
        await store.toggleSleep()
        #expect(store.tileError == .sleepAlreadyRunning)
        #expect(model(store)?.runningSleepStartedAt == APIDate.parse("2026-07-30T09:30:00Z"))
    }

    // E2 / E3 from the tile.
    @Test func stoppingAStoppedOrDeletedSleepShowsItsMessage() async {
        backend.state.withLock { $0.sleepStart = APIDate.parse("2026-07-30T09:00:00Z") }
        let store = await loadedStore()
        backend.state.withLock {
            $0.sleepEnd = APIDate.parse("2026-07-30T09:20:00Z")
            $0.overrides["/api/v1/events/\(sleepId)/sleep/stop"] = .problem(status: 409)
        }
        await store.toggleSleep()
        #expect(store.tileError == .sleepAlreadyStopped)
        #expect(model(store)?.runningSleepStartedAt == nil)

        backend.state.withLock { $0 = FakeBackend.State(sleepStart: APIDate.parse("2026-07-30T09:30:00Z")) }
        await store.refresh()
        backend.state.withLock {
            $0.sleepStart = nil
            $0.overrides["/api/v1/events/\(sleepId)/sleep/stop"] = .problem(status: 404)
        }
        await store.toggleSleep()
        #expect(store.tileError == .sleepGone)
    }

    @Test func aNewTileActionClearsThePreviousMessage() async {
        let store = await loadedStore()
        backend.state.withLock { $0.overrides["\(elsaPath)/sleep/start"] = .problem(status: 503) }
        await store.toggleSleep()
        #expect(store.tileError == .failed(status: 503))
        await store.toggleSleep()
        #expect(store.tileError == nil)
        #expect(model(store)?.runningSleepStartedAt != nil)
    }

    // Review L1: a later save elsewhere must not leave the old tile message on Today.
    @Test func aSuccessfulSaveClearsTheTileMessage() async {
        let store = await loadedStore()
        backend.state.withLock {
            $0.sleepStart = APIDate.parse("2026-07-30T09:30:00Z")
            $0.overrides["\(elsaPath)/sleep/start"] = .problem(status: 409)
        }
        await store.toggleSleep()
        #expect(store.tileError == .sleepAlreadyRunning)
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        await screen.stop()
        #expect(store.tileError == nil)

        backend.state.withLock { $0.overrides["\(elsaPath)/vitamin-d"] = .problem(status: 500) }
        await store.logVitaminD()
        #expect(store.tileError == .failed(status: 500))
        let save = SaveModel<Int>()
        await save.save(store) { session, baby throws(FlowError) in
            _ = try await session.logBottle(babyId: baby, amountMl: 90)
            return 90
        }
        #expect(store.tileError == nil)
    }

    // MARK: Running-sleep screen (T3)

    @Test func theScreenReturnsToTodayWithNoRunningSleep() async {
        let store = await loadedStore()
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        #expect(screen.phase == .gone)
    }

    @Test func theScreenReReadsTodayOnOpen() async {
        let store = await loadedStore()
        // Started elsewhere after Today loaded.
        backend.state.withLock { $0.sleepStart = APIDate.parse("2026-07-30T09:10:00Z") }
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        #expect(screen.phase == .running(id: sleepId, startedAt: APIDate.parse("2026-07-30T09:10:00Z")!))
    }

    @Test func aFutureStartIsCaughtBeforeSending() async {
        backend.state.withLock { $0.sleepStart = APIDate.parse("2026-07-30T09:00:00Z") }
        let store = await loadedStore()
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        screen.openEditor()
        screen.editingStart = now.addingTimeInterval(5 * 60)
        await screen.saveStart()
        #expect(screen.error == .startInFuture)
        #expect(screen.editingStart != nil)
        #expect(writes("/api/v1/events/\(sleepId)") == 0)
    }

    @Test func savingAStartSendsTheMinuteAndClosesTheEditor() async throws {
        backend.state.withLock { $0.sleepStart = APIDate.parse("2026-07-30T09:00:00Z") }
        let store = await loadedStore()
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        screen.openEditor()
        #expect(screen.editingStart == APIDate.parse("2026-07-30T09:00:00Z"))
        screen.editingStart = APIDate.parse("2026-07-30T09:30:42Z")
        await screen.saveStart()
        #expect(screen.error == nil && screen.editingStart == nil)
        #expect(screen.phase == .running(id: sleepId, startedAt: APIDate.parse("2026-07-30T09:30:00Z")!))
        #expect(model(store)?.runningSleepStartedAt == APIDate.parse("2026-07-30T09:30:00Z"))
    }

    // E5
    @Test func aStartBeforeTheBirthDateShowsItsMessage() async {
        backend.state.withLock { $0.sleepStart = APIDate.parse("2026-07-30T09:00:00Z") }
        let store = await loadedStore()
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        screen.openEditor()
        screen.editingStart = APIDate.parse("2026-06-29T09:00:00Z")
        backend.state.withLock {
            $0.overrides["/api/v1/events/\(sleepId)"] = .problem(status: 422, errors: ["startTime": ["startTime must fall between the baby's birth date and today."]])
        }
        await screen.saveStart()
        #expect(screen.error == .startBeforeBirth)
        #expect(screen.editingStart != nil)
        screen.cancelEditor()
        #expect(screen.error == nil && screen.editingStart == nil)
    }

    @Test func stoppingShowsSavedAndRefreshesToday() async {
        backend.state.withLock { $0.sleepStart = APIDate.parse("2026-07-30T09:00:00Z") }
        let store = await loadedStore()
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        await screen.stop()
        #expect(screen.phase == .saved(.init(minutes: 45, startedAt: APIDate.parse("2026-07-30T09:00:00Z")!, endedAt: APIDate.parse("2026-07-30T09:45:00Z")!)))
        #expect(model(store)?.runningSleepStartedAt == nil)
    }

    @Test func theEditorOffersTheRestOfTheStockholmDay() {
        #expect(RunningSleepModel.latestPickableStart(now: now) == APIDate.parse("2026-07-30T21:59:59Z"))
        // 00:30 Stockholm is still the 30th.
        #expect(RunningSleepModel.latestPickableStart(now: APIDate.parse("2026-07-29T22:30:00Z")!) == APIDate.parse("2026-07-30T21:59:59Z"))
    }

    @Test func stopWaitsForTheEditorToClose() async {
        backend.state.withLock { $0.sleepStart = APIDate.parse("2026-07-30T09:00:00Z") }
        let store = await loadedStore()
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        screen.openEditor()
        await screen.stop()
        #expect(writes("/api/v1/events/\(sleepId)/sleep/stop") == 0)
    }

    // E3 on the screen: the screen stays, with the message.
    @Test func stoppingADeletedSleepShowsItsMessage() async {
        backend.state.withLock { $0.sleepStart = APIDate.parse("2026-07-30T09:00:00Z") }
        let store = await loadedStore()
        let screen = RunningSleepModel(store: store, clock: { [now] in now })
        await screen.load()
        backend.state.withLock {
            $0.sleepStart = nil
            $0.overrides["/api/v1/events/\(sleepId)/sleep/stop"] = .problem(status: 404)
        }
        await screen.stop()
        #expect(screen.error == .sleepGone)
        #expect(!screen.pending)
        #expect(model(store)?.runningSleepStartedAt == nil)
    }

    // MARK: Bottle (T4)

    @Test func bottleAmountRules() {
        #expect(BottleRules.amount(preset: nil, customOpen: false, customText: "") == nil)
        #expect(BottleRules.amount(preset: 90, customOpen: false, customText: "") == 90)
        #expect(BottleRules.amount(preset: nil, customOpen: true, customText: "") == nil)
        #expect(BottleRules.amount(preset: nil, customOpen: true, customText: "0") == nil)
        #expect(BottleRules.amount(preset: nil, customOpen: true, customText: "135") == 135)
        #expect(BottleRules.sanitize("1.5") == "15")
        #expect(BottleRules.sanitize("12a345") == "1234")
        #expect(BottleRules.sanitize("٣٤") == "")
    }

    @Test func savingShowsSavedAndRefreshesToday() async {
        let store = await loadedStore()
        let save = SaveModel<Int>()
        await save.save(store) { session, baby throws(FlowError) in
            _ = try await session.logBottle(babyId: baby, amountMl: 90)
            return 90
        }
        #expect(save.saved == 90 && save.error == nil && !save.pending)
        #expect(model(store)?.lastFeed?.detail == .bottle(amountMl: 90))
    }

    @Test func aFailedSaveShowsItsMessageAndStays() async {
        let store = await loadedStore()
        backend.state.withLock { $0.overrides["\(elsaPath)/feeds/bottle"] = .problem(status: 422, errors: ["amountMl": ["amountMl must be greater than 0."]]) }
        let save = SaveModel<Int>()
        await save.save(store) { session, baby throws(FlowError) in
            _ = try await session.logBottle(babyId: baby, amountMl: 0)
            return 0
        }
        #expect(save.saved == nil && save.error == .amountTooSmall && !save.pending)
    }

    // MARK: Diaper (T5)

    @Test func diaperNoteIsTrimmedAndOnlySentWhenOpen() {
        #expect(DiaperRules.note("  test note \n", open: true) == "test note")
        #expect(DiaperRules.note("   ", open: true) == nil)
        #expect(DiaperRules.note("test", open: false) == nil)
        #expect(DiaperRules.note("🍼 åäö", open: true) == "🍼 åäö")
    }

    // MARK: Vitamin D (T6)

    @Test func theVitaminDTileLogsTheDose() async {
        let store = await loadedStore()
        await store.logVitaminD()
        #expect(model(store)?.vitaminD?.loggedByName == "Ann")
        #expect(store.tileError == nil && store.pendingTile == nil)
    }

    // E7: logged elsewhere.
    @Test func anAlreadyLoggedDoseRefreshesWithoutAMessage() async {
        let store = await loadedStore()
        backend.state.withLock {
            $0.dose = APIDate.parse("2026-07-30T08:00:00Z")
            $0.overrides["\(elsaPath)/vitamin-d"] = .problem(status: 409)
        }
        await store.logVitaminD()
        #expect(store.tileError == nil)
        #expect(model(store)?.vitaminD?.at == APIDate.parse("2026-07-30T08:00:00Z"))
    }

    @Test func otherVitaminDFailuresShowTheirMessage() async {
        let store = await loadedStore()
        backend.state.withLock { $0.overrides["\(elsaPath)/vitamin-d"] = .problem(status: 500) }
        await store.logVitaminD()
        #expect(store.tileError == .failed(status: 500))
        #expect(model(store)?.vitaminD == nil)
    }

    @Test func anUnreachableServerSaysSo() async {
        let store = await loadedStore()
        let save = SaveModel<Int>()
        await save.save(store) { _, _ throws(FlowError) in throw FlowError.general(APIError.unreachable(.notConnectedToInternet)) }
        #expect(save.error == .unreachable)
        #expect(save.error?.message != nil)
    }
}
