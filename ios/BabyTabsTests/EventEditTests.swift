import Foundation
import Synchronization
import Testing
@testable import BabyTabs

private let elsa = UUID(uuidString: "11111111-0000-0000-0000-000000000001")!
private let elsaPath = "/api/v1/babies/11111111-0000-0000-0000-000000000001"
private let householdJSON = #"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[],"babies":[{"id":"\#(elsa.uuidString.lowercased())","name":"Elsa","birthDate":"2026-07-01","avatarColor":"sage"}],"preferences":{"trackSleep":true,"trackFeed":true,"trackDiaper":true,"trackVitaminD":true,"trackDevelopment":true,"vitaminDWarningEnabled":true,"vitaminDWarningHour":12}}"#
private let todayJSON = #"{"lastSleep":null,"lastFeed":null,"lastDiaper":null,"diaperCounts":{"total":1,"pee":1,"poop":0,"empty":0},"vitaminD":null}"#

private func d(_ value: String) -> Date { APIDate.parse(value)! }

private func event(_ id: String, _ type: String, start: String = "2026-07-30T08:00:00Z", end: String? = "2026-07-30T08:00:00Z", notes: String? = nil, _ detail: String) -> String {
    #"{"id":"\#(id)","type":"\#(type)","startTime":"\#(start)","endTime":\#(end.map { "\"\($0)\"" } ?? "null"),"notes":\#(notes.map { "\"\($0)\"" } ?? "null"),"detail":\#(detail),"loggedByName":"Ann"}"#
}

private let bottle = event("b1", "bottle", notes: "warm", #"{"kind":"bottle","amountMl":90}"#)
private let customBottle = event("b2", "bottle", #"{"kind":"bottle","amountMl":75}"#)
private let diaper = event("d1", "diaper", #"{"kind":"diaper","diaperType":"pee","size":"small"}"#)
private let sleep = event("s1", "sleep", start: "2026-07-30T06:00:00Z", end: "2026-07-30T07:30:00Z", #"{"kind":"sleep","durationMinutes":90,"isActive":false}"#)
private let runningSleep = event("s2", "sleep", start: "2026-07-30T09:00:00Z", end: nil, #"{"kind":"sleep","durationMinutes":10,"isActive":true}"#)
private let breastfeed = event("f1", "breast", start: "2026-07-30T05:00:00Z", end: "2026-07-30T05:35:00Z", notes: "sleepy", #"{"kind":"breastfeed","durationMinutes":30,"leftMinutes":15,"rightMinutes":15,"isActive":false,"segments":[{"side":"left","startedAt":"2026-07-30T05:00:00.5Z","endedAt":"2026-07-30T05:15:00Z"},{"side":"right","startedAt":"2026-07-30T05:20:00Z","endedAt":"2026-07-30T05:35:00Z"}]}"#)
private let vitaminD = event("v1", "vitaminD", #"{"kind":"vitaminD","drops":5}"#)

private func response(_ json: String) -> EventResponse {
    try! APIClient.jsonDecoder.decode(EventResponse.self, from: Data(json.utf8))
}

/// The events of one day; PATCH answers with the event as stored, DELETE removes it.
/// `override` answers the next write to a path instead.
private final class FakeBackend: Sendable {
    struct State {
        var events = [bottle, customBottle, diaper, sleep, breastfeed, vitaminD]
        var overrides: [String: Reply] = [:]
    }

    let state = Mutex(State())

    func responder(_ request: URLRequest) throws -> Reply? {
        let path = request.url!.path()
        let method = request.httpMethod ?? "GET"
        return state.withLock { s in
            if method != "GET", let reply = s.overrides.removeValue(forKey: path) { return reply }
            switch (method, path) {
            case ("GET", "/api/v1/households/current"): return .json(householdJSON)
            case ("GET", "/api/v1/auth/antiforgery"): return .token
            case ("GET", "\(elsaPath)/today"): return .json(todayJSON)
            case ("GET", "\(elsaPath)/events"): return .json("[" + s.events.joined(separator: ",") + "]")
            default: break
            }
            guard path.hasPrefix("/api/v1/events/") else { return Reply(status: 404) }
            let id = String(path.dropFirst("/api/v1/events/".count))
            guard let index = s.events.firstIndex(where: { $0.contains(#""id":"\#(id)""#) }) else { return .problem(status: 404) }
            switch method {
            case "DELETE":
                s.events.remove(at: index)
                return Reply(status: 204)
            case "PATCH":
                return .json(s.events[index])
            default:
                return Reply(status: 405)
            }
        }
    }
}

private func sent(_ request: URLRequest?) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: request?.httpBody ?? Data())) as? [String: Any]
}

// MARK: Drafts

@Suite struct EventDraftTests {
    @Test func eachEditableKindIsPrefilledFromTheEvent() throws {
        #expect(EventDraft(response(bottle))?.fields == .bottle(preset: 90, customOpen: false, customText: ""))
        #expect(EventDraft(response(bottle))?.note == "warm")
        #expect(EventDraft(response(customBottle))?.fields == .bottle(preset: nil, customOpen: true, customText: "75"))
        #expect(EventDraft(response(diaper))?.fields == .diaper(DiaperOption(type: .pee, size: .small)))
        #expect(EventDraft(response(sleep))?.fields == .sleep(start: d("2026-07-30T06:00:00Z"), end: d("2026-07-30T07:30:00Z")))
        let rows = try #require(EventDraft(response(breastfeed))).fields
        #expect(rows == .breastfeed([
            EditableSegment(side: .left, startedAt: d("2026-07-30T05:00:00.5Z"), endedAt: d("2026-07-30T05:15:00Z")),
            EditableSegment(side: .right, startedAt: d("2026-07-30T05:20:00Z"), endedAt: d("2026-07-30T05:35:00Z")),
        ]))
    }

    @Test func vitaminDAndRunningSessionsHaveNoEditSheet() {
        #expect(EventDraft(response(vitaminD)) == nil)
        #expect(EventDraft(response(runningSleep)) == nil)
    }

    @Test func nothingChangedMeansSaveIsDisabled() throws {
        for json in [bottle, customBottle, diaper, sleep, breastfeed] {
            let draft = try #require(EventDraft(response(json)))
            #expect(draft.edit == EventEdit())
            #expect(!draft.canSave)
        }
    }

    @Test func aBottleSendsOnlyItsNewAmount() throws {
        var draft = try #require(EventDraft(response(bottle)))
        draft.fields = .bottle(preset: 120, customOpen: false, customText: "")
        #expect(draft.edit == EventEdit(amountMl: 120))
        draft.fields = .bottle(preset: nil, customOpen: true, customText: "")
        #expect(draft.edit == nil && !draft.canSave)
    }

    @Test func clearingANoteSendsAnEmptyNote() throws {
        var draft = try #require(EventDraft(response(bottle)))
        draft.note = "   "
        #expect(draft.edit == EventEdit(notes: ""))
    }

    @Test func aDiaperTypeChangeSendsPeePoopAndSizeTogether() throws {
        var draft = try #require(EventDraft(response(diaper)))
        draft.fields = .diaper(DiaperOption(type: .both, size: .large))
        #expect(draft.edit == EventEdit(pee: true, poop: true, size: .large))
        draft.fields = .diaper(DiaperOption(type: .empty, size: nil))
        #expect(draft.edit == EventEdit(pee: false, poop: false, size: nil))
    }

    @Test func aSleepSendsOnlyTheTimeThatMoved() throws {
        var draft = try #require(EventDraft(response(sleep)))
        draft.fields = .sleep(start: d("2026-07-30T06:00:00Z"), end: d("2026-07-30T07:45:00Z"))
        #expect(draft.edit == EventEdit(endTime: d("2026-07-30T07:45:00Z")))
    }

    @Test func aBreastfeedSendsItsWholeSegmentListAndNoteOnlyWhenChanged() throws {
        var draft = try #require(EventDraft(response(breastfeed)))
        draft.note = "fussy"
        #expect(draft.edit == EventEdit(notes: "fussy"))
        guard case .breastfeed(var rows) = draft.fields else { Issue.record("not a breastfeed"); return }
        rows[1].side = .left
        draft.fields = .breastfeed(rows)
        // The untouched first row keeps its half second (D3).
        #expect(draft.edit == EventEdit(notes: "fussy", segments: [
            BreastSegment(side: .left, startedAt: d("2026-07-30T05:00:00.5Z"), endedAt: d("2026-07-30T05:15:00Z")),
            BreastSegment(side: .left, startedAt: d("2026-07-30T05:20:00Z"), endedAt: d("2026-07-30T05:35:00Z")),
        ]))
    }

    @Test func aSegmentErrorBlocksSave() throws {
        var draft = try #require(EventDraft(response(breastfeed)))
        guard case .breastfeed(let rows) = draft.fields else { Issue.record("not a breastfeed"); return }
        draft.fields = .breastfeed(BreastfeedSegments.adding(to: rows))
        #expect(draft.segmentError == SegmentValidationError(rule: .incomplete, index: 2))
        #expect(draft.edit == nil && !draft.canSave)
        draft.fields = .breastfeed([])
        #expect(draft.segmentError == SegmentValidationError(rule: .empty))
    }

    @Test func pickedTimesAreOnTheMinute() {
        #expect(EventDraft.minute(d("2026-07-30T06:12:59.9Z")) == d("2026-07-30T06:12:00Z"))
    }
}

// MARK: Save and delete

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct EventEditModelTests {
    private let defaults = UserDefaults(suiteName: "edit-\(UUID().uuidString)")!
    private let backend = FakeBackend()
    private let stub: Stub
    private let now = APIDate.parse("2026-07-30T10:00:00Z")!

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

    private func model(_ store: TodayStore, _ id: String) throws -> EventEditModel {
        let event = try #require(store.event(id: id))
        return EventEditModel(store: store, draft: try #require(EventDraft(event)))
    }

    private func rowIds(_ store: TodayStore) -> [String] {
        guard case .loaded(let model) = store.content else { return [] }
        return model.events.map(\.id)
    }

    private func eventsFetches() -> Int { stub.requests(to: "\(elsaPath)/events").count }

    @Test func theStoreKeepsTheServedEventsForTheSheets() async {
        let store = await loadedStore()
        #expect(store.event(id: "f1")?.segments?.count == 2)
        #expect(store.event(id: "b1")?.notes == "warm")
    }

    @Test func saveSendsThePatchThenRefreshesAndCloses() async throws {
        let store = await loadedStore()
        let edit = try model(store, "b1")
        edit.draft.fields = .bottle(preset: 120, customOpen: false, customText: "")
        let fetches = eventsFetches()
        await edit.save()
        let request = try #require(stub.requests(to: "/api/v1/events/b1").first)
        #expect(request.httpMethod == "PATCH")
        #expect(sent(request).map { Set($0.keys) } == ["amountMl"])
        #expect(edit.finished && edit.error == nil && edit.pending == nil)
        #expect(eventsFetches() == fetches + 1)
    }

    @Test func saveDoesNothingWhileNothingChanged() async throws {
        let store = await loadedStore()
        let edit = try model(store, "d1")
        await edit.save()
        #expect(stub.requests(to: "/api/v1/events/d1").isEmpty)
        #expect(!edit.finished)
    }

    @Test func aServerRejectionShowsItsMessageAndKeepsTheEdits() async throws {
        let store = await loadedStore()
        let edit = try model(store, "f1")
        guard case .breastfeed(var rows) = edit.draft.fields else { Issue.record("not a breastfeed"); return }
        rows[0].startedAt = d("2025-01-01T05:00:00Z")
        edit.draft.fields = .breastfeed(rows)
        backend.state.withLock {
            $0.overrides["/api/v1/events/f1"] = .problem(status: 422, errors: ["segments": ["segments[0] must fall between the baby's birth date and today."]])
        }
        await edit.save()
        #expect(edit.error == .rejected("segments[0] must fall between the baby's birth date and today."))
        #expect(!edit.finished && edit.pending == nil)
        #expect(edit.draft.fields == .breastfeed(rows))
        #expect(edit.canSave)
    }

    @Test func anUnreachableServerKeepsTheSheetForARetry() async throws {
        let store = await loadedStore()
        let edit = try model(store, "s1")
        edit.draft.note = "long one"
        backend.state.withLock { $0.overrides["/api/v1/events/s1"] = .problem(status: 503) }
        await edit.save()
        #expect(edit.error == .failed(status: 503) && !edit.finished)
        await edit.save()
        #expect(edit.finished && edit.error == nil)
        #expect(stub.requests(to: "/api/v1/events/s1").count == 2)
    }

    @Test func savingAnEventDeletedElsewhereJustCloses() async throws {
        let store = await loadedStore()
        let edit = try model(store, "b1")
        edit.draft.note = ""
        backend.state.withLock { _ = $0.events.removeFirst() }
        await edit.save()
        #expect(edit.finished && edit.error == nil)
        #expect(!rowIds(store).contains("b1"))
    }

    @Test func deleteFromTheSheetRemovesTheRow() async throws {
        let store = await loadedStore()
        let edit = try model(store, "d1")
        await edit.delete()
        #expect(stub.requests(to: "/api/v1/events/d1").first?.httpMethod == "DELETE")
        #expect(edit.finished && edit.error == nil)
        #expect(!rowIds(store).contains("d1"))
    }

    @Test func deletingAnEventAlreadyGoneCountsAsDeleted() async throws {
        let store = await loadedStore()
        let edit = try model(store, "d1")
        backend.state.withLock { $0.overrides["/api/v1/events/d1"] = .problem(status: 404) }
        await edit.delete()
        #expect(edit.finished && edit.error == nil)
    }

    // The long-press menu, vitamin D included.
    @Test func theRowMenuDeletesAndRefreshes() async {
        let store = await loadedStore()
        #expect(rowIds(store).contains("v1"))
        await store.deleteEvent(id: "v1")
        #expect(stub.requests(to: "/api/v1/events/v1").first?.httpMethod == "DELETE")
        #expect(!rowIds(store).contains("v1"))
        #expect(store.deleteError == nil && store.deletingEventId == nil)
    }

    @Test func aFailedRowDeleteShowsItsErrorAndKeepsTheRow() async {
        let store = await loadedStore()
        backend.state.withLock { $0.overrides["/api/v1/events/v1"] = .problem(status: 500) }
        await store.deleteEvent(id: "v1")
        #expect(store.deleteError == .failed(status: 500))
        #expect(rowIds(store).contains("v1"))
    }
}
