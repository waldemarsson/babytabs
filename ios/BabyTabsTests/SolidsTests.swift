import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import SwiftUI
import Testing

@testable import BabyTabs

/// SWF-220: solids in the store, on Today, in Edit and in iCloud.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SolidsTests {
    private let now = APIDate.parse("2026-07-30T10:00:00Z")!
    private let en = TodayFormat(language: "en")
    private let sv = TodayFormat(language: "sv")

    private func stored(_ env: LocalTestEnv, _ id: String) throws -> StoredEvent {
        let id = try #require(UUID(uuidString: id))
        return try #require(
            try env.store.context.fetch(FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == id })).first)
    }

    private func today(_ env: LocalTestEnv) async throws -> (store: TodayStore, model: TodayViewModel) {
        let today = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await today.start()
        guard case .loaded(let model) = today.content else { throw CancellationError() }
        return (today, model)
    }

    private func timeline(_ model: TodayViewModel, _ format: TodayFormat) -> [TimelineRow] {
        format.timelineRows(model, now: now, today: "2026-07-30", predicted: nil, nightWindow: .default)
    }

    private func feedRow(_ model: TodayViewModel, _ format: TodayFormat) throws -> StatusRow {
        try #require(
            format.statusRows(model, preferences: .default, isToday: true, now: now, nightWindow: .default)
                .first { $0.kind == .feed })
    }

    // MARK: Store

    @Test func solidsAreStoredAsOneMomentWithTheirSize() throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        let event = try stored(env, env.store.logSolids(babyId: baby.id, size: .taste).id)
        #expect(event.type == "solids" && event.dataJSON == #"{"size":"taste"}"#)
        #expect(event.startTime == now && event.endTime == now && event.loggedByName == "Alex")
    }

    /// AC2, AC7: the same limits when logged and when moved.
    @Test func timesStayBetweenBirthDateAndNow() throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let birth = try AppTimeZone.dayRange("2026-06-01").start
        let logged = try #require(UUID(uuidString: env.store.logSolids(babyId: baby.id, size: .small).id))
        let writes: [(Date) throws -> EventResponse] = [
            { try env.store.logSolids(babyId: baby.id, size: .small, fedAt: $0) },
            { try env.store.editEvent(eventId: logged, patch: EventEditPatch(startTime: $0)) },
        ]
        for write in writes {
            for allowed in [now, birth] {
                let saved = try write(allowed)
                #expect(saved.startTime == allowed && saved.endTime == allowed)
            }
            #expect(throws: LocalStoreError.validation(field: "time", message: "time must not be in the future.")) {
                try write(now.addingTimeInterval(60))
            }
            #expect(
                throws: LocalStoreError.validation(field: "time", message: "time must not be before the birth date.")
            ) { try write(birth.addingTimeInterval(-60)) }
        }
    }

    @Test func anotherKindsFieldsAreRejected() throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        let solids = try #require(UUID(uuidString: env.store.logSolids(babyId: baby.id, size: .small).id))
        let bottle = try #require(UUID(uuidString: env.store.logBottle(babyId: baby.id, amountMl: 60).id))
        #expect(throws: LocalStoreError.self) {
            try env.store.editEvent(eventId: solids, patch: EventEditPatch(amountMl: 60))
        }
        #expect(throws: LocalStoreError.self) {
            try env.store.editEvent(eventId: bottle, patch: EventEditPatch(solidsSize: .large))
        }
    }

    // MARK: Edit

    @Test func sizeTimeAndNoteAreEditedAndTheEventDeleted() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        let id = try env.store.logSolids(babyId: baby.id, size: .taste).id
        let (today, _) = try await today(env)
        var draft = try #require(today.event(id: id).flatMap(EventDraft.init))
        let earlier = now.addingTimeInterval(-3600)
        draft.fields = .solids(.large)
        draft.time = earlier
        draft.note = " Banana "
        let model = EventEditModel(store: today, draft: draft)
        await model.save()
        #expect(model.finished && model.error == nil)
        let saved = try #require(today.event(id: id))
        #expect(saved.detail == .solids(size: .large) && saved.notes == "Banana")
        #expect(saved.startTime == earlier && saved.endTime == earlier)

        let delete = EventEditModel(store: today, draft: try #require(EventDraft(saved)))
        await delete.delete()
        #expect(delete.finished && today.event(id: id) == nil)
    }

    /// A newer version's size survives an edit of the rest.
    @Test func anUnknownSizeIsKeptWhenTheRestIsEdited() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        let json = #"{"size":"huge"}"#
        let event = StoredEvent(
            babyId: baby.id, type: "solids", startTime: now, endTime: now, createdAt: now, updatedAt: now,
            dataJSON: json)
        env.store.context.insert(event)
        try env.store.context.save()
        let (today, model) = try await today(env)
        #expect(timeline(model, en).map(\.text) == ["Solids"] && timeline(model, sv).map(\.text) == ["Mat"])
        #expect(try feedRow(model, en).detail == "Solids")
        var draft = try #require(today.dayEvents.first.flatMap(EventDraft.init))
        draft.note = "Soup"
        draft.time = now.addingTimeInterval(-600)
        await EventEditModel(store: today, draft: draft).save()
        #expect(event.notes == "Soup" && event.startTime == now.addingTimeInterval(-600) && event.dataJSON == json)
    }

    // MARK: Today

    /// AC4: only solids show their note.
    @Test func theTimelineSaysTheSizeOverTheNote() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        try env.store.logSolids(babyId: baby.id, size: .large, fedAt: ago(1), notes: "Banana and porridge")
        try env.store.logSolids(babyId: baby.id, size: .small, fedAt: ago(2))
        try env.store.logSolids(babyId: baby.id, size: .taste, fedAt: ago(3))
        try env.store.logBottle(babyId: baby.id, amountMl: 90, fedAt: ago(4), notes: "Warm")
        try env.store.logDiaper(
            babyId: baby.id, pee: true, poop: false, size: .small, changedAt: ago(5), notes: "Rash")
        let model = try await today(env).model
        let rows = timeline(model, en)
        #expect(
            rows.map(\.text) == [
                "Solids, large", "Solids, small", "Solids, taste", "Bottle, 90 ml", "Diaper, pee, small",
            ])
        #expect(rows.map(\.subline) == ["Banana and porridge", nil, nil, nil, nil])
        #expect(rows[0].kind == .solids && rows[0].time == "11:59")
        #expect(timeline(model, sv).prefix(3).map(\.text) == ["Mat, stor", "Mat, liten", "Mat, smakportion"])
    }

    /// AC5: the zero parts are left out.
    @Test func theTotalAddsPortions() {
        func total(_ ml: Int, _ minutes: Int, _ portions: Int) -> [String?] {
            let totals = DailyTotals(breastfeedMinutes: minutes, bottleMl: ml, solidsCount: portions)
            return [en.feedTotal(totals), sv.feedTotal(totals)]
        }
        #expect(total(120, 18, 2) == ["120 ml, 18 min, 2 portions", "120 ml, 18 min, 2 portioner"])
        #expect(total(0, 0, 1) == ["1 portion", "1 portion"])
        #expect(total(0, 18, 2) == ["18 min, 2 portions", "18 min, 2 portioner"])
        #expect(total(120, 0, 1) == ["120 ml, 1 portion", "120 ml, 1 portion"])
        #expect(total(0, 0, 0) == [nil, nil])
    }

    /// AC6, and the running breastfeed that comes first.
    @Test func theFeedRowSaysSolidsWhenTheyEndedLast() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        try env.store.logBottle(babyId: baby.id, amountMl: 120, fedAt: now.addingTimeInterval(-3 * 3600))
        try env.store.logSolids(babyId: baby.id, size: .large, fedAt: now.addingTimeInterval(-35 * 60))
        let model = try await today(env).model
        #expect(
            try feedRow(model, en)
                == StatusRow(
                    kind: .feed, title: "Fed 35 min ago", detail: "Solids, large",
                    total: TileStatus(value: "2 feeds", meta: "120 ml, 1 portion"), icon: .solids))
        #expect(try feedRow(model, sv).detail == "Mat, stor")

        _ = try env.store.startBreast(babyId: baby.id, side: .left)
        try env.store.logSolids(babyId: baby.id, size: .small)
        let feeding = try feedRow(try await today(env).model, en)
        #expect(feeding.title == "Feeding now" && feeding.icon == .breastfeed && feeding.running)
    }

    // MARK: Feed sheet

    /// AC1–AC3: one tap saves with the picked time and the trimmed note, once.
    @Test func aTapSavesSolidsWithTimeAndNote() async throws {
        let env = try LocalTestEnv(now: { now })
        try env.seedBaby()
        let (today, _) = try await today(env)
        let model = LogFeedModel(store: today)
        model.note = "  Banana  "
        let picked = now.addingTimeInterval(-1800)
        async let first: Void = model.log(.solids(.large), at: picked)
        async let second: Void = model.log(.solids(.small), at: picked)
        _ = await (first, second)
        #expect(model.saved == .solids(.large) && model.error == nil)
        #expect(today.dayEvents.count == 1)
        let event = try #require(today.dayEvents.first)
        #expect(event.detail == .solids(size: .large) && event.startTime == picked && event.notes == "Banana")
        #expect(en.savedSolids(.large, now: now) == "Large · just now")
        #expect(sv.savedSolids(.taste, at: picked, now: now) == "Smakportion · 11:30")
    }

    @Test func aFutureTimeIsRefusedWithItsReason() async throws {
        let env = try LocalTestEnv(now: { now })
        try env.seedBaby()
        let (today, _) = try await today(env)
        let model = LogFeedModel(store: today)
        await model.log(.solids(.small), at: now.addingTimeInterval(3600))
        #expect(model.error == .timeInFuture && model.saved == nil && today.dayEvents.isEmpty)
        await model.log(.solids(.small), at: now.addingTimeInterval(-400 * 86_400))
        #expect(model.error == .timeBeforeBirth && !model.isBusy)
    }

    /// AC3: the note goes with a bottle and a started breastfeed too, and stays through Finish; blank is none.
    @Test(arguments: [("  Warm ", "Warm"), (" \n ", nil)] as [(String, String?)])
    func theNoteGoesWithABottleAndABreastfeed(typed: String, saved: String?) async throws {
        let env = try LocalTestEnv(now: { now })
        try env.seedBaby()
        let (today, _) = try await today(env)
        let bottle = LogFeedModel(store: today)
        bottle.note = typed
        await bottle.log(.bottle(90), at: nil)
        #expect(today.dayEvents.map(\.notes) == [saved])

        let breast = LogFeedModel(store: today)
        breast.note = typed
        await breast.start(.left)
        #expect(breast.opensRunning)
        let feed = BreastfeedModel(store: today)
        await feed.load()
        await feed.finish()
        #expect(today.dayEvents.count == 2 && today.dayEvents.allSatisfy { $0.notes == saved })
    }

    // MARK: Types on this iPhone

    /// AC8, AC11.
    @Test func everyTypeIsOnUntilTurnedOffAndTheLastOneStays() throws {
        let env = try LocalTestEnv()
        let profile = env.profile
        #expect(profile.shownFeedTypes == Set(FeedType.allCases))
        profile.setShowsFeedType(.bottle, false)
        #expect(LocalProfileStore(defaults: env.defaults).shownFeedTypes == [.breast, .solids])
        profile.setShowsFeedType(.breast, false)
        profile.setShowsFeedType(.solids, false)
        #expect(profile.shownFeedTypes == [.solids])
        #expect(LocalProfileStore(defaults: env.defaults).shownFeedTypes == [.solids])
        profile.setShowsFeedType(.bottle, true)
        #expect(LocalProfileStore(defaults: env.defaults).shownFeedTypes == [.bottle, .solids])
    }

    @Test func turningFeedOffAndOnKeepsTheTypes() throws {
        let env = try LocalTestEnv()
        try env.seedBaby()
        env.profile.setShowsFeedType(.bottle, false)
        for tracked in [false, true] {
            var preferences = HouseholdPreferences.default
            preferences.trackFeed = tracked
            try env.store.updatePreferences(preferences)
        }
        #expect(env.profile.shownFeedTypes == [.breast, .solids])
    }

    /// AC10: Today is the same whatever this iPhone shows in the Feed sheet.
    @Test func hiddenTypesStayOnTodayInTheTotalsAndEditable() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        try env.store.logBottle(babyId: baby.id, amountMl: 90)
        try env.store.logSolids(babyId: baby.id, size: .large)
        let before = try await today(env).model
        env.profile.setShowsFeedType(.bottle, false)
        env.profile.setShowsFeedType(.solids, false)
        let (after, model) = try await today(env)
        #expect(timeline(model, en) == timeline(before, en) && timeline(model, en).count == 2)
        #expect(try feedRow(model, en) == feedRow(before, en))
        #expect(try feedRow(model, en).total == TileStatus(value: "2 feeds", meta: "90 ml, 1 portion"))
        #expect(after.dayEvents.allSatisfy { EventDraft($0) != nil })
    }

    /// AC10: with the breast hidden, the Feed sheet still finds a breastfeed started on another iPhone, whose
    /// drawer takes its handed-over session.
    @Test func theSheetOpensABreastfeedStartedElsewhereWithTheBreastHidden() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        env.profile.setShowsFeedType(.breast, false)
        let (today, model) = try await today(env)
        #expect(model.activeBreastfeed == nil)
        let started = try env.store.startBreast(babyId: baby.id, side: .left)
        // Only the drawer takes this.
        today.stashStartedBreastSession(started)

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: FeedSheet(store: today, format: en))
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<200 where today.startedBreastSession != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(today.startedBreastSession == nil)
    }

    // MARK: iCloud

    /// AC12.
    @Test func solidsSurviveTheRecordRoundTrip() throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby()
        let picked = now.addingTimeInterval(-1800)
        let event = try stored(
            env, env.store.logSolids(babyId: baby.id, size: .large, fedAt: picked, notes: "Banana").id)
        let record = CloudRecordMapper.record(for: event, zoneID: CKRecordZone.ID(zoneName: "household-test"))
        let other = LocalStore(container: try LocalModelContainer.make(inMemory: true), now: { now })
        try CloudRecordMapper.apply(record, scope: .private, to: other.context)
        let copy = try #require(try other.context.fetch(FetchDescriptor<StoredEvent>()).first)
        #expect(copy.type == "solids" && copy.dataJSON == #"{"size":"large"}"#)
        let mapped = other.mapEventResponse(copy, now: now)
        #expect(mapped.detail == .solids(size: .large) && mapped.notes == "Banana")
        #expect(mapped.startTime == picked && mapped.endTime == picked)
    }
}
