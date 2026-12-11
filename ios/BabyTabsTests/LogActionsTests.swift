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
        _ = baby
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
