import BabyTabsCore
import Foundation
import SwiftData
import Synchronization
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TodaySleepPredictionTests {
    private let today = "2026-11-20"

    private func seeded(now: Date) throws -> (LocalTestEnv, Baby) {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        for s in SleepFixture.regularDays(before: today, count: 14) {
            env.store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: "sleep", startTime: s.start, endTime: s.end,
                    createdAt: s.start, updatedAt: s.start, loggedByName: "Alex", dataJSON: "{}"))
        }
        try env.store.context.save()
        return (env, baby)
    }

    @Test("Today predicts the next nap, and recomputes after a sleep starts, stops, is edited and is deleted")
    func recomputesOnChanges() async throws {
        let now = Mutex(SleepFixture.at(today, "07:00"))
        let (env, _) = try seeded(now: now.withLock { $0 })
        let clock: @Sendable () -> Date = { now.withLock { $0 } }
        let session = AppSession(
            store: LocalStore(container: env.container, profile: env.profile, now: clock), profile: env.profile)
        let store = TodayStore(session: session, defaults: env.defaults, clock: clock)
        await store.start()
        let first = try #require(store.sleepPrediction)
        #expect(first.state == .awake)
        #expect(first.nextNap != nil)

        now.withLock { $0 = SleepFixture.at(today, "09:00") }
        await store.toggleSleep()
        #expect(store.sleepPrediction?.state == .asleep)

        now.withLock { $0 = SleepFixture.at(today, "09:20") }
        await store.toggleSleep()
        let afterShort = try #require(store.sleepPrediction)
        #expect(afterShort.state == .awake)
        #expect(afterShort.adjustmentReasons.contains(.shortPreviousNap))

        let napId = try #require(
            store.dayEvents.first {
                if case .sleep = $0.detail {
                    $0.endTime != nil && $0.startTime >= SleepFixture.at(today, "08:00")
                } else {
                    false
                }
            }?.id)
        // An edit that makes it a long nap flips the reason.
        now.withLock { $0 = SleepFixture.at(today, "11:00") }
        _ = try await session.editEvent(eventId: napId, EventEdit(endTime: SleepFixture.at(today, "10:50")))
        await store.refresh()
        #expect(store.sleepPrediction?.adjustmentReasons.contains(.longPreviousNap) == true)

        await store.deleteEvent(id: napId)
        #expect(store.sleepPrediction?.adjustmentReasons.contains(.longPreviousNap) == false)
    }

    @Test("with Today open, the prediction re-runs once when its window passes, not on every tick (SWF-71 AC1, AC2)")
    func recomputesAtTheBoundaryOnly() async throws {
        let now = Mutex(SleepFixture.at(today, "10:20"))
        let (env, baby) = try seeded(now: now.withLock { $0 })
        let nap = SleepFixture.sleep(today, "09:00", "10:15")
        env.store.context.insert(
            StoredEvent(
                babyId: baby.id, type: "sleep", startTime: nap.start, endTime: nap.end,
                createdAt: nap.start, updatedAt: nap.start, loggedByName: "Alex", dataJSON: "{}"))
        try env.store.context.save()
        let clock: @Sendable () -> Date = { now.withLock { $0 } }
        let session = AppSession(
            store: LocalStore(container: env.container, profile: env.profile, now: clock), profile: env.profile)
        let store = TodayStore(session: session, defaults: env.defaults, clock: clock)
        await store.start()
        let first = try #require(store.sleepPrediction)
        #expect(first.nextNap != nil && first.noSleepSince == nil)
        let due = try #require(first.recomputeAt)

        // Ticks before the boundary don't run the engine (generatedAt stays the load's).
        for offset in [-600.0, -60, 0] {
            now.withLock { $0 = due.addingTimeInterval(offset) }
            await store.recomputePredictionIfDue()
            #expect(store.sleepPrediction?.generatedAt == first.generatedAt, "\(offset)")
        }
        // The first tick past it switches the line to the notice, without a refresh.
        let past = due.addingTimeInterval(1)
        now.withLock { $0 = past }
        await store.recomputePredictionIfDue()
        let second = try #require(store.sleepPrediction)
        #expect(second.generatedAt == past)
        #expect(second.noSleepSince == SleepFixture.at(today, "10:15") && second.nextNap == nil)
        // The next tick, before the following boundary, doesn't run it again.
        now.withLock { $0 = past.addingTimeInterval(1) }
        await store.recomputePredictionIfDue()
        #expect(store.sleepPrediction?.generatedAt == past)
    }

    @Test("prediction switched off on this iPhone: the engine isn't run; on again, it's back without relaunch")
    func switchedOff() async throws {
        let now = SleepFixture.at(today, "07:00")
        let (env, _) = try seeded(now: now)
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        env.profile.setShowsNapPrediction(false)
        await store.start()
        #expect(store.sleepPrediction == nil)
        env.profile.setShowsNapPrediction(true)
        await store.refresh()
        #expect(store.sleepPrediction != nil)
    }

    @Test("no prediction on a past day")
    func pastDay() async throws {
        let now = SleepFixture.at(today, "07:00")
        let (env, _) = try seeded(now: now)
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        #expect(store.sleepPrediction != nil)
        await store.showPreviousDay()
        #expect(store.sleepPrediction == nil)
    }

    @Test("a due date edit changes the prior Today uses")
    func dueDate() async throws {
        let now = SleepFixture.at(today, "07:00")
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: try AppTimeZone.addDays(-90, to: today))
        let s = SleepFixture.sleep(today, "06:00", "06:40")
        env.store.context.insert(
            StoredEvent(
                babyId: baby.id, type: "sleep", startTime: s.start, endTime: s.end,
                createdAt: s.start, updatedAt: s.start, loggedByName: "Alex", dataJSON: "{}"))
        try env.store.context.save()
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        #expect(store.sleepPrediction?.adjustmentReasons.contains(.youngInfantLowConfidence) == false)

        _ = try env.store.updateBaby(
            id: baby.id, name: baby.name, birthDate: baby.birthDate, dueDate: try AppTimeZone.addDays(-40, to: today),
            avatarColor: baby.avatarColor)
        await store.refresh()
        #expect(store.sleepPrediction?.adjustmentReasons.contains(.youngInfantLowConfidence) == true)
    }

    @Test("no prediction while sleep isn't tracked")
    func sleepNotTracked() async throws {
        let now = SleepFixture.at(today, "07:00")
        let (env, _) = try seeded(now: now)
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        #expect(store.sleepPrediction != nil)
        var preferences = try #require(store.preferences)
        preferences.trackSleep = false
        _ = try env.store.updatePreferences(preferences)
        await store.refresh()
        #expect(store.sleepPrediction == nil)
    }

    @Test("switching baby recomputes for the selected baby")
    func babySwitch() async throws {
        let now = SleepFixture.at(today, "07:00")
        let (env, freja) = try seeded(now: now)
        let rowan = try env.seedBaby(name: "Rowan", birthDate: "2026-08-01")
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { now })
        await store.start()
        await store.selectBaby(freja.id)
        #expect(store.sleepPrediction?.state == .awake)
        await store.selectBaby(rowan.id)
        #expect(store.sleepPrediction?.state == .insufficientData)
        await store.selectBaby(freja.id)
        #expect(store.sleepPrediction?.state == .awake)
    }
}
