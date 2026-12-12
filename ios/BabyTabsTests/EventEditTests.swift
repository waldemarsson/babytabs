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
        #expect(model.error != nil)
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
