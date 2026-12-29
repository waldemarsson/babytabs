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

        let startModel = LogFeedModel(store: todayStore)
        await startModel.load()
        #expect(startModel.loaded)
        #expect(startModel.suggestion == BreastSuggestion(side: .right, reason: .otherSideOnly))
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

    /// One Feed sheet on a fresh baby; `bottles` reads what the store holds at `baseNow`'s day.
    private func feedSheet() async throws -> (model: LogFeedModel, today: TodayStore, bottles: () throws -> [Date]) {
        let env = try LocalTestEnv(now: { baseNow })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let today = TodayStore(session: env.session, defaults: env.defaults, clock: { baseNow })
        await today.start()
        let bottles = { try env.store.events(babyId: baby.id, date: "2026-07-30").map(\.startTime) }
        return (LogFeedModel(store: today), today, bottles)
    }

    @Test func aDoubleTapSavesOneBottle() async throws {
        let (model, _, bottles) = try await feedSheet()
        async let first: Void = model.log(.bottle(90), at: nil)
        async let second: Void = model.log(.bottle(90), at: nil)
        async let other: Void = model.log(.bottle(120), at: nil)
        _ = await (first, second, other)
        #expect(try bottles() == [baseNow])
        #expect(model.saved != nil && model.error == nil && model.isBusy)
        // Still up under the confirmation: nothing more is saved or started.
        await model.log(.bottle(60), at: nil)
        await model.start(.left)
        #expect(try bottles().count == 1 && !model.opensRunning)
    }

    @Test func aPickedTimeGoesOnTheBottle() async throws {
        let (model, _, bottles) = try await feedSheet()
        let picked = baseNow.addingTimeInterval(-50 * 60)
        await model.log(.bottle(120), at: picked)
        #expect(try bottles() == [picked] && model.saved == .bottle(120))
    }

    /// The sheet stays on the form with the error, and the next tap can save.
    @Test func aFailedBottleShowsWhyAndCanBeTriedAgain() async throws {
        let (model, _, bottles) = try await feedSheet()
        await model.log(.bottle(90), at: baseNow.addingTimeInterval(24 * 60 * 60))
        #expect(model.error != nil && model.saved == nil && !model.isBusy)
        #expect(try bottles().isEmpty)
        await model.log(.bottle(90), at: nil)
        #expect(model.error == nil && model.saved == .bottle(90))
        #expect(try bottles().count == 1)
    }

    /// The amounts work before the suggestion is there; its late answer doesn't take the confirmation away.
    @Test func aBottleSavedWhileTheSuggestionLoadsStays() async throws {
        let (model, today, bottles) = try await feedSheet()
        await model.log(.bottle(60), at: nil)
        #expect(!model.loaded && model.saved == .bottle(60))
        _ = try await today.session.startBreastfeed(babyId: try #require(today.selectedBaby?.id), side: .left)
        await model.load()
        #expect(model.saved == .bottle(60) && !model.opensRunning)
        #expect(try bottles().count == 2)
    }

    /// SWF-175 AC16: Today still reads the feed as running after a bottle during it.
    @Test func aBottleDuringABreastfeedLeavesItRunning() async throws {
        let current = Mutex(baseNow)
        let env = try LocalTestEnv(now: { current.withLock { $0 } })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        _ = try env.store.startBreast(babyId: baby.id, side: .left)
        current.withLock { $0 = $0.addingTimeInterval(5 * 60) }
        let today = TodayStore(session: env.session, defaults: env.defaults, clock: { current.withLock { $0 } })
        await today.start()

        let bottle = LogFeedModel(store: today)
        await bottle.log(.bottle(60), at: nil)
        #expect(bottle.saved == .bottle(60))
        guard case .loaded(let model) = today.content else {
            Issue.record("Today didn't load")
            return
        }
        #expect(model.activeBreastfeed?.startedAt == baseNow && model.activeBreastfeed?.currentSide == .left)
        let feed = BreastfeedModel(store: today)
        await feed.load()
        await feed.finish()
        guard case .saved(let saved) = feed.phase else {
            Issue.record("Finish didn't save")
            return
        }
        #expect(saved.leftMinutes == 5)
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
