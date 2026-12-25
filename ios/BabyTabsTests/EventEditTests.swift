import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct EventEditTests {
    private let baseNow = APIDate.parse("2026-07-30T10:00:00Z")!

    @Test func editsBottleAmountAndNotesAndRefreshesToday() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let created = try env.store.logBottle(babyId: baby.id, amountMl: 60, notes: "Warm")

        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()

        let draft = try #require(EventDraft(created))
        #expect(!draft.canSave)

        let model = EventEditModel(store: todayStore, draft: draft)
        model.draft.fields = .bottle(preset: 120, customOpen: false, customText: "")
        model.draft.note = ""
        #expect(model.canSave)

        await model.save()
        #expect(model.finished)
        #expect(model.error == nil)
        let updated = try #require(todayStore.event(id: created.id))
        #expect(updated.detail == .bottle(amountMl: 120))
        #expect(updated.notes == nil)
    }

    @Test func editsDiaperAndDeletesEvent() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let created = try env.store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small)

        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()

        let draft = try #require(EventDraft(created))
        let model = EventEditModel(store: todayStore, draft: draft)
        model.draft.fields = .diaper(DiaperOption(type: .empty, size: nil))
        await model.save()
        #expect(model.finished)
        #expect(todayStore.event(id: created.id)?.detail == .diaper(.empty, size: nil))

        let reloaded = try #require(todayStore.event(id: created.id))
        let deleteDraft = try #require(EventDraft(reloaded))
        let deleteModel = EventEditModel(store: todayStore, draft: deleteDraft)
        await deleteModel.delete()
        #expect(deleteModel.finished)
        #expect(todayStore.dayEvents.isEmpty)
    }

    /// SWF-172 AC2: a changed time alone moves a bottle within the day, then to another day, and the
    /// last feed and the day's total follow.
    @Test func movesABottleInTheTimelineAndToAnotherDay() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let first = try env.store.logBottle(
            babyId: baby.id, amountMl: 60, fedAt: baseNow.addingTimeInterval(-2 * 3600))
        let second = try env.store.logBottle(babyId: baby.id, amountMl: 90)
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()
        func today() throws -> TodayViewModel {
            guard case .loaded(let model) = todayStore.content else { throw CancellationError() }
            return model
        }
        #expect(try today().events.map(\.id) == [second.id, first.id])

        func move(to time: Date) async throws {
            let event = try #require(todayStore.event(id: second.id))
            let model = EventEditModel(store: todayStore, draft: try #require(EventDraft(event)))
            model.draft.time = time
            #expect(model.canSave)
            await model.save()
            #expect(model.finished && model.error == nil)
        }
        let earlier = baseNow.addingTimeInterval(-3 * 3600)
        try await move(to: earlier)
        #expect(todayStore.event(id: second.id)?.endTime == earlier)
        #expect(try today().events.map(\.id) == [first.id, second.id])
        #expect(try today().lastFeed?.at == first.startTime)

        let yesterday = baseNow.addingTimeInterval(-24 * 3600)
        try await move(to: yesterday)
        #expect(try today().events.map(\.id) == [first.id])
        #expect(TodayRules.buildDailyTotals(try today().events, now: baseNow, fetchedAt: baseNow).bottleMl == 60)
        #expect(try env.store.events(babyId: baby.id, date: "2026-07-29").map(\.id) == [second.id])
    }

    /// SWF-172 AC2: the last diaper and the day's counts follow a moved diaper.
    @Test func movesADiaperToAnotherDay() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let created = try env.store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small)
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()
        let model = EventEditModel(store: todayStore, draft: try #require(EventDraft(created)))
        let yesterday = baseNow.addingTimeInterval(-24 * 3600)
        model.draft.time = yesterday
        await model.save()
        guard case .loaded(let today) = todayStore.content else { throw CancellationError() }
        #expect(today.diaperCounts.total == 0)
        #expect(today.lastDiaper?.at == nil || today.lastDiaper?.at == yesterday)
        #expect(try env.store.events(babyId: baby.id, date: "2026-07-29").map(\.id) == [created.id])
    }

    /// SWF-172 AC5: a side dated outside the baby's days gets readable copy, not the store's own text.
    @Test func sidesOutsideTheBabysDaysShowTheTimeErrors() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let started = try env.store.startBreast(babyId: baby.id, side: .left)
        _ = try env.store.finishBreast(eventId: try #require(UUID(uuidString: started.eventId)))
        for (day, expected) in [(2.0, FlowError.timeInFuture), (-90, .timeBeforeBirth)] {
            let at = baseNow.addingTimeInterval(day * 86_400)
            await #expect(throws: expected) {
                try await env.session.editEvent(
                    eventId: started.eventId,
                    EventEdit(segments: [BreastSegment(side: .left, startedAt: at, endedAt: at)]))
            }
        }
    }

    @Test func rejectsSleepEndingBeforeStart() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let start = baseNow.addingTimeInterval(-3600)
        let end = baseNow.addingTimeInterval(-1800)
        let stored = StoredEvent(
            babyId: baby.id, type: LocalEventType.sleep.rawValue,
            startTime: start, endTime: end, createdAt: start, updatedAt: end, dataJSON: "{}"
        )
        env.store.context.insert(stored)
        try env.store.context.save()

        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()
        let ev = try #require(todayStore.dayEvents.first)
        let draft = try #require(EventDraft(ev))
        let model = EventEditModel(store: todayStore, draft: draft)
        model.draft.fields = .sleep(start: end, end: start)
        await model.save()

        #expect(!model.finished)
        #expect(model.error == .endBeforeStart)
    }

    /// SWF-71 AC4: Edit sleep's Night toggle saves the call; Today's totals follow.
    @Test func editSleepMarksItNight() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        // 06:00–07:00 Stockholm: a nap by the rule.
        let created = try env.store.logCompletedSleep(
            babyId: baby.id, startTime: APIDate.parse("2026-07-30T04:00:00Z")!,
            endTime: APIDate.parse("2026-07-30T05:00:00Z")!, notes: nil)
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()
        guard case .loaded(let before) = todayStore.content else { throw CancellationError() }
        #expect(TodayRules.buildDailyTotals(before.events, now: baseNow, fetchedAt: baseNow).napCount == 1)

        var draft = try #require(EventDraft(created))
        #expect(draft.sleepKind == nil && !draft.canSave)
        draft.sleepKind = .night
        #expect(draft.edit == EventEdit(sleepKind: .night))
        let model = EventEditModel(store: todayStore, draft: draft)
        await model.save()
        #expect(model.error == nil)
        #expect(todayStore.event(id: created.id)?.sleepKind == .night)
        guard case .loaded(let after) = todayStore.content else { throw CancellationError() }
        let totals = TodayRules.buildDailyTotals(after.events, now: baseNow, fetchedAt: baseNow)
        #expect(totals.napCount == 0 && totals.nightMinutes == 60)
    }

    @Test func vitaminDAndActiveSessionsHaveNoEditDraft() {
        let vitD = EventResponse(id: "1", startTime: baseNow, endTime: baseNow, detail: .vitaminD(drops: 5))
        let activeSleep = EventResponse(
            id: "2", startTime: baseNow, endTime: nil, detail: .sleep(durationMinutes: 0, isActive: true))
        let activeBreast = EventResponse(
            id: "3", startTime: baseNow, endTime: nil,
            detail: .breastfeed(durationMinutes: 0, leftMinutes: 0, rightMinutes: 0, isActive: true))
        #expect(EventDraft(vitD) == nil)
        #expect(EventDraft(activeSleep) == nil)
        #expect(EventDraft(activeBreast) == nil)
    }
}
