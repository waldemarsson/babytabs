import Foundation
import Testing

@testable import BabyTabsCore

@Suite struct SleepPatternStatsTests {
    private typealias F = SleepFixture
    private typealias Block = SleepPatternStats.Block

    private func stats(
        _ sleeps: [SleepInterval], endDate: String = "2026-12-05", days: Int = 7, now: Date? = nil, ageDays: Int = 70
    ) -> SleepPatternStats {
        SleepPatternStats(
            rule: BabyDays(sleeps: sleeps, now: now ?? F.at(endDate, "18:00")), days: days, ageDays: ageDays)
    }

    private func day(_ s: SleepPatternStats, _ date: String) -> SleepPatternStats.Day {
        s.days.first { $0.date == date } ?? SleepPatternStats.Day(date: "missing \(date)")
    }

    // MARK: Rows

    @Test func oneRowPerDayOldestFirstWithEmptyRowsKept() {
        let s = stats([F.sleep("2026-12-03", "13:00", "14:00")])
        #expect(s.days.map(\.date) == (0..<7).map { try! AppTimeZone.addDays($0 - 6, to: "2026-12-05") })
        #expect(day(s, "2026-12-03").blocks == [Block(startHour: 37, endHour: 38, isNight: false)])
        #expect(day(s, "2026-12-04").blocks.isEmpty)
        #expect(!day(s, "2026-12-04").isLogged)
    }

    /// 22:00–06:10 is one unbroken block on the morning's row.
    @Test func aNightAcrossMidnightIsOneBlock() throws {
        let s = stats([F.sleep("2026-12-04", "22:00", "30:10")])
        #expect(day(s, "2026-12-04").blocks.isEmpty)
        let row = day(s, "2026-12-05").blocks
        try #require(row.count == 1)
        #expect(row[0].startHour == 22 && row[0].isNight)
        #expect(abs(row[0].endHour - (30 + 10.0 / 60)) < 0.0001)
        #expect(day(s, "2026-12-04").nightMinutes == 0)
        #expect(day(s, "2026-12-05").nightMinutes == 490)
        #expect(day(s, "2026-12-05").napMinutes == 0)
    }

    /// A night with wakings and the naps after it share a row; the next evening's bedtime starts the next.
    @Test func aSplitNightAndTheDayAfterItAreOneRow() {
        let s = stats([
            F.sleep("2026-12-02", "19:00", "25:00"), F.sleep("2026-12-03", "01:30", "06:00"),
            F.sleep("2026-12-03", "09:00", "10:00"), F.sleep("2026-12-03", "17:00", "17:30"),
            F.sleep("2026-12-03", "20:00", "30:00"),
        ])
        #expect(
            day(s, "2026-12-03").blocks == [
                Block(startHour: 19, endHour: 25, isNight: true), Block(startHour: 25.5, endHour: 30, isNight: true),
                Block(startHour: 33, endHour: 34, isNight: false),
                Block(startHour: 41, endHour: 41.5, isNight: false),
            ])
        #expect(day(s, "2026-12-04").blocks == [Block(startHour: 20, endHour: 30, isNight: true)])
        #expect(s.axis == 19...43)
    }

    /// SWF-71 AC5: a 20:00–21:30 sleep marked night is night in the charts; unmarked, a nap.
    @Test func aMarkedEveningNightCountsAsNight() {
        let marked = SleepInterval(
            start: F.at("2026-12-03", "20:00"), end: F.at("2026-12-03", "21:30"), kind: .night)
        let s = stats([marked, F.sleep("2026-12-03", "22:00", "30:00")])
        #expect(day(s, "2026-12-04").nightMinutes == 90 + 480)
        #expect(day(s, "2026-12-03").sleepCount == 0 && day(s, "2026-12-04").napCount == 0)
        #expect(day(s, "2026-12-04").blocks.first == Block(startHour: 20, endHour: 21.5, isNight: true))
        // One night of two pieces: the marked sleep opens it, at 20:00.
        #expect(s.summary?.nights?.count == 1)
        #expect(s.summary?.nights?.medianBedtimeMinute == 20 * 60)
        let unmarked = stats([F.sleep("2026-12-03", "20:00", "21:30")])
        #expect(day(unmarked, "2026-12-03").napMinutes == 90 && day(unmarked, "2026-12-03").nightMinutes == 0)
    }

    @Test func runningSleepIsNeitherDrawnNorCounted() {
        let s = stats([F.sleep("2026-12-05", "13:00", nil)])
        #expect(day(s, "2026-12-05").blocks.isEmpty)
        #expect(day(s, "2026-12-05").totalMinutes == 0)
    }

    @Test func aNightAcrossTheRangeStartCountsWholeAndIsDrawnInRange() {
        let s = stats([F.sleep("2026-11-28", "22:00", "30:00")])
        #expect(s.days.first?.date == "2026-11-29")
        #expect(s.days[0].nightMinutes == 480)
        #expect(s.days[0].blocks == [Block(startHour: 22, endHour: 30, isNight: true)])
    }

    @Test func dayCountsNapsAndPieces() {
        let s = stats([
            F.sleep("2026-12-03", "09:00", "10:00"), F.sleep("2026-12-03", "13:00", "14:30"),
            F.sleep("2026-12-03", "19:30", "23:00"),
        ])
        let d = day(s, "2026-12-03")
        #expect(d.napCount == 2 && d.sleepCount == 2)
        #expect(d.napMinutes == 150 && d.nightMinutes == 0 && d.totalMinutes == 150)
        let next = day(s, "2026-12-04")
        #expect(next.napCount == 0 && next.sleepCount == 1 && next.nightMinutes == 210)
    }

    // MARK: DST (AC6)

    /// Spring forward (2026-03-29 has 23 hours): wall-clock 22:00–06:00 is 7 real hours.
    @Test func springForwardDayUsesRealMinutes() {
        let s = stats([F.sleep("2026-03-28", "22:00", "30:00")], endDate: "2026-03-29")
        #expect(day(s, "2026-03-28").nightMinutes == 0)
        #expect(day(s, "2026-03-29").nightMinutes == 420)
        #expect(day(s, "2026-03-29").blocks == [Block(startHour: 22, endHour: 30, isNight: true)])
    }

    /// Fall back (2026-10-25 has 25 hours): wall-clock 22:00–06:00 is 9 real hours.
    @Test func fallBackDayUsesRealMinutesAndStaysInsideTheDay() {
        let s = stats(
            [
                F.sleep("2026-10-24", "22:00", "30:00"), F.sleep("2026-10-25", "09:00", "10:00"),
                SleepInterval(start: F.at("2026-10-25", "00:00"), end: F.at("2026-10-26", "00:00")),
            ], endDate: "2026-10-25")
        let d = day(s, "2026-10-25")
        #expect(d.nightMinutes == 540 + 1500)
        #expect(d.napMinutes == 60)
        #expect(d.blocks.contains(Block(startHour: 22, endHour: 30, isNight: true)))
        #expect(
            s.days.flatMap(\.blocks).allSatisfy {
                s.axis.lowerBound <= $0.startHour && $0.startHour < $0.endHour && $0.endHour <= s.axis.upperBound
            })
    }

    // MARK: Axis

    @Test func theAxisStartsAtTheNightWindowWithoutNights() {
        let sleeps = [F.sleep("2026-12-03", "13:00", "14:00")]
        #expect(stats(sleeps).axis == 22...46)
        let window = NightWindow(startMinute: 19 * 60 + 30, endMinute: 7 * 60)!
        let rule = BabyDays(sleeps: sleeps, now: F.at("2026-12-05", "18:00"), window: window)
        #expect(SleepPatternStats(rule: rule, days: 7, ageDays: 70).axis == 19...43)
    }

    /// Usual bedtime 19:30: one at 16:10 doesn't move the start before 18:00, and its night is cut there.
    @Test func anEarlyOutlierIsCutAtTheAxisStart() {
        var sleeps = (28...30).map { F.sleep("2026-11-\($0)", "19:30", "30:30") }
        sleeps += [
            SleepInterval(start: F.at("2026-12-01", "16:10"), end: F.at("2026-12-02", "06:00"), kind: .night),
            F.sleep("2026-12-02", "19:30", "30:30"),
        ]
        let s = stats(sleeps)
        #expect(s.axis == 18...42)
        #expect(day(s, "2026-12-02").blocks == [Block(startHour: 18, endHour: 30, isNight: true)])
        // The figures stay whole.
        #expect(day(s, "2026-12-02").nightMinutes == 13 * 60 + 50)
    }

    @Test func aBedtimeAfterMidnightStartsTheAxisAtMidnight() {
        let s = stats([F.sleep("2026-12-03", "24:40", "32:00"), F.sleep("2026-12-04", "13:00", "14:00")])
        #expect(s.days.first { $0.date == "2026-12-04" }?.nightMinutes == 440)
        #expect(s.axis == 24...48)
        #expect(s.summary?.nights?.medianBedtimeMinute == 40)
    }

    /// Bedtimes from 19:00 to 23:00: a nap ending 21:00 before the late one makes the rows 26 hours.
    @Test func theAxisReachesALateSleepUpTo30Hours() {
        let late = [
            F.sleep("2026-12-02", "19:00", "30:00"), F.sleep("2026-12-03", "19:40", "20:50"),
            F.sleep("2026-12-03", "23:00", "30:00"),
        ]
        #expect(stats(late).axis == 19...45)
        let long = [
            F.sleep("2026-12-02", "19:00", "30:00"),
            SleepInterval(start: F.at("2026-12-03", "16:00"), end: F.at("2026-12-04", "08:00"), kind: .nap),
        ]
        let s = stats(long)
        #expect(s.axis == 19...49)
        #expect(day(s, "2026-12-03").blocks.last?.endHour == 49)
    }

    // MARK: Rolling average (AC4)

    /// Naps of 60 min every day, 120 on D-2, nothing on D-4; today's nap is left out.
    @Test func rollingAverageSkipsTodayAndUnloggedDays() {
        let end = "2026-12-05"
        let sleeps = (0...12).compactMap { back -> SleepInterval? in
            let date = try! AppTimeZone.addDays(-back, to: end)
            switch back {
            case 4: return nil
            case 2: return F.sleep(date, "13:00", "15:00")
            default: return F.sleep(date, "13:00", "14:00")
            }
        }
        let s = stats(sleeps, endDate: end)
        #expect(s.days.map(\.averageMinutes) == [60, 60, 60, 60, 70, 70, 72])
    }

    @Test func averagePointWithNoLoggedDayIsOmitted() {
        let s = stats([F.sleep("2026-12-05", "13:00", "14:00")])
        #expect(s.days.allSatisfy { $0.averageMinutes == nil })
    }

    // MARK: Age band (AC4)

    @Test(arguments: [
        (0, 14, 17), (90, 14, 17), (121, 14, 17), (122, 12, 15), (364, 12, 15), (365, 11, 14), (1200, 11, 14),
    ])
    func typicalRangeFollowsAge(ageDays: Int, low: Int, high: Int) {
        #expect(
            SleepPatternStats.typicalRange(ageDays: ageDays) == SleepPatternStats.TypicalRange(low: low, high: high))
    }

    // MARK: KPIs (AC5)

    /// Hand-computed: see the per-day sums in the comments.
    @Test func kpisFromHandComputedNights() throws {
        let sleeps = [
            // Night 1: two pieces, longest 5h30, bed 19:30, wake 06:00.
            F.sleep("2026-12-01", "19:30", "25:00"), F.sleep("2026-12-02", "01:20", "06:00"),
            F.sleep("2026-12-02", "10:00", "11:00"), F.sleep("2026-12-02", "14:00", "15:30"),
            // Night 2: one piece 9h30, bed 20:00, wake 05:30.
            F.sleep("2026-12-02", "20:00", "29:30"),
            F.sleep("2026-12-03", "13:00", "14:00"),
            // Night 3: three pieces, longest 4h, bed 19:00, wake 06:30.
            F.sleep("2026-12-03", "19:00", "23:00"), F.sleep("2026-12-03", "23:30", "26:00"),
            F.sleep("2026-12-04", "02:30", "06:30"),
            F.sleep("2026-12-04", "12:00", "13:00"),
            // Last night belongs to today: not in the KPIs, nor is today's nap.
            F.sleep("2026-12-04", "19:30", "30:00"), F.sleep("2026-12-05", "08:00", "09:00"),
        ]
        let s = stats(sleeps, now: F.at("2026-12-05", "10:00"))
        // Days 12-02..12-04: night 610/570/630, naps 150/60/60.
        let k = try #require(s.summary)
        #expect(k.averageTotalMinutes == 693)
        #expect(k.averageNapMinutes == 90)
        #expect(k.nightSharePercent == 87)
        let n = try #require(k.nights)
        #expect(n.count == 3)
        #expect(n.averageMinutes == 603)
        #expect(n.wakingsPerNight == 1)
        #expect(n.longestStretchMinutes == 380)
        #expect(n.medianBedtimeMinute == 19 * 60 + 30)
        #expect(n.medianWakeMinute == 6 * 60)
    }

    @Test func bedtimeMedianAcrossMidnight() throws {
        let sleeps = [
            F.sleep("2026-12-01", "23:30", "30:00"), F.sleep("2026-12-02", "24:15", "30:00"),
            F.sleep("2026-12-03", "23:50", "30:00"),
        ]
        let n = try #require(stats(sleeps).summary?.nights)
        #expect(n.medianBedtimeMinute == 23 * 60 + 50)
    }

    @Test func rangeWithOnlyNapsHasNoNightSummary() {
        let s = stats([F.sleep("2026-12-03", "13:00", "14:00")])
        #expect(s.summary?.nights == nil)
        #expect(s.summary?.averageNapMinutes == 60)
        #expect(s.summary?.averageTotalMinutes == nil && s.summary?.nightSharePercent == nil)
        #expect(!s.hasNights)
    }

    /// Nights of 600 and 630 min, and a day with naps only between them: its night was forgotten, not 0.
    @Test func aDayWithoutANightIsLeftOutOfTheNightAverage() throws {
        let k = try #require(
            stats([
                F.sleep("2026-12-01", "20:00", "30:00"), F.sleep("2026-12-02", "13:00", "14:00"),
                F.sleep("2026-12-03", "13:00", "14:01"),
                F.sleep("2026-12-03", "20:00", "30:30"), F.sleep("2026-12-04", "13:00", "14:00"),
            ]).summary)
        #expect(k.nights?.count == 2 && k.nights?.averageMinutes == 615)
        #expect(k.averageNapMinutes == 60)
        #expect(k.averageTotalMinutes == 615 + 60)
        #expect(k.nightSharePercent == 91)
    }

    // MARK: The nights against those before

    /// Nights from 20:00: `now` minutes long in the range (its last day is going on), `before` minutes
    /// long before it. `skip` leaves out that many of the oldest nights of each.
    private func change(
        days: Int, now: Int, before: Int, skip: (now: Int, before: Int) = (0, 0)
    ) -> SleepPatternStats.NightSummary? {
        let end = "2026-12-05"
        let sleeps = (1..<days * 2).compactMap { back -> SleepInterval? in
            let inRange = back < days
            guard back < (inRange ? days - skip.now : days * 2 - skip.before) else { return nil }
            let start = F.at(try! AppTimeZone.addDays(-back - 1, to: end), "20:00")
            return SleepInterval(start: start, end: start.addingTimeInterval(Double(inRange ? now : before) * 60))
        }
        return stats(sleeps, endDate: end, days: days).summary?.nights
    }

    @Test(arguments: HistoryDays.allCases)
    func nightsAreComparedToFiveMinutes(range: HistoryDays) {
        let days = range.rawValue
        #expect(change(days: days, now: 582, before: 560)?.change == .more(minutes: 20))
        #expect(change(days: days, now: 582, before: 560)?.averageMinutes == 582)
        #expect(change(days: days, now: 560, before: 583)?.change == .less(minutes: 25))
        #expect(change(days: days, now: 600, before: 600)?.change == .same)
        #expect(change(days: days, now: 605, before: 600)?.change == .same)
        #expect(change(days: days, now: 595, before: 600)?.change == .same)
        #expect(change(days: days, now: 606, before: 600)?.change == .more(minutes: 5))
        #expect(change(days: days, now: 594, before: 600)?.change == .less(minutes: 5))
    }

    @Test(arguments: [(7, 4), (14, 7), (30, 15), (90, 45)])
    func eachPeriodNeedsANightOnHalfItsDays(days: Int, enough: Int) {
        // The range's last day is going on, so it has `days` - 1 finished nights; the period before has `days`.
        let spare = days - 1 - enough
        #expect(change(days: days, now: 630, before: 600, skip: (spare, spare + 1))?.change == .more(minutes: 30))
        #expect(change(days: days, now: 630, before: 600, skip: (spare + 1, 0))?.change == nil)
        #expect(change(days: days, now: 630, before: 600, skip: (spare + 1, 0))?.averageMinutes == 630)
        #expect(change(days: days, now: 630, before: 600, skip: (0, spare + 2))?.change == nil)
    }

    @Test func rangeWithNoLoggedCompletedDayHasNoSummary() {
        #expect(stats([F.sleep("2026-12-05", "13:00", "14:00")]).summary == nil)
        #expect(stats([]).summary == nil)
    }

    @Test func aNightEndingAfterNowIsLeftOutOfTheNightKpis() {
        let s = stats(
            [F.sleep("2026-12-03", "13:00", "14:00"), F.sleep("2026-12-03", "19:30", "30:00")],
            endDate: "2026-12-04", now: F.at("2026-12-04", "05:00"))
        #expect(s.summary?.nights == nil)
    }

    /// Review M1: the night's last piece is still running, so its completed pieces aren't a whole night.
    @Test func aNightWithARunningPieceIsLeftOutOfTheNightKpis() {
        let s = stats(
            [
                F.sleep("2026-12-04", "13:00", "14:00"), F.sleep("2026-12-04", "19:30", "23:00"),
                F.sleep("2026-12-04", "23:30", nil),
            ],
            now: F.at("2026-12-05", "03:00"))
        #expect(s.summary != nil)
        #expect(s.summary?.nights == nil)
        // Its finished piece is drawn on the current row.
        #expect(s.days.last?.blocks == [Block(startHour: 19.5, endHour: 23, isNight: true)])
    }

    // MARK: The day rule (SWF-173 AC11)

    /// At 20:00 the current day has tomorrow's date: today is finished, averaged and the last bar.
    @Test func inTheEveningTheLastBarIsTheCalendarDate() {
        let sleeps = [
            F.sleep("2026-12-04", "19:30", "30:30"), F.sleep("2026-12-05", "13:00", "14:00"),
            SleepInterval(start: F.at("2026-12-05", "19:30"), end: F.at("2026-12-05", "19:50"), kind: .night),
        ]
        let evening = stats(sleeps, now: F.at("2026-12-05", "20:00"))
        #expect(evening.days.last?.date == "2026-12-05")
        #expect(evening.days.last?.totalMinutes == 660 + 60)
        #expect(evening.currentDay == nil)
        #expect(evening.summary?.averageTotalMinutes == 720 && evening.summary?.nights?.count == 1)
        #expect(evening.days.last?.averageMinutes == 720)
        // In the afternoon it was the current day, and not averaged.
        let afternoon = stats(sleeps, now: F.at("2026-12-05", "16:00"))
        #expect(afternoon.currentDay?.date == "2026-12-05" && afternoon.summary == nil)
    }

    /// Still up at 00:20: the last bar is the day going on, not the new calendar date.
    @Test func waitingForBedtimeKeepsTheLastBar() {
        let s = stats([F.sleep("2026-12-05", "13:00", "14:00")], now: F.at("2026-12-06", "00:20"))
        #expect(s.days.last?.date == "2026-12-05" && s.currentDay?.date == "2026-12-05")
    }
}
