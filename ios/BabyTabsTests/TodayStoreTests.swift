import BabyTabsCore
import Foundation
import Synchronization
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TodayStoreTests {
    private let baseNow = APIDate.parse("2026-07-30T10:00:00Z")!

    @Test func defaultsToNewestBabyAndRemembersSelection() async throws {
        let now = Mutex(baseNow)
        let env = try LocalTestEnv(now: { now.withLock { $0 } })
        let elsa = try env.seedBaby(name: "Elsa", birthDate: "2026-05-01")
        now.withLock { $0 = $0.addingTimeInterval(1) }
        let maja = try env.seedBaby(name: "Maja", birthDate: "2026-07-01")

        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await store.start()
        #expect(store.selectedBabyId == maja.id)

        await store.selectBaby(elsa.id)
        #expect(store.selectedBabyId == elsa.id)
        #expect(env.defaults.string(forKey: TodayStore.selectedBabyKey) == elsa.id.uuidString)

        let relaunched = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await relaunched.start()
        #expect(relaunched.selectedBabyId == elsa.id)
    }

    @Test func dayNavigationMovesBackAndForthAndFollowsToday() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        _ = try env.store.logBottle(babyId: baby.id, amountMl: 90, fedAt: APIDate.parse("2026-07-29T10:00:00Z")!)
        _ = try env.store.logBottle(babyId: baby.id, amountMl: 120, fedAt: baseNow)

        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await store.start()
        #expect(store.selectedDate == "2026-07-30")
        #expect(store.followsToday)
        #expect(store.dayEvents.count == 1)

        await store.showPreviousDay()
        #expect(store.selectedDate == "2026-07-29")
        #expect(!store.followsToday)
        #expect(store.dayEvents.count == 1)

        await store.showNextDay()
        #expect(store.selectedDate == "2026-07-30")
        #expect(store.followsToday)

        await store.showPreviousDay()
        await store.showToday()
        #expect(store.selectedDate == "2026-07-30")
        #expect(store.followsToday)
    }

    /// AC10: the calendar jumps to any day from birth to today; today follows today again.
    @Test func showDateJumpsClampsAndFollowsToday() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        _ = try env.seedBaby(birthDate: "2026-06-01")
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await store.start()

        await store.showDate("2026-07-20")
        #expect(store.selectedDate == "2026-07-20" && !store.followsToday)
        await store.showDate("2026-05-01")
        #expect(store.selectedDate == "2026-06-01" && !store.followsToday)
        await store.showDate("2026-08-15")
        #expect(store.selectedDate == "2026-07-30" && store.followsToday)
        await store.showDate("2026-07-20")
        await store.showDate("2026-07-30")
        #expect(store.selectedDate == "2026-07-30" && store.followsToday)
    }

    @Test func toggleSleepStartsAndStopsLocally() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        _ = try env.seedBaby(birthDate: "2026-06-01")
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await store.start()

        await store.toggleSleep()
        guard case .loaded(let startedModel) = store.content else {
            Issue.record("Expected loaded model after start sleep")
            return
        }
        #expect(startedModel.runningSleepId != nil)
        #expect(store.tileError == nil)

        await store.toggleSleep()
        guard case .loaded(let stoppedModel) = store.content else {
            Issue.record("Expected loaded model after stop sleep")
            return
        }
        #expect(stoppedModel.runningSleepId == nil)
        #expect(store.dayEvents.count == 1)
    }

    @Test func logVitaminDRecordsDoseAndDuplicateIsSilent() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        _ = try env.seedBaby(birthDate: "2026-06-01")
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await store.start()

        await store.logVitaminD()
        guard case .loaded(let model) = store.content else {
            Issue.record("Expected loaded model")
            return
        }
        #expect(model.vitaminD != nil)
        #expect(store.tileError == nil)

        // Second tap hits conflict(.vitaminDAlreadyLogged) which is silent.
        await store.logVitaminD()
        #expect(store.tileError == nil)
    }

    @Test func deleteEventRemovesFromTimeline() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let ev = try env.store.logBottle(babyId: baby.id, amountMl: 60)
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await store.start()
        #expect(store.dayEvents.count == 1)

        await store.deleteEvent(id: ev.id)
        #expect(store.dayEvents.isEmpty)
        #expect(store.deleteError == nil)
    }

    @Test func missedVitaminDYesterdayTrueWhenYesterdayLoggedWithoutDose() async throws {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        _ = try env.store.logBottle(babyId: baby.id, amountMl: 90, fedAt: APIDate.parse("2026-07-29T10:00:00Z")!)

        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await store.start()
        #expect(store.missedVitaminDYesterday == true)

        let tile = TodayFormat(language: "en").vitaminDTile(nil, missedYesterday: store.missedVitaminDYesterday)
        #expect(tile.meta == "Missed yesterday")

        // Logging today's Vitamin D clears the missed-yesterday note.
        await store.logVitaminD()
        #expect(store.missedVitaminDYesterday == false)
    }
}
