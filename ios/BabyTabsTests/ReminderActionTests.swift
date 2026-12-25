import BabyTabsCore
import CloudKit
import Foundation
import Testing
import UserNotifications

@testable import BabyTabs

/// SWF-69 AC5 (actions) and AC6 (background-safe launch).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ReminderActionTests {
    private func content(_ t: ReminderTestEnv, _ kind: ReminderKind) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Nap window soon"
        content.body = "Elsa's next nap window opens around 12:30."
        content.categoryIdentifier = ReminderScheduler.sleepCategory
        content.userInfo = ["babyId": t.baby.id.uuidString, "kind": kind.rawValue, "fireAt": 0.0]
        return content
    }

    private func runningSleeps(_ t: ReminderTestEnv) throws -> Int {
        try t.store.sleepIntervalsForPrediction(babyId: t.baby.id, asOf: t.clock.now).filter { $0.end == nil }.count
    }

    @Test func buttonsMapToActions() throws {
        let t = try ReminderTestEnv()
        let nap = content(t, .nap)
        guard case .startSleep(let id) = ReminderAction(actionIdentifier: "start-sleep", content: nap) else {
            Issue.record("start-sleep")
            return
        }
        #expect(id == t.baby.id)
        guard case .logVitaminD = ReminderAction(actionIdentifier: "log-vitamin-d", content: nap),
            case .snooze = ReminderAction(actionIdentifier: "snooze", content: nap),
            case .open(let opened) = ReminderAction(
                actionIdentifier: UNNotificationDefaultActionIdentifier, content: nap)
        else {
            Issue.record("log-vitamin-d, snooze or default")
            return
        }
        #expect(opened == t.baby.id)
        #expect(ReminderAction(actionIdentifier: UNNotificationDismissActionIdentifier, content: nap) == nil)
        #expect(ReminderAction(actionIdentifier: "start-sleep", content: UNNotificationContent()) == nil)
    }

    @Test func startSleepStartsOnceAndIgnoresARunningSleep() async throws {
        let t = try ReminderTestEnv()
        await t.session.handleReminder(.startSleep(babyId: t.baby.id))
        #expect(try runningSleeps(t) == 1)
        await t.session.handleReminder(.startSleep(babyId: t.baby.id))
        #expect(try runningSleeps(t) == 1)
        // A baby deleted since: nothing happens.
        await t.session.handleReminder(.startSleep(babyId: UUID()))
    }

    @Test func logVitaminDLogsTodaysDoseOnce() async throws {
        let t = try ReminderTestEnv()
        await t.session.handleReminder(.logVitaminD(babyId: t.baby.id))
        #expect(try t.store.today(babyId: t.baby.id).vitaminD != nil)
        await t.session.handleReminder(.logVitaminD(babyId: t.baby.id))
        #expect(
            try t.store.events(babyId: t.baby.id, date: ReminderTestEnv.day).filter {
                if case .vitaminD = $0.detail { true } else { false }
            }.count == 1)
    }

    @Test func snoozeRepeatsTheContentOnceInFifteenMinutesUntilTheSleepStarts() async throws {
        let t = try ReminderTestEnv()
        await t.enable(ReminderSettings(napHeadsUp: true))
        await t.session.handleReminder(.snooze(content(t, .nap)))
        await t.reminders.settle()
        let snoozed = try #require(t.center.request(ReminderPlanner.snoozeId(.nap, babyId: t.baby.id)))
        #expect(snoozed.content.body == "Elsa's next nap window opens around 12:30.")
        #expect(snoozed.content.categoryIdentifier == ReminderScheduler.sleepCategory)
        #expect(ReminderScheduler.fireDate(snoozed) == t.clock.now.addingTimeInterval(15 * 60))
        await t.session.handleReminder(.startSleep(babyId: t.baby.id))
        await t.reminders.settle()
        #expect(t.center.request(snoozed.identifier) == nil)
    }

    @Test func aSnoozedVitaminDGoesOnceTheDoseIsLogged() async throws {
        let t = try ReminderTestEnv()
        await t.enable(ReminderSettings(vitaminD: true))
        await t.session.handleReminder(.snooze(content(t, .vitaminD)))
        let id = ReminderPlanner.snoozeId(.vitaminD, babyId: t.baby.id)
        await t.reminders.settle()
        #expect(t.center.pendingIds.contains(id))
        await t.session.handleReminder(.logVitaminD(babyId: t.baby.id))
        await t.reminders.settle()
        #expect(!t.center.pendingIds.contains(id))
    }

    @Test func openingSelectsTheBabyOnToday() async throws {
        let t = try ReminderTestEnv()
        await t.session.handleReminder(.open(babyId: t.baby.id))
        #expect(t.env.defaults.string(forKey: TodayStore.selectedBabyKey) == t.baby.id.uuidString)
        #expect(
            t.session.takeOpenBabyRequest() == OpenBabyRequest(babyId: t.baby.id, showsRunningSleep: false),
            "a reminder opens plain Today")
        #expect(t.session.takeOpenBabyRequest() == nil)
    }

    @Test func anActionBeforeTheSessionIsReadyWaitsForIt() async throws {
        let t = try ReminderTestEnv()
        let router = NotificationRouter()
        await router.route(.logVitaminD(babyId: t.baby.id))
        #expect(try t.store.today(babyId: t.baby.id).vitaminD == nil)
        router.session = t.session
        await router.settle()
        #expect(try t.store.today(babyId: t.baby.id).vitaminD != nil)
    }

    @Test func anActionWhileTheStoreFailedIsDropped() async throws {
        let t = try ReminderTestEnv()
        let router = NotificationRouter()
        router.storeFailed = true
        await router.route(.logVitaminD(babyId: t.baby.id))
        router.storeFailed = false
        router.session = t.session
        await router.settle()
        #expect(try t.store.today(babyId: t.baby.id).vitaminD == nil)
    }

    // MARK: AC6

    @Test func startingTwiceStartsSyncOnce() async throws {
        let env = try LocalTestEnv()
        final class Count { var value = 0 }
        let checks = Count()
        let sync = CloudSyncManager(
            store: env.store, transports: [:],
            accountStatus: {
                checks.value += 1
                return .noAccount
            })
        let session = AppSession(store: env.store, profile: env.profile, sync: sync)
        await session.start()
        await session.start()
        #expect(checks.value == 1)
    }

    @Test func launchSetsTheDelegateBeforeAnyWindow() {
        // The test host launched through `AppDelegate.didFinishLaunching`.
        #expect(UNUserNotificationCenter.current().delegate === AppLaunch.router)
    }

    @Test func launchStartsTheSessionWithoutAScene() async throws {
        let center = FakeNotificationCenter()
        let bootstrap = AppBootstrap(
            defaults: UserDefaults(suiteName: "launch-\(UUID().uuidString)")!,
            openContainer: { .success(try! LocalModelContainer.make(inMemory: true)) },
            prepareContainer: { _, _ in },
            makeSession: { container, profile in
                AppSession(
                    store: LocalStore(container: container, profile: profile), profile: profile, notifications: center)
            })
        let router = NotificationRouter()
        AppLaunch.start(bootstrap, router: router)
        let session = try #require(bootstrap.session)
        #expect(router.session === session)
        // `start()` runs in a task of its own.
        for _ in 0..<20 where session.screen == .launching { await Task.yield() }
        await session.reminders?.settle()
        #expect(session.screen != .launching)
        // Every reminder off: launch leaves the notification center alone (review M1).
        #expect(center.calls == 0)
        session.profile.setReminders(ReminderSettings(napHeadsUp: true))
        await session.reminders?.settle()
        #expect(center.categories.map(\.identifier).sorted() == ["sleep-reminder", "vitamind-reminder"])
    }

    @Test func launchWithAFailedStoreDropsActions() {
        let bootstrap = AppBootstrap(
            defaults: UserDefaults(suiteName: "launch-\(UUID().uuidString)")!,
            openContainer: { .failure(StorageOpenError(category: .unknown, diagnosticCode: "")) },
            makeSession: { container, profile in
                AppSession(store: LocalStore(container: container, profile: profile), profile: profile)
            }, onFailure: { _ in })
        let router = NotificationRouter()
        AppLaunch.start(bootstrap, router: router)
        #expect(router.storeFailed)
        #expect(router.session == nil)
    }
}
