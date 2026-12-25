import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogActionsTests {
    private let baseNow = APIDate.parse("2026-07-30T10:00:00Z")!

    @Test func runningSleepLoadsEditsStartAndStops() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let started = try env.store.startSleep(babyId: baby.id)

        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()

        let model = RunningSleepModel(store: todayStore, clock: { baseNow })
        await model.load()
        #expect(model.phase == .running(id: started.id, startedAt: baseNow))

        // Reject future start locally
        model.openEditor()
        model.editingStart = baseNow.addingTimeInterval(15 * 60)
        await model.saveStart()
        #expect(model.error == .startInFuture)

        // Edit start to 10 minutes earlier
        let earlier = baseNow.addingTimeInterval(-10 * 60)
        model.editingStart = earlier
        await model.saveStart()
        #expect(model.error == nil)
        #expect(model.editingStart == nil)
        #expect(model.phase == .running(id: started.id, startedAt: earlier))

        // Stop sleep
        await model.stop()
        guard case .saved(let saved) = model.phase else {
            Issue.record("Expected saved phase")
            return
        }
        #expect(saved.minutes == 10)
        #expect(saved.startedAt == earlier)
    }

    @Test func pastSleepDefaultsToTheLastHalfHourOnTheMinute() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        _ = try env.seedBaby(birthDate: "2026-06-01")
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        let model = PastSleepModel(store: todayStore, clock: { baseNow.addingTimeInterval(42) })
        #expect(model.wokeUp == baseNow)
        #expect(model.fellAsleep == baseNow.addingTimeInterval(-30 * 60))
    }

    /// AC1/AC2: a valid past sleep saves with its note and shows in Today; an invalid one shows its
    /// error and writes nothing.
    @Test func pastSleepSavesOrShowsTheRuleItBroke() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()

        let bad = PastSleepModel(store: todayStore, clock: { baseNow })
        bad.wokeUp = baseNow.addingTimeInterval(10 * 60)
        await bad.save()
        #expect(bad.error == .endInFuture && bad.saved == nil)
        #expect(todayStore.dayEvents.isEmpty)

        let model = PastSleepModel(store: todayStore, clock: { baseNow })
        model.note = "  In the pram "
        await model.save()
        #expect(model.error == nil)
        #expect(
            model.saved
                == .init(minutes: 30, startedAt: baseNow.addingTimeInterval(-30 * 60), endedAt: baseNow))
        #expect(todayStore.dayEvents.count == 1)
        #expect(todayStore.dayEvents.first?.notes == "In the pram")
        // SWF-172 AC7: the untouched switch leaves the kind automatic.
        #expect(todayStore.dayEvents.first?.sleepKind == nil)
        _ = baby
    }

    /// SWF-172 AC7: the flipped Night sleep switch is saved, and names the confirmation.
    @Test func pastSleepSavesTheFlippedKind() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        _ = try env.seedBaby(birthDate: "2026-06-01")
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()
        let model = PastSleepModel(store: todayStore, clock: { baseNow })
        model.kind = .night
        await model.save()
        #expect(model.saved?.kind == .night)
        #expect(todayStore.dayEvents.first?.sleepKind == .night)
    }

    /// AC3: `Started 10m ago` starts a running sleep ten minutes back.
    @Test func startSleepMinutesAgoBackdatesTheStart() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        _ = try env.seedBaby(birthDate: "2026-06-01")
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()
        await todayStore.startSleep(minutesAgo: 10)
        guard case .loaded(let model) = todayStore.content else {
            Issue.record("Today did not load")
            return
        }
        #expect(model.runningSleepStartedAt == baseNow.addingTimeInterval(-10 * 60))
    }

    /// AC4: -5m then -10m moves the start back 15 min and persists it; a note typed while running
    /// is on the event after Stop.
    @Test func runningSleepChipsBackdateAndTheNoteSurvivesStop() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let started = try env.store.startSleep(babyId: baby.id)
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()
        let model = RunningSleepModel(store: todayStore, clock: { baseNow })
        await model.load()

        await model.backdate(minutes: 5)
        await model.backdate(minutes: 10)
        let earlier = baseNow.addingTimeInterval(-15 * 60)
        #expect(model.phase == .running(id: started.id, startedAt: earlier))
        #expect(todayStore.event(id: started.id)?.startTime == earlier)

        model.note = "Fell asleep in the pram"
        await model.stop()
        #expect(model.phase == .saved(.init(minutes: 15, startedAt: earlier, endedAt: baseNow)))
        #expect(todayStore.event(id: started.id)?.notes == "Fell asleep in the pram")
    }

    /// F9: closing the sheet (`onDisappear`) saves an edited note without stopping the sleep;
    /// whitespace clears it.
    @Test func runningSleepSavesTheNoteOnDismiss() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let started = try env.store.startSleep(babyId: baby.id)
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()
        func reopened() async -> RunningSleepModel {
            let model = RunningSleepModel(store: todayStore, clock: { baseNow })
            await model.load()
            return model
        }
        let model = await reopened()

        model.note = "  Rocked to sleep \n"
        await model.saveNote()
        #expect(model.error == nil)
        #expect(model.phase == .running(id: started.id, startedAt: baseNow), "still running")
        let again = await reopened()
        #expect(again.phase == .running(id: started.id, startedAt: baseNow))
        #expect(again.note == "Rocked to sleep")

        again.note = "   "
        await again.saveNote()
        #expect(again.error == nil)
        #expect(await reopened().note == "")
    }

    /// A chip that would cross the birth date shows the error and keeps the start.
    @Test func runningSleepChipStopsAtTheBirthDate() async throws {
        let birthMorning = APIDate.parse("2026-06-01T00:05:00+02:00")!
        let env = try LocalTestEnv(now: { birthMorning })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let started = try env.store.startSleep(babyId: baby.id)
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { birthMorning })
        await todayStore.start()
        let model = RunningSleepModel(store: todayStore, clock: { birthMorning })
        await model.load()
        await model.backdate(minutes: 10)
        #expect(model.error == .startBeforeBirth)
        #expect(model.phase == .running(id: started.id, startedAt: birthMorning))
    }

    @Test func runningSleepReturnsGoneWhenNoSleepActive() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        _ = try env.seedBaby(birthDate: "2026-06-01")
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()

        let model = RunningSleepModel(store: todayStore, clock: { baseNow })
        await model.load()
        #expect(model.phase == .gone)
    }

    @Test func saveModelLogsBottleAndDiaperAndRefreshesToday() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        _ = try env.seedBaby(birthDate: "2026-06-01")
        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await todayStore.start()

        let bottleSave = SaveModel<Int>()
        await bottleSave.save(todayStore) { session, babyId throws(FlowError) in
            _ = try await session.logBottle(babyId: babyId, amountMl: 90)
            return 90
        }
        #expect(bottleSave.saved == 90)
        #expect(bottleSave.error == nil)
        #expect(todayStore.dayEvents.count == 1)

        let diaperSave = SaveModel<DiaperOption>()
        let option = DiaperOption(type: .both, size: .large)
        await diaperSave.save(todayStore) { session, babyId throws(FlowError) in
            _ = try await session.logDiaper(babyId: babyId, option, notes: "Full")
            return option
        }
        #expect(diaperSave.saved == option)
        #expect(todayStore.dayEvents.count == 2)
        // SWF-172 AC1: without a picked time both are saved at the moment of saving.
        #expect(todayStore.dayEvents.allSatisfy { $0.startTime == baseNow && $0.endTime == baseNow })
    }

    /// SWF-172 AC1: a picked time is the event's time; a rejected one shows the localized error.
    @Test func pickedTimeIsSavedOrRejected() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let picked = baseNow.addingTimeInterval(-3600)
        let bottle = try await env.session.logBottle(babyId: baby.id, amountMl: 90, at: picked)
        #expect(bottle.startTime == picked && bottle.endTime == picked)
        let option = DiaperOption(type: .pee, size: .small)
        let diaper = try await env.session.logDiaper(babyId: baby.id, option, notes: nil, at: picked)
        #expect(diaper.startTime == picked && diaper.endTime == picked)

        let future = baseNow.addingTimeInterval(60)
        await #expect(throws: FlowError.timeInFuture) {
            try await env.session.logBottle(babyId: baby.id, amountMl: 90, at: future)
        }
        await #expect(throws: FlowError.timeInFuture) {
            try await env.session.logDiaper(babyId: baby.id, option, notes: nil, at: future)
        }
    }

    @Test func bottleDiaperAndWeightRulesSanitizeInputs() {
        #expect(BottleRules.sanitize("12ab345") == "1234")
        #expect(BottleRules.amount(preset: 60, customOpen: false, customText: "") == 60)
        #expect(BottleRules.amount(preset: 60, customOpen: true, customText: "0") == nil)
        #expect(BottleRules.amount(preset: 60, customOpen: true, customText: "110") == 110)

        #expect(DiaperRules.note("  ok  ", open: true) == "ok")
        #expect(DiaperRules.note("   ", open: true) == nil)
        #expect(DiaperRules.note("ok", open: false) == nil)

        #expect(WeightRules.sanitize("450009") == "45000")
        #expect(WeightRules.grams("0") == nil)
        #expect(WeightRules.grams("4200") == 4200)
    }
}
