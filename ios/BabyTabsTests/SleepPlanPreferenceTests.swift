import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// SWF-72 AC5, AC7: the plan preference per baby on this iPhone, and previews that write nothing.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SleepPlanPreferenceTests {
    private let today = "2026-11-20"

    private func defaults() -> (UserDefaults, String) {
        let suite = "SleepPlanPreferenceTests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite)!, suite)
    }

    @Test("round-trips per baby, survives a relaunch, and Auto removes the keys")
    func roundTrip() {
        let (defaults, suite) = defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = UUID()
        let b = UUID()
        let store = LocalProfileStore(defaults: defaults)
        #expect(store.planOverrides(for: a, nightWindow: .default) == .auto)
        store.setPlanOverrides(.init(napCount: 3, bedtimeMinute: 19 * 60 + 15), for: a)
        store.setPlanOverrides(.init(napCount: 1), for: b)
        let reloaded = LocalProfileStore(defaults: defaults)
        #expect(
            reloaded.planOverrides(for: a, nightWindow: .default) == .init(napCount: 3, bedtimeMinute: 19 * 60 + 15))
        #expect(reloaded.planOverrides(for: b, nightWindow: .default) == .init(napCount: 1))
        #expect(defaults.object(forKey: "babytabs-plan-naps-\(a.uuidString)") as? Int == 3)
        reloaded.setPlanOverrides(.auto, for: a)
        #expect(defaults.object(forKey: LocalProfileStore.planNapsKey(a)) == nil)
        #expect(defaults.object(forKey: LocalProfileStore.planBedtimeKey(a)) == nil)
        #expect(
            LocalProfileStore(defaults: defaults).planOverrides(for: b, nightWindow: .default) == .init(napCount: 1))
    }

    @Test("garbage and out-of-range values read as Auto")
    func garbage() {
        let (defaults, suite) = defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID()
        let store = LocalProfileStore(defaults: defaults)
        for (naps, bedtime) in [(0, 17 * 60 + 45), (5, 21 * 60 + 45), (-1, 19 * 60 + 7)] as [(Any, Any)] {
            defaults.set(naps, forKey: LocalProfileStore.planNapsKey(id))
            defaults.set(bedtime, forKey: LocalProfileStore.planBedtimeKey(id))
            #expect(store.planOverrides(for: id, nightWindow: .default) == .auto)
        }
        defaults.set("two", forKey: LocalProfileStore.planNapsKey(id))
        defaults.set("19:00", forKey: LocalProfileStore.planBedtimeKey(id))
        #expect(store.planOverrides(for: id, nightWindow: .default) == .auto)
    }

    /// SWF-114: a bedtime the baby's night window no longer allows reads as Auto, not a stray tag.
    @Test("a bedtime outside the night window's range reads as Auto")
    func bedtimeFollowsTheNightWindow() throws {
        let (defaults, suite) = defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID()
        let store = LocalProfileStore(defaults: defaults)
        store.setPlanOverrides(.init(bedtimeMinute: 22 * 60 + 30), for: id)
        let late = try #require(NightWindow(startMinute: 23 * 60 + 30, endMinute: 8 * 60))
        #expect(store.planOverrides(for: id, nightWindow: late).bedtimeMinute == 22 * 60 + 30)
        #expect(store.planOverrides(for: id, nightWindow: .default) == .auto)
    }

    @Test("a change reschedules reminders")
    func remindersFollow() {
        let (defaults, suite) = defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LocalProfileStore(defaults: defaults)
        var changes = 0
        store.onReminderInputsChange = { changes += 1 }
        store.setPlanOverrides(.init(napCount: 2), for: UUID())
        #expect(changes == 1)
    }

    private func seeded(now: Date) throws -> (LocalTestEnv, Baby) {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        for s in SleepFixture.regularDays(before: today, count: 14) + [SleepFixture.sleep(today, "09:00", nil)] {
            env.store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: "sleep", startTime: s.start, endTime: s.end,
                    createdAt: s.start, updatedAt: s.start, loggedByName: "Alex", dataJSON: "{}"))
        }
        try env.store.context.save()
        return (env, baby)
    }

    @Test("Today re-runs the prediction with the new preference and reschedules reminders")
    func todayFollows() async throws {
        let now = SleepFixture.at(today, "09:30")
        let (env, baby) = try seeded(now: now)
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        #expect(store.sleepPrediction?.plannedNapsToday == 3)
        var changes = 0
        env.profile.onReminderInputsChange = { changes += 1 }
        await store.setPlanOverrides(.init(napCount: 2))
        #expect(store.planOverrides == .init(napCount: 2))
        #expect(store.sleepPrediction?.plannedNapsToday == 2)
        #expect(env.profile.planOverrides(for: baby.id, nightWindow: .default) == .init(napCount: 2))
        #expect(changes == 1)
        // Compare previews Auto without changing the plan.
        #expect(store.previewPlan(.auto)?.plannedNapsToday == 3)
        #expect(store.sleepPrediction?.plannedNapsToday == 2)
    }

    @Test("What-if previews the rest of the day and writes nothing")
    func whatIfWritesNothing() async throws {
        let now = SleepFixture.at(today, "09:30")
        let (env, _) = try seeded(now: now)
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        #expect(store.sleepPrediction?.state == .asleep)
        let before = try env.store.context.fetchCount(FetchDescriptor<StoredEvent>())
        let running = try env.store.context.fetch(
            FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.endTime == nil }))
        #expect(running.count == 1)
        let preview = try #require(store.whatIf(offsetMinutes: 15))
        #expect(preview.wakes == now.addingTimeInterval(15 * 60))
        #expect(try env.store.context.fetchCount(FetchDescriptor<StoredEvent>()) == before)
        #expect(running.first?.endTime == nil)
        #expect(store.sleepPrediction?.state == .asleep)
    }
}
