import Foundation
import Testing

@testable import BabyTabsCore

/// The day rule (SWF-173), under the default 22:00–06:00 window unless a test says otherwise.
@Suite struct BabyDaysTests {
    private typealias F = SleepFixture
    private let day = "2026-11-20"
    private let before = "2026-11-19"
    private let after = "2026-11-21"

    private func days(
        _ sleeps: [SleepInterval], at now: Date, predicted: SleepPredictionState? = nil, tracked: Bool = true,
        window: NightWindow = .default
    ) -> BabyDays {
        BabyDays(sleeps: sleeps, now: now, predicted: predicted, waitsForBedtime: tracked, window: window)
    }

    private func marked(_ kind: SleepKind, _ day: String, _ from: String, _ to: String?) -> SleepInterval {
        SleepInterval(start: F.at(day, from), end: to.map { F.at(day, $0) }, kind: kind)
    }

    // MARK: AC1–5

    @Test func morningCountsTheWholeNightAndTheNap() {
        let rule = days([F.sleep(before, "19:30", "30:30"), F.sleep(day, "09:00", "10:15")], at: F.at(day, "12:00"))
        let current = rule.current
        #expect(current.date == day && current.start == F.at(before, "19:30"))
        #expect(current.hasBedtime && !current.isTonight && current.end == nil)
        let t = rule.sleepTotals(current)
        #expect(t.nightMinutes == 660 && t.napMinutes == 75 && t.napCount == 1 && t.minutes == 735)
    }

    @Test func nightCountsBothPieces() {
        let rule = days([F.sleep(day, "19:30", "24:30"), F.sleep(day, "24:50", nil)], at: F.at(after, "03:00"))
        #expect(rule.current.date == after && rule.current.isTonight)
        let t = rule.sleepTotals(rule.current)
        #expect(t.nightMinutes == 430 && t.nightCount == 2 && t.longestStretchMinutes == 300 && t.napCount == 0)
    }

    @Test func aWakingKeepsTonightUntilTheWindowEnds() {
        let night = [F.sleep(day, "19:30", "24:30")]
        #expect(days(night, at: F.at(after, "00:40")).current.isTonight)
        #expect(days(night, at: F.at(after, "05:59")).current.isTonight)
        let morning = days(night, at: F.at(after, "06:00")).current
        #expect(!morning.isTonight && morning.date == after)
    }

    @Test func noNightLoggedStartsAtTheWindow() {
        let rule = days([F.sleep(day, "09:00", "10:15")], at: F.at(day, "12:00"))
        #expect(rule.current.start == F.at(before, "22:00") && !rule.current.hasBedtime)
        let t = rule.sleepTotals(rule.current)
        #expect(t.nightMinutes == 0 && t.minutes == 75)
    }

    @Test func noSleepAtAll() {
        #expect(days([], at: F.at(day, "12:00")).current.date == day)
        #expect(days([], at: F.at(day, "23:00")).current.date == day)
        #expect(days([], at: F.at(after, "05:59")).current.date == day)
        #expect(days([], at: F.at(after, "06:00")).current.date == after)
    }

    // MARK: Which day an event belongs to

    @Test func aFeedWhileStillUpStaysOnTheOldDay() {
        let feed = F.at(day, "22:15")
        let nap = F.sleep(day, "21:00", "21:50")
        let waiting = days([nap], at: F.at(day, "22:30"))
        #expect(waiting.current.date == day && waiting.date(of: feed) == day)
        let asleep = days([nap, F.sleep(day, "22:40", nil)], at: F.at(day, "23:30"))
        #expect(asleep.current.date == after && asleep.current.start == F.at(day, "22:40"))
        #expect(asleep.date(of: feed) == day && asleep.date(of: nap.start) == day)
        // Never logged: from the window's end the evening counts from 22:00.
        let unlogged = days([nap], at: F.at(after, "06:00"))
        #expect(unlogged.date(of: feed) == after && unlogged.date(of: nap.start) == day)
    }

    @Test func bedtimeAfterMidnight() {
        let night = F.sleep(day, "24:40", "31:00")
        let up = days([], at: F.at(after, "00:20"))
        #expect(up.current.date == day && up.lastChartDate == day)
        let rule = days([night], at: F.at(after, "12:00"))
        #expect(rule.current.start == F.at(after, "00:40"))
        #expect(rule.date(of: F.at(after, "00:20")) == day)
        #expect(rule.day(day)?.end == F.at(after, "00:40"))
        #expect(rule.day(day)?.contains(F.at(after, "00:20")) == true)
    }

    @Test func aNapMarkedByHandAcrossTheWindowsStart() {
        let nap = marked(.nap, day, "21:30", "22:20")
        #expect(days([marked(.nap, day, "21:30", nil)], at: F.at(day, "22:10")).current.date == day)
        #expect(days([nap], at: F.at(day, "22:30")).current.date == day)
        let rule = days([nap, F.sleep(day, "22:50", nil)], at: F.at(day, "23:00"))
        #expect(rule.current.start == F.at(day, "22:50") && rule.date(of: nap.start) == day)
    }

    @Test func aSleepMarkedNightInTheAfternoonIsBedtime() {
        let sleeps = [F.sleep(before, "19:30", "30:30"), marked(.night, day, "15:00", "16:00")]
        let rule = days(sleeps, at: F.at(day, "17:00"))
        #expect(rule.current.date == after && rule.current.isTonight && rule.current.start == F.at(day, "15:00"))
        #expect(rule.lastChartDate == day)
        #expect(rule.day(day)?.end == F.at(day, "15:00"))
        #expect(rule.date(of: F.at(day, "14:59")) == day)
    }

    @Test func aRunningSleepFollowsThePredictionThenTheWindow() {
        let evening = [F.sleep(before, "19:30", "30:30"), F.sleep(day, "19:30", nil)]
        #expect(days(evening, at: F.at(day, "20:00"), predicted: .nightSleep).current.isTonight)
        #expect(days(evening, at: F.at(day, "20:00"), predicted: .asleep).current.date == day)
        #expect(days(evening, at: F.at(day, "20:00")).current.date == day)
        #expect(
            days(evening, at: F.at(day, "22:01")).current
                == BabyDay(
                    date: after, start: F.at(day, "19:30"), isTonight: true))
    }

    /// While a sleep runs, the day it belongs to goes on, also past the window's end.
    @Test func aRunningNightKeepsTonightInTheMorning() {
        let rule = days([F.sleep(before, "19:30", nil)], at: F.at(day, "08:00"))
        #expect(rule.current.isTonight && rule.current.date == day)
    }

    @Test func withSleepTrackingOffTheDayChangesWhenTheWindowOpens() {
        #expect(days([], at: F.at(day, "21:59"), tracked: false).current.date == day)
        let night = days([], at: F.at(day, "22:00"), tracked: false).current
        #expect(night.date == after && !night.isTonight && night.start == F.at(day, "22:00"))
    }

    @Test func aCustomNightWindow() throws {
        let early = try #require(NightWindow(startMinute: 19 * 60, endMinute: 8 * 60))
        let sleeps = [F.sleep(before, "18:45", "29:45"), F.sleep(day, "06:10", "07:30")]
        let up = days(sleeps, at: F.at(day, "07:45"), window: early)
        #expect(up.current.isTonight && up.sleepTotals(up.current).nightCount == 2)
        #expect(!days(sleeps, at: F.at(day, "08:00"), window: early).current.isTonight)
        #expect(days([], at: F.at(day, "12:00"), window: early).current.start == F.at(before, "19:00"))
    }

    // MARK: AC9: the days around the current one

    @Test func theDayBeforeTonightEndsAtBedtime() {
        let rule = days(
            [F.sleep(before, "19:30", "30:30"), marked(.night, day, "19:40", nil)], at: F.at(day, "20:00"))
        #expect(rule.current.date == after && rule.lastChartDate == day)
        #expect(
            rule.day(day) == BabyDay(date: day, start: F.at(before, "19:30"), end: F.at(day, "19:40")))
    }

    // MARK: AC15: time changes

    @Test(arguments: [("2026-03-28", "2026-03-29", 600), ("2026-10-24", "2026-10-25", 720)])
    func nightsAcrossATimeChange(evening: String, morning: String, minutes: Int) {
        let rule = days([F.sleep(evening, "19:30", "30:30")], at: F.at(morning, "12:00"))
        #expect(rule.current.date == morning)
        #expect(rule.sleepTotals(rule.current).nightMinutes == minutes)
    }

    /// Every event is on exactly one day: `date(of:)` agrees with one day's range, and only one.
    @Test(arguments: ["2026-03-29", "2026-10-25", "2026-11-20"])
    func everyEventIsOnExactlyOneDay(middle: String) throws {
        let dates = try (-3...3).map { try AppTimeZone.addDays($0, to: middle) }
        // Logged, after midnight, missing, and marked by hand; the last two evenings are unlogged.
        let sleeps = [
            F.sleep(dates[0], "19:30", "30:30"), F.sleep(dates[1], "24:40", "30:00"),
            F.sleep(dates[2], "19:30", "24:30"), F.sleep(dates[2], "24:50", "30:30"),
            marked(.night, dates[3], "18:00", "19:00"), F.sleep(dates[3], "21:00", "29:00"),
        ]
        let rule = days(sleeps, at: F.at(dates[6], "12:00"))
        let all = dates.compactMap(rule.day)
        for (one, next) in zip(all, all.dropFirst()) { #expect(one.end == next.start, "\(one.date)") }
        var at = F.at(dates[1], "12:00")
        while at < F.at(dates[5], "12:00") {
            #expect(all.filter { $0.contains(at) }.map(\.date) == [rule.date(of: at)], "\(at)")
            at.addTimeInterval(10 * 60)
        }
        for sleep in sleeps { #expect(all.filter { $0.contains(sleep.start) }.count == 1) }
    }

    /// Two iPhones can sync overlapping sleeps; the days still follow each other.
    @Test func overlappingSleepsNeverPutADayBeforeTheOneItFollows() throws {
        let sleeps = [marked(.night, day, "10:00", "11:00"), F.sleep(day, "06:10", "22:30")]
        let rule = days(sleeps, at: F.at(after, "12:00"))
        let one = try #require(rule.day(day))
        let next = try #require(rule.day(after))
        #expect(one.start <= next.start && one.end == next.start)
    }

    @Test func daysFollowTheZoneTheyAreGiven() {
        let newYork = TimeZone(identifier: "America/New_York")!
        let rule = BabyDays(
            sleeps: [F.sleep(day, "19:30", nil, in: newYork)], now: F.at(day, "23:00", in: newYork), zone: newYork)
        #expect(rule.current.date == after && rule.lastChartDate == day)
    }
}

extension SleepLiveActivityPlannerTests {
    /// AC14: naps are numbered within the baby's day, so one after midnight continues the evening's.
    @Test func theNapNumberIsTheSleepCardsNapCount() {
        let day = "2026-11-20"
        let sleeps = [
            SleepFixture.sleep(day, "19:00", "20:00"),
            SleepInterval(
                start: SleepFixture.at(day, "24:10"), end: nil, kind: .nap),
        ]
        let days = BabyDays(sleeps: sleeps, now: SleepFixture.at(day, "24:30"))
        #expect(SleepLiveActivityPlanner.napOrdinal(days, running: sleeps[1].start) == 2)
        #expect(days.sleepTotals(days.current).napCount == 2)
    }
}
