import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// SWF-112 AC3: the Sleep plan strip is built once per plan and clock minute, not on every redraw.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SleepPlanBlocksCacheTests {
    private let today = "2026-11-20"
    private let zone = AppTimeZone.defaultZone

    private func started(now: Date) async throws -> (LocalTestEnv, Baby, TodayStore) {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        for s in SleepFixture.regularDays(before: today, count: 14) {
            env.store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: "sleep", startTime: s.start, endTime: s.end,
                    createdAt: s.start, updatedAt: s.start, loggedByName: "Alex", dataJSON: "{}"))
        }
        try env.store.context.save()
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        return (env, baby, store)
    }

    @Test("repeated redraws in the same minute reuse the strip, and it matches SleepDayMap")
    func reusesWithinAMinute() async throws {
        let now = SleepFixture.at(today, "09:30")
        let (_, _, store) = try await started(now: now)
        let plan = try #require(store.sleepPrediction)
        let first = store.sleepPlanBlocks(plan, now: now, zone: zone)
        #expect(
            first
                == SleepDayMap.blocks(
                    sleeps: store.predictionSleeps, prediction: plan, now: now, nightWindow: store.nightWindow,
                    zone: zone))
        #expect(first.contains { !$0.predicted }, "last night's sleep is on the strip")
        for second in [0, 10, 59] {
            #expect(store.sleepPlanBlocks(plan, now: now.addingTimeInterval(Double(second)), zone: zone) == first)
        }
        #expect(store.sleepPlanBlocksComputations == 1)
    }

    @Test("Compare: two plans build twice on the first render and never again in that minute")
    func compareDoesNotThrash() async throws {
        let now = SleepFixture.at(today, "09:30")
        let (_, _, store) = try await started(now: now)
        let plan = try #require(store.sleepPrediction)
        let alternative = try #require(store.previewPlan(.init(napCount: 2)))
        #expect(alternative != plan)
        // One body: day card + primary row + alternative row.
        for _ in 0..<3 {
            _ = store.sleepPlanBlocks(plan, now: now, zone: zone)
            _ = store.sleepPlanBlocks(plan, now: now, zone: zone)
            _ = store.sleepPlanBlocks(alternative, now: now, zone: zone)
        }
        #expect(store.sleepPlanBlocksComputations == 2)
    }

    @Test("the minute, the zone, the sleeps, the prediction and the night window each rebuild the strip")
    func invalidates() async throws {
        let now = SleepFixture.at(today, "09:30")
        let (env, baby, store) = try await started(now: now)
        let plan = try #require(store.sleepPrediction)
        _ = store.sleepPlanBlocks(plan, now: now, zone: zone)
        #expect(store.sleepPlanBlocksComputations == 1)

        // The next clock minute.
        _ = store.sleepPlanBlocks(plan, now: now.addingTimeInterval(60), zone: zone)
        #expect(store.sleepPlanBlocksComputations == 2)

        // "Follow device timezone" switches the zone.
        let tokyo = TimeZone(secondsFromGMT: 9 * 3600)!
        _ = store.sleepPlanBlocks(plan, now: now.addingTimeInterval(60), zone: tokyo)
        #expect(store.sleepPlanBlocksComputations == 3)

        // A different prediction (a plan override) for the same minute.
        let alternative = try #require(store.previewPlan(.init(napCount: 2)))
        _ = store.sleepPlanBlocks(alternative, now: now.addingTimeInterval(60), zone: tokyo)
        #expect(store.sleepPlanBlocksComputations == 4)

        // The sleeps are re-read (a refresh replaces `predictionSleeps`), even with the same plan.
        await store.refresh()
        _ = store.sleepPlanBlocks(plan, now: now.addingTimeInterval(60), zone: tokyo)
        #expect(store.sleepPlanBlocksComputations == 5)

        // The baby's night window changes.
        let window = try #require(NightWindow(startMinute: 19 * 60, endMinute: 8 * 60))
        try await env.session.updateBaby(
            id: baby.id,
            NewBaby(
                name: baby.name, birthDate: baby.birthDate, dueDate: baby.dueDate, avatarColor: baby.avatarColor,
                nightWindow: window))
        await store.refresh()
        let windowed = try #require(store.sleepPrediction)
        let before = store.sleepPlanBlocksComputations
        _ = store.sleepPlanBlocks(windowed, now: now.addingTimeInterval(60), zone: tokyo)
        #expect(store.sleepPlanBlocksComputations == before + 1)
        #expect(store.nightWindow == window)
    }
}
