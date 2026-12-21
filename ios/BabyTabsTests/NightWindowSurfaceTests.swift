import BabyTabsCore
import Foundation
import SwiftData
import Synchronization
import Testing

@testable import BabyTabs

/// SWF-114 AC5: every surface reads the selected baby's night window, not the 22:00–06:00 default.
private let early = NightWindow(startMinute: 19 * 60, endMinute: 8 * 60)!

@MainActor
private func setWindow(_ session: AppSession, _ baby: Baby, _ window: NightWindow) async throws {
    try await session.updateBaby(
        id: baby.id,
        NewBaby(
            name: baby.name, birthDate: baby.birthDate, dueDate: baby.dueDate, avatarColor: baby.avatarColor,
            nightWindow: window))
}

extension TodaySleepPredictionTests {
    /// Awake at 07:00 after a night ending 06:30: daytime under the default, a night waking until 08:00
    /// once the baby's window runs to 08:00.
    @Test("Today's prediction follows the selected baby's night window")
    func followsTheBabysNightWindow() async throws {
        let now = SleepFixture.at("2026-11-20", "07:00")
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        for s in SleepFixture.regularDays(before: "2026-11-20", count: 14) {
            env.store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: "sleep", startTime: s.start, endTime: s.end,
                    createdAt: s.start, updatedAt: s.start, loggedByName: "Alex", dataJSON: "{}"))
        }
        try env.store.context.save()
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        #expect(store.nightWindow == .default)
        #expect(store.sleepPrediction?.adjustmentReasons.contains(.nightWaking) == false)

        try await setWindow(env.session, baby, early)
        await store.refresh()
        #expect(store.nightWindow == early)
        let waking = try #require(store.sleepPrediction)
        #expect(waking.adjustmentReasons.first == .nightWaking)
        #expect(waking.recomputeAt == SleepFixture.at("2026-11-20", "08:00"))
    }
}

/// AC6: Ultra-Dim's schedule is the selected baby's window, on Today and in Settings, and moves with
/// the selection; this iPhone's own times ignore it.
@MainActor
@Suite struct UltraDimFollowsTheBabyTests {
    @Test func followsTheSelectedBaby() async throws {
        let clock = Mutex(SleepFixture.at("2026-11-20", "19:00"))
        let env = try LocalTestEnv(now: { clock.withLock { $0 } })
        let freja = try env.seedBaby(name: "Freja")
        // Rowan is created later, so "the newest baby" never falls to the id tie-break.
        clock.withLock { $0 = SleepFixture.at("2026-11-20", "19:01") }
        let rowan = try env.seedBaby(name: "Rowan")
        try await setWindow(env.session, freja, early)
        let now = SleepFixture.at("2026-11-20", "20:00")
        clock.withLock { $0 = now }
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        env.profile.setNightMode(NightModeSettings(scheduled: true))

        // The newest baby by default: Rowan, 22:00–06:00, so 20:00 isn't dim yet.
        #expect(env.session.selectedBaby?.id == rowan.id)
        #expect(!env.profile.nightMode.isActive(at: now, window: store.nightWindow))
        await store.selectBaby(freja.id)
        #expect(env.session.selectedBaby?.id == freja.id)
        #expect(store.nightWindow == early && env.session.selectedBaby?.nightWindow == early)
        #expect(env.profile.nightMode.isActive(at: now, window: store.nightWindow))

        env.profile.setNightMode(NightModeSettings(scheduled: true, usesCustomSchedule: true))
        #expect(!env.profile.nightMode.isActive(at: now, window: store.nightWindow))
    }
}

extension ChartsModelTests {
    /// 19:30–05:45 then 06:10–08:00 (Stockholm, summer): one night under 19:00–08:00, a nap under the
    /// default; resetting the window re-labels without touching the logs.
    @Test func sleepChartsFollowTheBabysNightWindow() async throws {
        let now = APIDate.parse("2026-07-30T23:30:00Z")!
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        for (start, minutes) in [("2026-07-28T17:30:00Z", 615.0), ("2026-07-29T04:10:00Z", 110.0)] {
            let at = APIDate.parse(start)!
            env.store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: LocalEventType.sleep.rawValue, startTime: at,
                    endTime: at.addingTimeInterval(minutes * 60), createdAt: at, updatedAt: at, dataJSON: "{}"))
        }
        try env.store.context.save()
        try await setWindow(env.session, baby, early)

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.loadHistory(.sleep)
        guard case .ready(let custom) = charts.sleepStats(.pattern) else {
            Issue.record("pattern not ready: \(charts.sleepStats(.pattern))")
            return
        }
        let day = try #require(custom.days.first { $0.date == "2026-07-29" })
        #expect(day.napCount == 0 && day.napMinutes == 0)
        #expect(custom.summary?.nights?.wakingsPerNight == 1)

        try await setWindow(env.session, baby, .default)
        await charts.loadHistory(.sleep)
        guard case .ready(let standard) = charts.sleepStats(.pattern) else {
            Issue.record("pattern not ready after reset")
            return
        }
        #expect(standard.days.first { $0.date == "2026-07-29" }?.napCount == 1)
    }
}

extension ReminderSchedulerTests {
    /// At 07:00 after a 06:30 wake the default plans a nap heads-up; under 19:00–08:00 it's still the
    /// night, so editing the window cancels it at once.
    @Test func remindersFollowTheBabysNightWindow() async throws {
        let t = try ReminderTestEnv(at: "07:00")
        await t.enable(ReminderSettings(napHeadsUp: true, bedtime: true))
        #expect(t.center.pendingIds.contains(t.id(.nap)))
        try await setWindow(t.session, t.baby, early)
        await t.reminders.settle()
        #expect(!t.center.pendingIds.contains(t.id(.nap)))
        #expect(!t.center.pendingIds.contains(t.id(.bedtime)))
    }
}

extension SleepLiveActivityTests {
    /// The env's day ends with a 19:30–06:30 night; at 07:00 next morning a new sleep starts.
    private func nextMorning(_ window: NightWindow?) async throws -> String? {
        let t = try LiveActivityTestEnv()
        let next = try AppTimeZone.addDays(1, to: LiveActivityTestEnv.day)
        let night = SleepFixture.sleep(LiveActivityTestEnv.day, "19:30", "30:30")
        t.store.context.insert(
            StoredEvent(
                babyId: t.baby.id, type: LocalEventType.sleep.rawValue, startTime: night.start, endTime: night.end,
                createdAt: night.start, updatedAt: night.start, dataJSON: "{}"))
        try t.store.context.save()
        t.clock.now = SleepFixture.at(next, "07:00")
        if let window { try await setWindow(t.session, t.baby, window) }
        _ = try await t.startSleep()
        return t.client.activeActivities().first?.state.expandedLeadingLabel
    }

    /// A 07:00 sleep after a 06:30 wake is the night under 19:00–08:00, a nap under the default.
    @Test func liveActivityFollowsTheBabysNightWindow() async throws {
        #expect(try await nextMorning(early) == "Elsa · Night")
        #expect(try await nextMorning(nil) == "Elsa · Nap")
    }
}
