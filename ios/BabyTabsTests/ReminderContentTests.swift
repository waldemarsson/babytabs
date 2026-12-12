import BabyTabsCore
import Foundation
import Testing
import UserNotifications

@testable import BabyTabs

/// SWF-69 AC7: reminder copy in English and Swedish, whatever the device language.
@MainActor
struct ReminderContentTests {
    private let elsa = UUID()
    private let day = "2026-12-11"

    private func reminder(
        _ kind: ReminderKind, name: String = "Elsa", window: (String, String)? = ("13:00", "13:30"),
        multiple: Bool = false
    ) -> PlannedReminder {
        PlannedReminder(
            id: ReminderPlanner.id(kind, babyId: elsa), kind: kind, babyId: elsa, babyName: name,
            fireDate: SleepFixture.at(day, "12:40"),
            window: window.map {
                PredictedTimeWindow(
                    windowStart: SleepFixture.at(day, $0.0), pointEstimate: SleepFixture.at(day, $0.0),
                    windowEnd: SleepFixture.at(day, $0.1))
            }, multipleBabies: multiple)
    }

    private let en = ReminderContent(language: "en")
    private let sv = ReminderContent(language: "sv")

    @Test func napHeadsUp() {
        #expect(en.title(.nap) == "Nap window soon")
        #expect(en.body(reminder(.nap)) == "Elsa's next nap window opens around 13:00.")
        #expect(sv.title(.nap) == "Snart dags för tupplur")
        #expect(sv.body(reminder(.nap)) == "Elsas nästa tupplursfönster öppnar runt 13:00.")
    }

    @Test func bedtimeNamesTheBabyOnlyWithMoreThanOne() {
        let one = reminder(.bedtime, window: ("19:00", "19:30"))
        let two = reminder(.bedtime, window: ("19:00", "19:30"), multiple: true)
        #expect(en.title(.bedtime) == "Bedtime wind-down")
        #expect(en.body(one) == "Bedtime is usually around 19:00–19:30. Time to dim the lights.")
        #expect(en.body(two) == "Elsa's bedtime is usually around 19:00–19:30. Time to dim the lights.")
        #expect(sv.title(.bedtime) == "Nedvarvning inför läggdags")
        #expect(sv.body(one) == "Läggdags brukar vara runt 19:00–19:30. Dags att dämpa ljuset.")
        #expect(sv.body(two) == "Elsas läggdags brukar vara runt 19:00–19:30. Dags att dämpa ljuset.")
    }

    @Test func vitaminD() {
        #expect(en.title(.vitaminD) == "Vitamin D")
        #expect(en.body(reminder(.vitaminD, window: nil)) == "Elsa's daily vitamin D, when it suits you.")
        #expect(sv.title(.vitaminD) == "D-vitamin")
        #expect(sv.body(reminder(.vitaminD, window: nil)) == "Elsas dagliga D-vitamin, när det passar.")
    }

    @Test func actions() {
        #expect(
            [en.action("start-sleep"), en.action("snooze"), en.action("log-vitamin-d")] == [
                "Start sleep", "Snooze 15m", "Log Vitamin D",
            ])
        #expect(
            [sv.action("start-sleep"), sv.action("snooze"), sv.action("log-vitamin-d")] == [
                "Starta sömn", "Snooza 15 min", "Logga D-vitamin",
            ])
    }

    @Test(arguments: [("Elsa", "Elsas"), ("Max", "Max"), ("Agnes", "Agnes"), ("Liz", "Liz"), ("Ölla 🌙", "Ölla 🌙s")])
    func swedishGenitive(name: String, genitive: String) {
        #expect(
            sv.body(reminder(.vitaminD, name: name, window: nil)) == "\(genitive) dagliga D-vitamin, när det passar.")
        #expect(en.body(reminder(.vitaminD, name: name, window: nil)).hasPrefix("\(name)'s "))
    }

    @Test(arguments: ["en", "sv"])
    func calmCopyOnly(language: String) {
        let content = ReminderContent(language: language)
        let texts =
            ReminderKind.allCases.map(content.title)
            + [
                reminder(.nap), reminder(.bedtime), reminder(.bedtime, multiple: true),
                reminder(.vitaminD, window: nil),
            ].map(content.body) + ["start-sleep", "snooze", "log-vitamin-d"].map(content.action)
        for text in texts {
            #expect(!text.isEmpty)
            #expect(!text.contains("!"), "\(text)")
            for word in ["overdue", "late", "försenad"] { #expect(!text.lowercased().contains(word), "\(text)") }
        }
    }

    @Test func aLanguageSwitchRebuildsPendingContentAndButtons() async throws {
        let t = try ReminderTestEnv()
        await t.enable(ReminderSettings(napHeadsUp: true))
        #expect(t.center.request(t.id(.nap))?.content.title == "Nap window soon")
        try await t.session.updateAccount(name: "Alex", language: "sv")
        await t.reminders.settle()
        #expect(t.center.request(t.id(.nap))?.content.title == "Snart dags för tupplur")
        let sleep = t.center.categories.first { $0.identifier == ReminderScheduler.sleepCategory }
        #expect(sleep?.actions.map(\.title) == ["Starta sömn", "Snooza 15 min"])
        #expect(sleep?.actions.allSatisfy { $0.options.isEmpty } == true)
    }
}
