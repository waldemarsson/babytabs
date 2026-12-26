import BabyTabsCore
import Foundation
import SwiftData
import Testing
import UserNotifications

@testable import BabyTabs

/// SWF-180: a predicted time is on a 5-minute mark and the same on the Sleep card, the Sleep plan, the
/// reminders, the widgets and the Live Activity.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SleepPlanSurfacesTests {
    private static let day = "2026-11-20"
    private let en = TodayFormat(language: "en")

    /// One household at a fixed time, with a fake notification center and Lock Screen.
    @MainActor
    private final class Env {
        let now: Date
        let local: LocalTestEnv
        let center = FakeNotificationCenter()
        let lockScreen = FakeSleepLiveActivityClient()
        let session: AppSession
        let baby: Baby
        let today: TodayStore

        /// Two weeks of regular days, then a nap that ends off the mark, so the exact times are too.
        init(at hhmm: String) throws {
            let now = SleepFixture.at(SleepPlanSurfacesTests.day, hhmm)
            self.now = now
            local = try LocalTestEnv(now: { now })
            session = AppSession(
                store: local.store, profile: local.profile, notifications: center, liveActivity: lockScreen)
            baby = try local.seedBaby(birthDate: "2026-06-01")
            today = TodayStore(session: session, defaults: local.defaults, clock: { now })
            for sleep in SleepFixture.regularDays(before: SleepPlanSurfacesTests.day, count: 14) + [
                SleepFixture.sleep(SleepPlanSurfacesTests.day, "09:04", "10:17")
            ] {
                local.store.context.insert(
                    StoredEvent(
                        babyId: baby.id, type: "sleep", startTime: sleep.start, endTime: sleep.end,
                        createdAt: sleep.start, updatedAt: sleep.start, loggedByName: "Alex", dataJSON: "{}"))
            }
            try local.store.context.save()
        }

        func widget() throws -> SleepWidgetSnapshot {
            let input = SleepWidgetBabyInput(
                id: baby.id, name: baby.name, birthDate: baby.birthDate,
                sleeps: try local.store.sleepIntervalsForPrediction(babyId: baby.id, asOf: now),
                activeSleepEventId: try local.store.today(babyId: baby.id).lastSleep.flatMap {
                    $0.isActive ? $0.eventId.flatMap(UUID.init(uuidString:)) : nil
                })
            let entries = SleepWidgetTimelineBuilder.buildTimeline(
                tracksSleep: true, babies: [input], configuredBabyId: nil, selectedBabyId: nil,
                showsNapPrediction: true, now: now, zone: AppTimeZone.current)
            guard case .ready(let snapshot) = try #require(entries.first).content else {
                throw FlowError.general(CocoaError(.featureUnsupported))
            }
            return snapshot
        }

        func card() -> SleepTrack? {
            SleepTrack.forCard(today.sleepPrediction, runningSince: nil, awakeSince: nil, now: now)
        }
    }

    private func onMark(_ date: Date) -> Bool {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 300) == 0
    }

    @Test("awake: the next nap on the card, the plan, the widget and in its reminder")
    func nextNap() async throws {
        let env = try Env(at: "11:00")
        await env.today.start()
        let plan = try #require(env.today.sleepPrediction)
        let nap = try #require(plan.nextNap)
        #expect(onMark(nap.windowStart) && onMark(nap.windowEnd))
        let window = en.timeWindow(nap.windowStart, nap.windowEnd)

        let card = try #require(env.card())
        #expect(card.windowStart == nap.windowStart && card.windowEnd == nap.windowEnd)
        let column = try #require(
            en.sleepColumns(runningSince: nil, awakeSince: card.start, track: card, now: env.now).first)
        #expect(column.label == "Next nap" && column.value == window)
        #expect(en.sleepPlanLines(plan, daySleep: nil).first?.value == window)

        let widget = try env.widget()
        #expect(widget.target == .nap)
        #expect(widget.window?.windowStart == nap.windowStart && widget.window?.windowEnd == nap.windowEnd)

        env.local.profile.setReminders(ReminderSettings(napHeadsUp: true, napLeadMinutes: 20, bedtime: true))
        await env.session.reminders?.settle()
        let reminder = try #require(env.center.request(ReminderPlanner.id(.nap, babyId: env.baby.id)))
        #expect(ReminderScheduler.fireDate(reminder) == nap.windowStart.addingTimeInterval(-20 * 60))
        #expect(reminder.content.body.contains(TodayFormat.clockTime(nap.windowStart)))
        let bed = try #require(plan.projectedBedtime)
        let windDown = try #require(env.center.request(ReminderPlanner.id(.bedtime, babyId: env.baby.id)))
        #expect(windDown.content.body.contains(TodayFormat.clockTime(bed.windowStart)))
        #expect(windDown.content.body.contains(TodayFormat.clockTime(bed.windowEnd)))
    }

    @Test("asleep: the expected wake on the card, the plan, the widget and the Live Activity")
    func expectedWake() async throws {
        let env = try Env(at: "12:43")
        _ = try await env.session.startSleep(babyId: env.baby.id)
        await env.session.liveActivities?.settle()
        await env.today.start()
        let plan = try #require(env.today.sleepPrediction)
        let wake = try #require(plan.expectedWake)
        #expect(onMark(wake.windowStart) && onMark(wake.pointEstimate) && onMark(wake.windowEnd))

        let card = try #require(env.card())
        #expect(card.windowStart == wake.windowStart && card.windowEnd == wake.windowEnd)
        let column = try #require(
            en.sleepColumns(runningSince: env.now, awakeSince: nil, track: card, now: env.now).last)
        #expect(column.label == "Usually wakes" && column.value == TodayFormat.clockTime(wake.pointEstimate))
        #expect(
            en.sleepPlanLines(plan, daySleep: nil).first?.value == "around \(TodayFormat.clockTime(wake.pointEstimate))"
        )
        #expect(try env.widget().window == wake)
        let state = try #require(env.lockScreen.states.first)
        #expect(state.expectedWakeStart == wake.windowStart && state.expectedWakeEnd == wake.windowEnd)
        #expect(state.watchWakeLabel == "wake ~\(TodayFormat.clockTime(wake.pointEstimate))")
    }
}
