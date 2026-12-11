import Foundation
import Testing

@testable import BabyTabsCore

@Suite struct NightSleepRuleTests {
    private typealias F = SleepFixture
    private let day = "2026-11-20"

    private func night(_ from: String, _ to: String, endDay: String? = nil) -> Bool {
        NightSleepRule.isNight(start: F.at(day, from), end: F.at(endDay ?? day, to))
    }

    @Test func aDaytimeNapIsNotNight() { #expect(!night("13:00", "13:40")) }
    @Test func aSleepAcrossMidnightIsNight() { #expect(night("21:30", "06:00", endDay: "2026-11-21")) }
    @Test func endingExactlyAt22IsANap() { #expect(!night("21:00", "22:00")) }
    @Test func endingOneMinutePast22IsNight() { #expect(night("21:00", "22:01")) }
    @Test func endingAt2159IsANap() { #expect(!night("21:00", "21:59")) }
    @Test func startingAt0500IsANap() { #expect(!night("05:00", "06:00")) }
    @Test func startingAt0459IsNight() { #expect(night("04:59", "06:00")) }
    @Test func anEarlyMorningWakingIsNight() { #expect(night("02:10", "03:00")) }
    @Test func aLateEveningStartIsNight() { #expect(night("23:00", "23:30")) }

    /// The engine segments nights with this rule; a night spanning DST keeps working.
    @Test func dstNightIsNight() {
        #expect(NightSleepRule.isNight(start: F.at("2026-10-24", "21:00"), end: F.at("2026-10-25", "06:00")))
    }
}

@Suite struct DailyTotalsNightSplitTests {
    private typealias F = SleepFixture

    private func sleep(_ start: Date, _ end: Date?, dayMinutes: Int? = nil) -> TimelineEvent {
        let minutes = Int(((end ?? start).timeIntervalSince(start) / 60).rounded())
        return TimelineEvent(
            id: UUID().uuidString, at: start, endedAt: end, detail: .sleep(durationMinutes: minutes),
            loggedByInitial: "A", dayMinutes: dayMinutes)
    }

    /// AC6: a 22:00–06:10 night crossing into the day plus two 30-min naps.
    @Test func splitsANightAndTwoNaps() {
        let events = [
            sleep(F.at("2026-11-19", "22:00"), F.at("2026-11-20", "06:10"), dayMinutes: 370),
            sleep(F.at("2026-11-20", "10:00"), F.at("2026-11-20", "10:30")),
            sleep(F.at("2026-11-20", "14:00"), F.at("2026-11-20", "14:30")),
        ]
        let now = F.at("2026-11-20", "18:00")
        let t = TodayRules.buildDailyTotals(events, now: now, fetchedAt: now)
        #expect(t.sleepMinutes == 430 && t.sleepCount == 3)
        #expect(t.nightMinutes == 370 && t.napMinutes == 60 && t.napCount == 2)
    }

    /// A running sleep is classified on start…now: an evening sleep turns night at 22:00.
    @Test func classifiesARunningSleepOnStartToNow() {
        let fetched = F.at("2026-11-20", "21:30")
        let events = [sleep(F.at("2026-11-20", "21:00"), nil, dayMinutes: 30)]
        let before = TodayRules.buildDailyTotals(events, now: F.at("2026-11-20", "21:50"), fetchedAt: fetched)
        #expect(before.napMinutes == 50 && before.napCount == 1 && before.nightMinutes == 0)
        let after = TodayRules.buildDailyTotals(events, now: F.at("2026-11-20", "22:10"), fetchedAt: fetched)
        #expect(after.nightMinutes == 70 && after.napCount == 0 && after.napMinutes == 0)
    }
}
