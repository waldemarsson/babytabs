import Foundation
import Testing

@testable import BabyTabsCore

/// The day rule (SWF-187): calendar days, a sleep across midnight split, night or nap decided on all of it.
/// Under the default 22:00–06:00 window unless a test says otherwise.
@Suite struct BabyDaysTests {
    private typealias F = SleepFixture
    private let day = "2026-11-20"
    private let before = "2026-11-19"
    private let after = "2026-11-21"

    private func days(
        _ sleeps: [SleepInterval], at now: Date, predicted: SleepPredictionState? = nil,
        window: NightWindow = .default
    ) -> BabyDays {
        BabyDays(sleeps: sleeps, now: now, predicted: predicted, window: window)
    }

    private func marked(_ kind: SleepKind, _ day: String, _ from: String, _ to: String?) -> SleepInterval {
        SleepInterval(start: F.at(day, from), end: to.map { F.at(day, $0) }, kind: kind)
    }

    /// Night minutes, nap minutes and naps.
    private func figures(_ rule: BabyDays, _ date: String) throws -> [Int] {
        let t = rule.sleepTotals(try BabyDay(date))
        #expect(t.minutes == t.nightMinutes + t.napMinutes)
        return [t.nightMinutes, t.napMinutes, t.napCount]
    }

    private var example: [SleepInterval] { [F.sleep(before, "19:30", "30:30"), F.sleep(day, "09:00", "10:15")] }

    @Test func aDayIsMidnightToMidnight() throws {
        let one = try BabyDay(day)
        #expect(one.start == F.at(day, "00:00") && one.end == F.at(after, "00:00"))
        #expect(BabyDay(containing: F.at(day, "23:59")) == one && BabyDay(containing: F.at(day, "00:00")) == one)
        #expect(BabyDay(containing: F.at(day, "24:00")).date == after)
        #expect(throws: (any Error).self) { try BabyDay("soon") }
    }

    // MARK: AC1–5

    @Test func atNoonTheNightCountsFromMidnight() throws {
        let rule = days(example, at: F.at(day, "12:00"))
        #expect(rule.current.date == day)
        #expect(try figures(rule, day) == [390, 75, 1])
        #expect(try figures(rule, before) == [270, 0, 0])
        #expect(rule.sleepTotals(rule.current).minutes == 465)
    }

    @Test func at2300TheEveningIsAdded() throws {
        let rule = days(example + [F.sleep(day, "19:30", nil)], at: F.at(day, "23:00"))
        #expect(rule.current.date == day)
        #expect(try figures(rule, day) == [600, 75, 1])
        #expect(rule.sleepTotals(rule.current).minutes == 675)
    }

    @Test func at0130TheDayStartsOver() throws {
        let rule = days(example + [F.sleep(day, "19:30", nil)], at: F.at(after, "01:30"))
        #expect(rule.current.date == after)
        #expect(try figures(rule, after) == [90, 0, 0])
        // Yesterday's part is complete, though the sleep goes on.
        #expect(try figures(rule, day) == [390 + 270, 75, 1])
    }

    @Test func aForgottenNightLeavesTheNap() throws {
        #expect(try figures(days([F.sleep(day, "09:00", "10:15")], at: F.at(day, "12:00")), day) == [0, 75, 1])
        #expect(try figures(days([], at: F.at(day, "12:00")), day) == [0, 0, 0])
    }

    /// 19:30–23:00, 23:20–02:00 and 02:20–06:30: only the middle piece is split.
    @Test func aNightInThreePieces() throws {
        let rule = days(
            [F.sleep(before, "19:30", "23:00"), F.sleep(before, "23:20", "26:00"), F.sleep(day, "02:20", "06:30")],
            at: F.at(day, "12:00"))
        #expect(try figures(rule, before) == [210 + 40, 0, 0])
        #expect(try figures(rule, day) == [120 + 250, 0, 0])
        #expect(rule.sleepTotals(rule.current).nightCount == 2)
        #expect(rule.sleepTotals(try BabyDay(before)).nightCount == 2)
    }

    @Test func aBedtimeAfterMidnightIsAllOnThatDay() throws {
        let rule = days([F.sleep(day, "00:40", "07:00")], at: F.at(day, "12:00"))
        #expect(try figures(rule, day) == [380, 0, 0])
        #expect(try figures(rule, before) == [0, 0, 0])
    }

    /// AC6: ending exactly at 00:00 leaves nothing on the next day; starting there leaves nothing before.
    @Test func midnightItselfIsNotShared() throws {
        let ends = F.sleep(before, "20:00", "24:00")
        let starts = F.sleep(day, "00:00", "05:00")
        let now = F.at(day, "12:00")
        #expect(try BabyDay(day).part(of: ends, now: now) == nil)
        #expect(try BabyDay(before).part(of: starts, now: now) == nil)
        #expect(try figures(days([ends, starts], at: now), before) == [240, 0, 0])
        #expect(try figures(days([ends, starts], at: now), day) == [300, 0, 0])
        #expect(days([ends], at: now).sleepTotals(try BabyDay(day)) == days([], at: now).sleepTotals(try BabyDay(day)))
    }

    /// AC5: one nap on each day, with that day's part.
    @Test func aNapMarkedByHandAcrossMidnightCountsOnEachDay() throws {
        let rule = days([marked(.nap, before, "23:30", "24:45")], at: F.at(day, "12:00"))
        #expect(try figures(rule, before) == [0, 30, 1])
        #expect(try figures(rule, day) == [0, 45, 1])
    }

    /// AC5: 21:00–00:20 is night by its 22:00–00:20, and so is the part that alone would be a nap's length.
    @Test func bothPartsKeepTheWholeSleepsKind() throws {
        let night = days([F.sleep(before, "17:00", "31:00")], at: F.at(day, "12:00"))
        #expect(try figures(night, before) == [420, 0, 0] && figures(night, day) == [420, 0, 0])
        let marked = days([marked(.night, before, "15:00", "16:00")], at: F.at(day, "12:00"))
        #expect(try figures(marked, before) == [60, 0, 0])
    }

    @Test func aRunningSleepFollowsThePredictionThenTheWindow() throws {
        let evening = [F.sleep(day, "19:30", nil)]
        #expect(try figures(days(evening, at: F.at(day, "20:00"), predicted: .nightSleep), day) == [30, 0, 0])
        #expect(try figures(days(evening, at: F.at(day, "20:00"), predicted: .asleep), day) == [0, 30, 1])
        #expect(try figures(days(evening, at: F.at(day, "22:01")), day) == [151, 0, 0])
    }

    @Test func aRunningSleepReachesTodayAtMidnightAndNoFurther() throws {
        let sleep = F.sleep(day, "19:30", nil)
        let midnight = F.at(after, "00:00")
        #expect(try BabyDay(after).part(of: sleep, now: midnight.addingTimeInterval(-1)) == nil)
        #expect(try BabyDay(after).part(of: sleep, now: midnight)?.duration == 0)
        #expect(try BabyDay(day).part(of: sleep, now: F.at(after, "08:00"))?.end == midnight)
    }

    @Test func aCustomNightWindow() throws {
        let early = try #require(NightWindow(startMinute: 19 * 60, endMinute: 8 * 60))
        let sleeps = [F.sleep(before, "18:45", "29:45"), F.sleep(day, "06:10", "07:30")]
        #expect(try figures(days(sleeps, at: F.at(day, "12:00"), window: early), day) == [345 + 80, 0, 0])
        #expect(try figures(days(sleeps, at: F.at(day, "12:00")), day) == [345, 80, 1])
    }

    /// Raw lengths are summed before rounding, and the total is what is shown for night plus naps.
    @Test func eachFigureIsRoundedOnce() throws {
        func piece(_ at: String, _ seconds: Double) -> SleepInterval {
            SleepInterval(start: F.at(day, at), end: F.at(day, at).addingTimeInterval(seconds))
        }
        let rule = days(
            [piece("01:00", 3624), piece("03:00", 3624), piece("10:00", 1830)], at: F.at(day, "12:00"))
        #expect(try figures(rule, day) == [121, 31, 1])
    }

    // MARK: AC22: time changes

    @Test(arguments: [("2026-03-28", "2026-03-29", 330), ("2026-10-24", "2026-10-25", 450)])
    func nightsAcrossATimeChange(evening: String, morning: String, minutes: Int) throws {
        let rule = days([F.sleep(evening, "19:30", "30:30")], at: F.at(morning, "12:00"))
        #expect(rule.current.date == morning)
        #expect(try figures(rule, evening) == [270, 0, 0])
        #expect(try figures(rule, morning) == [minutes, 0, 0])
    }

    /// Whatever the split, no minute is lost or counted twice.
    @Test(arguments: ["2026-03-29", "2026-10-25", "2026-11-20"])
    func theDaysAddUpToTheSleeps(middle: String) throws {
        let dates = try (-2...2).map { try AppTimeZone.addDays($0, to: middle) }
        let sleeps = [
            F.sleep(dates[0], "19:30", "30:30"), F.sleep(dates[1], "24:40", "30:00"),
            F.sleep(dates[2], "13:00", "14:00"), F.sleep(dates[2], "19:30", "24:30"),
            F.sleep(dates[2], "24:50", "30:30"),
        ]
        let rule = days(sleeps, at: F.at(dates[4], "12:00"))
        let all = try dates.map { try BabyDay($0) }
        for (one, next) in zip(all, all.dropFirst()) { #expect(one.end == next.start) }
        #expect(
            all.reduce(0) { $0 + rule.sleepTotals($1).minutes }
                == sleeps.reduce(0) { $0 + Int($1.end!.timeIntervalSince($1.start) / 60) })
    }

    @Test func daysFollowTheZoneTheyAreGiven() {
        let newYork = TimeZone(identifier: "America/New_York")!
        let rule = BabyDays(
            sleeps: [F.sleep(day, "19:30", nil, in: newYork)], now: F.at(day, "23:00", in: newYork), zone: newYork)
        #expect(rule.current.date == day && rule.sleepTotals(rule.current).nightMinutes == 210)
        let stockholm = BabyDays(sleeps: rule.sleeps, now: rule.now, zone: AppTimeZone.defaultZone)
        #expect(stockholm.current.date == after)
    }
}

extension SleepLiveActivityPlannerTests {
    /// AC20: naps are numbered within the calendar day the running nap started.
    @Test func theNapNumberCountsTheDayTheNapStarted() {
        let day = "2026-11-20"
        func ordinal(_ start: String, now: String, _ earlier: [SleepInterval]) -> Int {
            let running = SleepInterval(start: SleepFixture.at(day, start), end: nil, kind: .nap)
            return SleepLiveActivityPlanner.napOrdinal(
                BabyDays(sleeps: earlier + [running], now: SleepFixture.at(day, now)), running: running.start)
        }
        let evening = [SleepFixture.sleep(day, "09:00", "10:00"), SleepFixture.sleep(day, "17:00", "18:00")]
        #expect(ordinal("21:00", now: "21:30", evening) == 3)
        // Running on past midnight it keeps its number; one that starts after midnight is the new day's first.
        #expect(ordinal("23:50", now: "24:30", evening) == 3)
        #expect(ordinal("24:10", now: "24:30", evening) == 1)
    }
}
