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
        #expect(day(s, "2026-12-03").blocks == [Block(startHour: 13, endHour: 14, isNight: false)])
        #expect(day(s, "2026-12-04").blocks.isEmpty)
        #expect(!day(s, "2026-12-04").isLogged)
    }

    /// AC15: 22:00–06:10 is split at midnight, as night on both rows.
    @Test func aNightAcrossMidnightIsOnBothRows() throws {
        let s = stats([F.sleep("2026-12-04", "22:00", "30:10")])
        #expect(day(s, "2026-12-04").blocks == [Block(startHour: 22, endHour: 24, isNight: true)])
        let row = day(s, "2026-12-05").blocks
        try #require(row.count == 1)
        #expect(row[0].startHour == 0 && row[0].isNight)
        #expect(abs(row[0].endHour - (6 + 10.0 / 60)) < 0.0001)
        #expect(day(s, "2026-12-04").nightMinutes == 120 && day(s, "2026-12-05").nightMinutes == 370)
        #expect(day(s, "2026-12-05").napMinutes == 0)
    }

    @Test func aRowHoldsTheMorningTheNapsAndTheEvening() {
        let s = stats([
            F.sleep("2026-12-02", "19:00", "25:00"), F.sleep("2026-12-03", "01:30", "06:00"),
            F.sleep("2026-12-03", "09:00", "10:00"), F.sleep("2026-12-03", "17:00", "17:30"),
            F.sleep("2026-12-03", "20:00", "30:00"),
        ])
        #expect(day(s, "2026-12-02").blocks == [Block(startHour: 19, endHour: 24, isNight: true)])
        #expect(
            day(s, "2026-12-03").blocks == [
                Block(startHour: 0, endHour: 1, isNight: true), Block(startHour: 1.5, endHour: 6, isNight: true),
                Block(startHour: 9, endHour: 10, isNight: false), Block(startHour: 17, endHour: 17.5, isNight: false),
                Block(startHour: 20, endHour: 24, isNight: true),
            ])
        #expect(day(s, "2026-12-04").blocks == [Block(startHour: 0, endHour: 6, isNight: true)])
        #expect(SleepPatternStats.axis == 0...24)
    }

    /// A sleep ending at 00:00 leaves no empty block on the next row.
    @Test func aSleepEndingAtMidnightIsNotOnTheNextRow() {
        let s = stats([F.sleep("2026-12-03", "20:00", "24:00")])
        #expect(day(s, "2026-12-03").nightMinutes == 240)
        #expect(day(s, "2026-12-04") == SleepPatternStats.Day(date: "2026-12-04", averageMinutes: 240))
    }

    @Test func aHandMarkedNapAcrossMidnightIsANapOnBothRows() {
        let s = stats([
            SleepInterval(start: F.at("2026-12-03", "23:30"), end: F.at("2026-12-03", "24:45"), kind: .nap)
        ])
        #expect(day(s, "2026-12-03").napMinutes == 30 && day(s, "2026-12-03").napCount == 1)
        #expect(day(s, "2026-12-04").napMinutes == 45 && day(s, "2026-12-04").napCount == 1)
        #expect(s.summary?.nights == nil)
    }

    /// SWF-71 AC5: a 20:00–21:30 sleep marked night is night in the charts; unmarked, a nap.
    @Test func aMarkedEveningNightCountsAsNight() {
        let marked = SleepInterval(
            start: F.at("2026-12-03", "20:00"), end: F.at("2026-12-03", "21:30"), kind: .night)
        let s = stats([marked, F.sleep("2026-12-03", "22:00", "30:00")])
        #expect(day(s, "2026-12-03").nightMinutes == 90 + 120 && day(s, "2026-12-04").nightMinutes == 360)
        #expect(day(s, "2026-12-03").napCount == 0 && day(s, "2026-12-04").napCount == 0)
        #expect(day(s, "2026-12-03").blocks.first == Block(startHour: 20, endHour: 21.5, isNight: true))
        // One night of two pieces: the marked sleep opens it, at 20:00.
        #expect(s.summary?.nights?.count == 1)
        #expect(s.summary?.nights?.medianBedtimeMinute == 20 * 60)
        let unmarked = stats([F.sleep("2026-12-03", "20:00", "21:30")])
        #expect(day(unmarked, "2026-12-03").napMinutes == 90 && day(unmarked, "2026-12-03").nightMinutes == 0)
    }

    /// AC16: a running sleep counts and is drawn up to now, also across midnight.
    @Test func aRunningSleepCountsUpToNow() {
        let nap = stats([F.sleep("2026-12-05", "13:00", nil)], now: F.at("2026-12-05", "13:30"))
        #expect(day(nap, "2026-12-05").blocks == [Block(startHour: 13, endHour: 13.5, isNight: false)])
        #expect(day(nap, "2026-12-05").napMinutes == 30 && day(nap, "2026-12-05").napCount == 1)
        let night = stats([F.sleep("2026-12-04", "19:30", nil)], now: F.at("2026-12-05", "01:30"))
        #expect(day(night, "2026-12-04").blocks == [Block(startHour: 19.5, endHour: 24, isNight: true)])
        #expect(day(night, "2026-12-05").blocks == [Block(startHour: 0, endHour: 1.5, isNight: true)])
        #expect(day(night, "2026-12-04").nightMinutes == 270 && day(night, "2026-12-05").nightMinutes == 90)
        #expect(night.summary?.nights == nil)
    }

    /// The first row shows only its own part, but the night in the averages is whole.
    @Test func aNightAcrossTheRangeStartIsSplitOnTheRowAndWholeInTheAverage() {
        let s = stats([F.sleep("2026-11-28", "22:00", "30:00")])
        #expect(s.days.first?.date == "2026-11-29")
        #expect(s.days[0].nightMinutes == 360)
        #expect(s.days[0].blocks == [Block(startHour: 0, endHour: 6, isNight: true)])
        #expect(s.summary?.nights?.averageMinutes == 480)
    }

    @Test func dayCountsNapsAndPieces() {
        let s = stats([
            F.sleep("2026-12-03", "09:00", "10:00"), F.sleep("2026-12-03", "13:00", "14:30"),
            F.sleep("2026-12-03", "19:30", "23:00"),
        ])
        let d = day(s, "2026-12-03")
        #expect(d.napCount == 2 && d.sleepCount == 3)
        #expect(d.napMinutes == 150 && d.nightMinutes == 210 && d.totalMinutes == 360)
        #expect(!day(s, "2026-12-04").isLogged)
    }

    // MARK: DST (AC22)

    /// 2026-03-29 has 23 hours, 2026-10-25 has 25: the figures are real minutes, the blocks clock hours.
    @Test(arguments: [("2026-03-28", "2026-03-29", 330), ("2026-10-24", "2026-10-25", 450)])
    func aTimeChangeCountsRealMinutes(evening: String, morning: String, minutes: Int) {
        let next = try! AppTimeZone.addDays(1, to: morning)
        let s = stats([F.sleep(evening, "19:30", "30:30")], endDate: next)
        #expect(day(s, evening).nightMinutes == 270 && day(s, morning).nightMinutes == minutes)
        #expect(day(s, evening).blocks == [Block(startHour: 19.5, endHour: 24, isNight: true)])
        #expect(day(s, morning).blocks == [Block(startHour: 0, endHour: 6.5, isNight: true)])
        #expect(s.summary?.nights?.averageMinutes == 270 + minutes)
        #expect(s.summary?.nights?.medianBedtimeMinute == 1170 && s.summary?.nights?.medianWakeMinute == 390)
    }

    @Test func the25HourDayStaysInsideTheRow() {
        let s = stats(
            [
                SleepInterval(start: F.at("2026-10-25", "00:00"), end: F.at("2026-10-26", "00:00")),
                F.sleep("2026-10-24", "22:00", "26:30"),
            ], endDate: "2026-10-26")
        #expect(day(s, "2026-10-25").blocks.contains(Block(startHour: 0, endHour: 24, isNight: true)))
        #expect(
            s.days.flatMap(\.blocks).allSatisfy {
                0 <= $0.startHour && $0.startHour < $0.endHour && $0.endHour <= 24
            })
    }

    @Test func aBedtimeAfterMidnight() {
        let s = stats([F.sleep("2026-12-03", "24:40", "32:00"), F.sleep("2026-12-04", "13:00", "14:00")])
        #expect(day(s, "2026-12-04").nightMinutes == 440)
        #expect(s.summary?.nights?.count == 1 && s.summary?.nights?.medianBedtimeMinute == 40)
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
        // Nights to 12-02..12-04: 610/570/630. Naps on 12-01..12-04: 0/150/60/60.
        let k = try #require(s.summary)
        #expect(k.averageTotalMinutes == 671)
        #expect(k.averageNapMinutes == 68)
        #expect(k.nightSharePercent == 90)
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
        // Naps on 1–4 December: 0, 60, 61 and 60.
        #expect(k.nights?.count == 2 && k.nights?.averageMinutes == 615)
        #expect(k.averageNapMinutes == 45)
        #expect(k.averageTotalMinutes == 615 + 45)
        #expect(k.nightSharePercent == 93)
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
    }

    // MARK: Whole nights (AC17)

    /// A night and its day count once that date has passed: neither at 07:00 nor at 23:59.
    @Test func lastNightCountsWhenItsDayIsOver() throws {
        let sleeps = [
            F.sleep("2026-12-04", "19:30", "30:30"), F.sleep("2026-12-05", "13:00", "14:00"),
            F.sleep("2026-12-05", "19:30", nil),
        ]
        for now in ["07:00", "23:59"] {
            let s = stats(sleeps, now: F.at("2026-12-05", now))
            #expect(s.summary != nil && s.summary?.nights == nil, "\(now)")
        }
        let over = try #require(stats(sleeps, endDate: "2026-12-06", now: F.at("2026-12-06", "00:01")).summary)
        #expect(over.nights?.count == 1 && over.nights?.averageMinutes == 660)
        // Naps over the finished calendar days, 4 and 5 December: 0 and 60.
        #expect(over.averageNapMinutes == 30 && over.averageTotalMinutes == 690)
    }

    /// 19:30–23:00, 23:20–02:00 and 02:20–06:30 are one night on the morning's date.
    @Test func aNightInThreePiecesIsOneNight() throws {
        let s = stats([
            F.sleep("2026-12-02", "19:30", "23:00"), F.sleep("2026-12-02", "23:20", "26:00"),
            F.sleep("2026-12-03", "02:20", "06:30"),
        ])
        #expect(day(s, "2026-12-02").nightMinutes == 250 && day(s, "2026-12-03").nightMinutes == 370)
        let n = try #require(s.summary?.nights)
        #expect(n.count == 1 && n.averageMinutes == 620 && n.wakingsPerNight == 2 && n.longestStretchMinutes == 250)
        #expect(n.medianBedtimeMinute == 1170 && n.medianWakeMinute == 390)
    }
}
