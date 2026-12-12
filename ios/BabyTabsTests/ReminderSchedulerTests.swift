import BabyTabsCore
import Foundation
import Testing
import UserNotifications

@testable import BabyTabs

/// SWF-69 AC4: pending and delivered reminders follow local and synced data.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ReminderSchedulerTests {
    private let sleepOnly = ReminderSettings(napHeadsUp: true, bedtime: true)

    @Test func schedulesTheNapHeadsUpAndWindDownWithTheirTriggers() async throws {
        let t = try ReminderTestEnv()
        await t.enable(sleepOnly)
        let nap = try #require(t.center.request(t.id(.nap)))
        let fire = try #require(ReminderScheduler.fireDate(nap))
        #expect(fire > t.clock.now)
        let trigger = try #require(nap.trigger as? UNCalendarNotificationTrigger)
        #expect(!trigger.repeats)
        let triggerDate = try #require(Calendar(identifier: .gregorian).date(from: trigger.dateComponents))
        #expect(abs(triggerDate.timeIntervalSince(fire)) < 1)
        #expect(nap.content.categoryIdentifier == ReminderScheduler.sleepCategory)
        #expect(nap.content.threadIdentifier == t.baby.id.uuidString)
        #expect(nap.content.interruptionLevel == .active)
        #expect(nap.content.userInfo["babyId"] as? String == t.baby.id.uuidString)
        #expect(t.center.pendingIds.contains(t.id(.bedtime)))
    }

    @Test func startingASleepRemovesPendingAndDeliveredSleepReminders() async throws {
        let t = try ReminderTestEnv()
        await t.enable(sleepOnly)
        t.center.deliver(t.id(.nap))
        _ = try await t.session.startSleep(babyId: t.baby.id)
        await t.reminders.settle()
        #expect(t.center.pendingIds.isEmpty)
        #expect(t.center.delivered.isEmpty)
    }

    @Test func stoppingASleepSchedulesTheNextNapHeadsUp() async throws {
        let t = try ReminderTestEnv(at: "12:30")
        let sleep = try await t.session.startSleep(babyId: t.baby.id)
        await t.enable(sleepOnly)
        #expect(!t.center.pendingIds.contains(t.id(.nap)))
        t.clock.now = SleepFixture.at(ReminderTestEnv.day, "13:30")
        _ = try await t.session.stopSleep(eventId: sleep.id)
        await t.reminders.settle()
        let nap = try #require(t.center.request(t.id(.nap)))
        #expect(try #require(ReminderScheduler.fireDate(nap)) > t.clock.now)
    }

    @Test func anotherCaregiversSyncedSleepCancelsThisPhonesNapReminder() async throws {
        let t = try ReminderTestEnv(sync: true)
        await t.enable(sleepOnly)
        t.center.deliver(t.id(.bedtime))
        #expect(t.center.pendingIds.contains(t.id(.nap)))
        try await t.remoteInsert(.sleep, start: t.clock.now, end: nil)
        #expect(t.center.pendingIds.isEmpty)
        #expect(t.center.delivered.isEmpty)
    }

    @Test func aSyncedDoseDropsTodaysVitaminDReminder() async throws {
        let t = try ReminderTestEnv(sync: true)
        await t.enable(ReminderSettings(vitaminD: true, vitaminDMinute: 11 * 60))
        let today = t.id(.vitaminD, date: ReminderTestEnv.day)
        #expect(t.center.pendingIds.count == 7)
        t.center.deliver(today)
        try await t.remoteInsert(.vitamind, start: t.clock.now, end: nil)
        #expect(!t.center.pendingIds.contains(today))
        #expect(t.center.pendingIds.count == 6)
        #expect(t.center.delivered.isEmpty)
    }

    @Test func turningAReminderOffRemovesItsRequests() async throws {
        let t = try ReminderTestEnv()
        await t.enable(ReminderSettings(napHeadsUp: true, bedtime: true, vitaminD: true))
        await t.enable(ReminderSettings(napHeadsUp: false, bedtime: true, vitaminD: true))
        #expect(!t.center.pendingIds.contains(t.id(.nap)))
        #expect(t.center.pendingIds.contains(t.id(.bedtime)))
        t.env.profile.setShowsNapPrediction(false)
        await t.reminders.settle()
        #expect(!t.center.pendingIds.contains(t.id(.bedtime)))
        await t.enable(ReminderSettings())
        #expect(t.center.pendingIds.isEmpty)
    }

    @Test func deletingABabyRemovesItsRequests() async throws {
        let t = try ReminderTestEnv()
        let other = try t.env.seedBaby(name: "Max")
        await t.enable(ReminderSettings(vitaminD: true, vitaminDMinute: 11 * 60))
        #expect(t.center.pendingIds.contains(t.id(.vitaminD, other, date: ReminderTestEnv.day)))
        try await t.session.removeBaby(id: other.id)
        await t.reminders.settle()
        #expect(t.center.pendingIds.count == 7)
        #expect(t.center.pendingIds.allSatisfy { $0.contains(t.baby.id.uuidString) })
    }

    @Test func deletingTheHouseholdRemovesEverything() async throws {
        let t = try ReminderTestEnv()
        await t.enable(ReminderSettings(napHeadsUp: true, vitaminD: true))
        try await t.session.deleteHousehold()
        await t.reminders.settle()
        #expect(t.center.pendingIds.isEmpty)
    }

    @Test func deniedNotificationsScheduleNothing() async throws {
        let t = try ReminderTestEnv(status: .denied)
        await t.enable(ReminderSettings(napHeadsUp: true, vitaminD: true))
        #expect(t.center.pendingIds.isEmpty)
        #expect(t.reminders.isDenied)
    }

    @Test func anUnchangedRefreshLeavesRequestsAlone() async throws {
        let t = try ReminderTestEnv()
        await t.enable(sleepOnly)
        let before = t.center.pending.map { ObjectIdentifier($0) }
        t.reminders.setNeedsRefresh()
        await t.reminders.settle()
        #expect(t.center.pending.map { ObjectIdentifier($0) } == before)
    }

    /// Review M1: with every reminder off (a default install, every UI test) saves never reach the
    /// notification center; turning the last one off cleans up once, then stops.
    @Test func aDefaultInstallNeverTouchesTheNotificationCenter() async throws {
        let t = try ReminderTestEnv()
        t.session.reminders?.setNeedsRefresh()
        _ = try await t.session.startSleep(babyId: t.baby.id)
        await t.reminders.settle()
        #expect(t.center.calls == 0)

        await t.enable(ReminderSettings(vitaminD: true))
        #expect(!t.center.pendingIds.isEmpty)
        await t.enable(ReminderSettings())
        #expect(t.center.pendingIds.isEmpty)
        let afterCleanup = t.center.calls
        _ = try await t.session.logVitaminD(babyId: t.baby.id)
        await t.reminders.settle()
        #expect(t.center.calls == afterCleanup)
    }
}
