import BabyTabsCore
import Foundation
import Testing
import UserNotifications

@testable import BabyTabs

/// SWF-69 AC2: iOS is asked once, when the first reminder is turned on; refused, it stays off.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ReminderPermissionTests {
    @Test func theFirstReminderAsksOnceAndStaysOnWhenAllowed() async throws {
        let t = try ReminderTestEnv(status: .notDetermined)
        await t.session.updateReminders(ReminderSettings(napHeadsUp: true))
        #expect(t.center.authorizationRequests == 1)
        #expect(t.env.profile.reminders.napHeadsUp)
        await t.session.updateReminders(ReminderSettings(napHeadsUp: true, vitaminD: true))
        #expect(t.center.authorizationRequests == 1)
        #expect(t.env.profile.reminders.vitaminD)
        await t.reminders.settle()
        #expect(t.center.pendingIds.contains(t.id(.nap)))
    }

    @Test func refusedTheToggleReturnsToOffAndTheDeniedRowShows() async throws {
        let t = try ReminderTestEnv(status: .notDetermined)
        t.center.grantsOnRequest = false
        await t.session.updateReminders(ReminderSettings(napHeadsUp: true))
        #expect(t.center.authorizationRequests == 1)
        #expect(!t.env.profile.reminders.napHeadsUp)
        #expect(t.reminders.isDenied)
    }

    @Test func alreadyDeniedNeverShowsTheSystemPrompt() async throws {
        let t = try ReminderTestEnv(status: .denied)
        await t.session.updateReminders(ReminderSettings(vitaminD: true))
        #expect(t.center.authorizationRequests == 0)
        #expect(!t.env.profile.reminders.vitaminD)
        #expect(t.reminders.isDenied)
    }

    @Test func leadTimeAndTurningOffNeverAsk() async throws {
        let t = try ReminderTestEnv(status: .denied)
        await t.session.updateReminders(ReminderSettings(napLeadMinutes: 30, vitaminDMinute: 600))
        #expect(t.center.authorizationRequests == 0)
        #expect(t.env.profile.reminders == ReminderSettings(napLeadMinutes: 30, vitaminDMinute: 600))
    }

    @Test func withoutNotificationsSettingsStillSave() async throws {
        let env = try LocalTestEnv()
        await env.session.updateReminders(ReminderSettings(bedtime: true))
        #expect(env.profile.reminders.bedtime)
    }
}
