import BabyTabsCore
import Foundation
import Synchronization
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TodayDevelopmentTests {
    private let today = "2026-07-30"
    private let clockNow = APIDate.parse("2026-07-30T10:00:00Z")!

    @Test func theCardCountsFromTheDueDateAndAppliesTheMarks() async throws {
        let env = try LocalTestEnv(now: { clockNow })
        let elsa = try env.seedBaby(name: "Elsa", birthDate: "2026-06-30", dueDate: "2026-07-07")
        _ = try env.seedBaby(name: "Maja", birthDate: "2026-07-20")
        env.defaults.set(elsa.id.uuidString, forKey: TodayStore.selectedBabyKey)

        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { clockNow })
        await store.start()
        await store.loadDevelopment()

        // Due 2026-07-07: day 23, week 3, leap 1 five days off.
        let card = store.developmentCard(today: today)
        #expect(card?.note?.note.key == "week3")
        #expect(card?.leap?.number == 1)
        #expect(card?.leap?.daysUntilStart == 5)
    }

    @Test func theCardRecomputesForTheSelectedBaby() async throws {
        let now = Mutex(clockNow)
        let env = try LocalTestEnv(now: { now.withLock { $0 } })
        let elsa = try env.seedBaby(name: "Elsa", birthDate: "2026-06-30", dueDate: "2026-07-07")
        now.withLock { $0 = $0.addingTimeInterval(1) }
        let maja = try env.seedBaby(name: "Maja", birthDate: "2026-07-20")
        _ = try env.store.setLeapMark(babyId: maja.id, leapNumber: 7, mark: .inProgress)

        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { clockNow })
        await store.start()
        await store.loadDevelopment()

        // Maja (newest): day 10, and her leap 7 is marked in progress.
        #expect(store.developmentCard(today: today)?.note?.note.key == "week1")
        #expect(store.developmentCard(today: today)?.leap?.number == 7)

        await store.selectBaby(elsa.id)
        // Before Elsa's own read, her card ignores Maja's marks and due date.
        #expect(store.developmentCard(today: today)?.leap?.number == 1)
        #expect(store.developmentCard(today: today)?.note?.note.key == "week4")
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today)?.note?.note.key == "week3")
    }

    @Test func trackingOffHidesTheCard() async throws {
        let env = try LocalTestEnv(now: { clockNow })
        _ = try env.seedBaby(name: "Elsa", birthDate: "2026-06-30")
        var prefs = HouseholdPreferences.default
        prefs.trackDevelopment = false
        _ = try env.store.updatePreferences(prefs)

        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { clockNow })
        await store.start()
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today) == nil)
    }

    @Test func repeatedReadsReuseTheCachedCard() async throws {
        let env = try LocalTestEnv(now: { clockNow })
        _ = try env.seedBaby(name: "Elsa", birthDate: "2026-06-30", dueDate: "2026-07-07")
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { clockNow })
        await store.start()
        await store.loadDevelopment()

        let first = store.developmentCard(today: today)
        for _ in 0..<5 { #expect(store.developmentCard(today: today) == first) }
        #expect(store.developmentCardComputations == 1)
    }

    @Test func everyInputInvalidatesTheCache() async throws {
        let now = Mutex(clockNow)
        let env = try LocalTestEnv(now: { now.withLock { $0 } })
        let elsa = try env.seedBaby(name: "Elsa", birthDate: "2026-06-30", dueDate: "2026-07-07")
        now.withLock { $0 = $0.addingTimeInterval(1) }
        let maja = try env.seedBaby(name: "Maja", birthDate: "2026-07-20")
        let store = TodayStore(session: env.session, defaults: env.defaults, clock: { clockNow })
        await store.start()
        await store.loadDevelopment()

        // Maja (newest): day 10, no marks yet.
        #expect(store.developmentCard(today: today)?.note?.note.key == "week1")
        #expect(store.developmentCardComputations == 1)

        // Marks: loadDevelopment() reads a new mark.
        _ = try env.store.setLeapMark(babyId: maja.id, leapNumber: 7, mark: .inProgress)
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today)?.leap?.number == 7)
        #expect(store.developmentCardComputations == 2)

        // Today rolls over.
        #expect(store.developmentCard(today: "2026-08-20")?.note?.note.key == "week4")
        #expect(store.developmentCardComputations == 3)

        // Baby switch.
        await store.selectBaby(elsa.id)
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today)?.note?.note.key == "week3")
        #expect(store.developmentCardComputations == 4)

        // Birth date edit (after the refresh re-reads the household).
        try env.store.updateBaby(
            id: elsa.id, name: "Elsa", birthDate: "2026-06-23", dueDate: nil, avatarColor: elsa.avatarColor)
        await store.refresh()
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today)?.note?.note.key == "week5")
        #expect(store.developmentCardComputations == 5)

        // Tracking switched off.
        var prefs = HouseholdPreferences.default
        prefs.trackDevelopment = false
        _ = try env.store.updatePreferences(prefs)
        await store.refresh()
        #expect(store.developmentCard(today: today) == nil)
        #expect(store.developmentCardComputations == 6)
    }

    // MARK: The dismissed line (SWF-189)

    @Test func aDismissedLineStaysHiddenForThatBabyAlsoAfterARelaunch() async throws {
        let now = Mutex(clockNow)
        let env = try LocalTestEnv(now: { now.withLock { $0 } })
        let elsa = try env.seedBaby(name: "Elsa", birthDate: "2026-06-30")
        now.withLock { $0 = $0.addingTimeInterval(1) }
        let maja = try env.seedBaby(name: "Maja", birthDate: "2026-06-30")
        let store = TodayStore(session: env.session, clock: { clockNow })
        await store.start()
        await store.loadDevelopment()
        #expect(store.selectedBabyId == maja.id)

        let card = try #require(store.developmentLine(today: today))
        store.dismissDevelopment(card)
        #expect(store.developmentLine(today: today) == nil)
        // The Sleep plan's leap note reads the card itself.
        #expect(store.developmentCard(today: today) == card)
        #expect(SleepPlanLeapNote(store.developmentCard(today: today)) == .underWay(leap: 1))
        await store.loadDevelopment()
        #expect(store.developmentLine(today: today) == nil)

        await store.selectBaby(elsa.id)
        await store.loadDevelopment()
        #expect(store.developmentLine(today: today) != nil)
        await store.selectBaby(maja.id)

        // A new session on the same defaults.
        let session = AppSession(store: env.store, profile: LocalProfileStore(defaults: env.defaults))
        let relaunched = TodayStore(session: session, clock: { clockNow })
        await relaunched.start()
        #expect(relaunched.selectedBabyId == maja.id)
        await relaunched.loadDevelopment()
        #expect(relaunched.developmentLine(today: today) == nil)
        #expect(relaunched.developmentLine(today: "2026-08-04")?.note?.note.key == "week5")
    }

    @Test func aDismissedLineIsHiddenBeforeAndAfterTheDueDateIsRead() async throws {
        let env = try LocalTestEnv(now: { clockNow })
        let elsa = try env.seedBaby(name: "Elsa", birthDate: "2026-06-30", dueDate: "2026-07-07")
        env.session.profile.setDevelopmentDismissal(DevelopmentDismissal(noteKey: "week3", leaps: []), for: elsa.id)
        let store = TodayStore(session: env.session, clock: { clockNow })
        await store.start()
        // Counted from the birth date it would be week 4 and leap 1.
        #expect(store.developmentCard(today: today)?.note?.note.key == "week4")
        #expect(store.developmentLine(today: today) == nil)
        await store.loadDevelopment()
        #expect(store.developmentCard(today: today)?.note?.note.key == "week3")
        #expect(store.developmentLine(today: today) == nil)
    }

    @Test func aLeapMarkedAsStartedBringsTheLineBack() async throws {
        let env = try LocalTestEnv(now: { clockNow })
        let elsa = try env.seedBaby(name: "Elsa", birthDate: "2026-07-20")
        let store = TodayStore(session: env.session, clock: { clockNow })
        await store.start()
        await store.loadDevelopment()
        store.dismissDevelopment(try #require(store.developmentLine(today: today)))
        _ = try env.store.setLeapMark(babyId: elsa.id, leapNumber: 1, mark: .inProgress)
        await store.loadDevelopment()
        store.dismissDevelopment(try #require(store.developmentLine(today: today)))
        #expect(store.developmentLine(today: today) == nil)
        _ = try env.store.setLeapMark(babyId: elsa.id, leapNumber: 1, mark: .completed)
        await store.loadDevelopment()
        #expect(store.developmentLine(today: today) == nil)
    }

    @Test func theLineAndTheAgesLinkFollowTheTrackingSwitch() async throws {
        let env = try LocalTestEnv(now: { clockNow })
        _ = try env.seedBaby(name: "Elsa", birthDate: "2026-06-30")
        let store = TodayStore(session: env.session, clock: { clockNow })
        await store.start()
        await store.loadDevelopment()
        #expect(store.tracksDevelopment)
        #expect(store.developmentLine(today: today) != nil)

        var prefs = HouseholdPreferences.default
        prefs.trackDevelopment = false
        _ = try env.store.updatePreferences(prefs)
        await store.refresh()
        #expect(!store.tracksDevelopment)
        #expect(store.developmentLine(today: today) == nil)
    }
}
