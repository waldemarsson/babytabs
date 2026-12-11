import BabyTabsCore
import Foundation
import Synchronization
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BreastfeedModelTests {
    private let baseNow = APIDate.parse("2026-07-30T10:00:00Z")!

    @Test func startModelRecommendsOppositeSideAndStartsSession() async throws {
        let current = Mutex(baseNow)
        let env = try LocalTestEnv(now: { current.withLock { $0 } })
        let baby = try env.seedBaby(birthDate: "2026-06-01")

        // Complete a left-only breastfeed so recommendation is right.
        let prev = try env.store.startBreast(babyId: baby.id, side: .left)
        current.withLock { $0 = $0.addingTimeInterval(10 * 60) }
        _ = try env.store.finishBreast(eventId: UUID(uuidString: prev.eventId)!)

        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { current.withLock { $0 } })
        await todayStore.start()

        let startModel = BreastStartModel(store: todayStore)
        await startModel.load()
        #expect(startModel.loaded)
        #expect(startModel.showsSuggestion)
        #expect(startModel.suggested == .right)
        #expect(startModel.order == [BreastSide.right, .left])

        await startModel.start(.right)
        #expect(startModel.opensRunning)
        #expect(startModel.error == nil)

        let runningModel = BreastfeedModel(store: todayStore)
        await runningModel.load()
        guard case .running(let session) = runningModel.phase else {
            Issue.record("Expected running breastfeed phase")
            return
        }
        #expect(session.currentSide == .right)
        #expect(!session.isPaused)
    }

    @Test func runningModelSwitchesPausesResumesAndFinishes() async throws {
        let current = Mutex(baseNow)
        let env = try LocalTestEnv(now: { current.withLock { $0 } })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        _ = try env.store.startBreast(babyId: baby.id, side: .left)

        let todayStore = TodayStore(session: env.session, defaults: env.defaults, clock: { current.withLock { $0 } })
        await todayStore.start()

        let model = BreastfeedModel(store: todayStore)
        await model.load()

        current.withLock { $0 = $0.addingTimeInterval(5 * 60) }
        await model.perform(.switch)
        guard case .running(let switched) = model.phase else {
            Issue.record("Expected running after switch")
            return
        }
        #expect(switched.currentSide == .right)
        #expect(switched.leftMinutes == 5)

        current.withLock { $0 = $0.addingTimeInterval(3 * 60) }
        await model.perform(.pause)
        guard case .running(let paused) = model.phase else {
            Issue.record("Expected paused")
            return
        }
        #expect(paused.isPaused)
        #expect(paused.rightMinutes == 3)

        current.withLock { $0 = $0.addingTimeInterval(2 * 60) }
        await model.perform(.resume(nil))
        guard case .running(let resumed) = model.phase else {
            Issue.record("Expected resumed")
            return
        }
        #expect(!resumed.isPaused)
        #expect(resumed.currentSide == .right)

        current.withLock { $0 = $0.addingTimeInterval(4 * 60) }
        await model.finish()
        guard case .saved(let saved) = model.phase else {
            Issue.record("Expected saved")
            return
        }
        #expect(saved.leftMinutes == 5)
        #expect(saved.rightMinutes == 7)
        #expect(saved.durationMinutes == 12)
    }

    @Test func breastfeedRulesComputeLiveTotals() {
        let start = baseNow
        let session = BreastSession(
            eventId: UUID().uuidString.lowercased(),
            isActive: true,
            leftMinutes: 6,
            rightMinutes: 2,
            currentSide: .right,
            currentSideStartedAt: start,
            isPaused: false
        )
        let totals = BreastfeedRules.totals(session, now: start.addingTimeInterval(180))
        #expect(totals.left == 6)
        #expect(totals.right == 5)
        #expect(totals.total == 11)
        #expect(BreastfeedRules.startOrder(suggested: .right) == [.right, .left])
        #expect(BreastfeedRules.startOrder(suggested: nil) == [.left, .right])
    }
}
