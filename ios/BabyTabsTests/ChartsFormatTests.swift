import BabyTabsCore
import Testing

@testable import BabyTabs

// The Charts copy of frontend/src/lib/i18n/locales/{en,sv}.ts `charts.*` and `formatHourAxisLabel`.

private let en = TodayFormat(language: "en")
private let sv = TodayFormat(language: "sv")

@Suite struct ChartsFormatTests {
    @Test func gramsGroupThousandsWithASpace() {
        #expect(en.grams(4100) == "4 100 g")
        #expect(en.grams(950) == "950 g")
        #expect(sv.grams(12_345) == "12 345 g")
        #expect(TodayFormat.groupedGrams(4200) == "4 200")
    }

    @Test func deltasCarryTheirSign() {
        #expect(en.weightDelta(300) == "+300 g")
        #expect(en.weightDelta(-80) == "−80 g")
        #expect(en.weightDelta(0) == "±0 g")
        #expect(sv.weightDelta(-1200) == "−1 200 g")
    }

    @Test func breastfeedingTicksAreMinutes() {
        #expect(en.minutesTick(20) == "20 min")
        #expect(sv.minutesTick(40) == "40 min")
    }

    @Test func sleepTicksAreWholeHoursElseADuration() {
        #expect(en.hourTick(240) == "4h")
        #expect(en.hourTick(30) == "30 min")
        #expect(sv.hourTick(360) == "6 h")
    }

    @Test func barDetailIsTheDateAndDuration() {
        #expect(en.barDetail("Jul 1", minutes: 65) == "Jul 1: 1h 05m")
        #expect(sv.barDetail("1 juli", minutes: 65) == "1 juli: 1 h 05 min")
    }

    @Test func savedWeightLine() {
        #expect(en.savedWeight(4100) == "4 100 g · just now")
    }

    // MARK: Sleep charts (SWF-70)

    private let day = SleepPatternStats.Day(
        date: "2026-12-05", nightMinutes: 590, napMinutes: 210, napCount: 3, sleepCount: 5)

    @Test func patternDayDetailIsDateTotalAndSplit() {
        #expect(en.patternDayDetail(day) == "Dec 5 · 13h 20m · 9h\u{00A0}50m night · 3 naps 3h\u{00A0}30m")
        let svDate = ChartDate.short("2026-12-05", language: "sv")
        #expect(
            sv.patternDayDetail(day)
                == "\(svDate) · 13 h 20 min · 9\u{00A0}h\u{00A0}50\u{00A0}min natt · 3 tupplurar 3\u{00A0}h\u{00A0}30\u{00A0}min"
        )
        #expect(en.patternDayDetail(SleepPatternStats.Day(date: "2026-12-05")) == "Dec 5 · nothing logged")
        #expect(sv.patternDayDetail(SleepPatternStats.Day(date: "2026-12-05")) == "\(svDate) · inget loggat")
    }

    /// SWF-173 AC11: the current day's line, only while it is the last bar.
    @Test func sinceBedtimeLineNamesNightAndNaps() {
        func stats(_ sleeps: [SleepInterval], now: String) -> SleepPatternStats {
            SleepPatternStats(
                rule: BabyDays(sleeps: sleeps, now: SleepFixture.at("2026-12-05", now)), days: 7, ageDays: 70)
        }
        let night = SleepFixture.sleep("2026-12-04", "19:30", "30:30")
        let nap = SleepFixture.sleep("2026-12-05", "09:00", "10:15")
        let both = stats([night, nap], now: "12:00")
        #expect(en.sinceBedtime(both) == "Since bedtime: 11h night · 1 nap 1h\u{00A0}15m")
        #expect(sv.sinceBedtime(both) == "Sedan läggdags: 11\u{00A0}h natt · 1 tupplur 1\u{00A0}h\u{00A0}15\u{00A0}min")
        #expect(en.sinceBedtime(stats([night], now: "08:00")) == "Since bedtime: 11h night")
        #expect(en.sinceBedtime(stats([nap], now: "12:00")) == "Since 22:00: 1 nap 1h\u{00A0}15m")
        #expect(en.sinceBedtime(stats([], now: "12:00")) == nil)
        // In bed for the next day: the last bar is a finished day.
        let asleep = SleepInterval(start: SleepFixture.at("2026-12-05", "19:30"), end: nil, kind: .night)
        #expect(en.sinceBedtime(stats([night, nap, asleep], now: "20:00")) == nil)
    }

    @Test func kpiCopy() {
        let typical = SleepPatternStats.TypicalRange(low: 14, high: 17)
        #expect(en.lastDays(14) == "Last 14 days")
        #expect(sv.lastDays(14) == "Senaste 14 dagarna")
        #expect(en.typicalHours(typical) == "typical 14–17h")
        #expect(sv.typicalHours(typical) == "typiskt 14–17 h")
        #expect(en.typicalLegend(typical) == "Typical 14–17h")
        #expect(sv.typicalLegend(typical) == "Typiskt 14–17 h")
        #expect(en.napsShare(minutes: 68, percent: 89) == "naps 1h 08m · 89%")
        #expect(sv.napsShare(minutes: 68, percent: 89) == "tupplurar 1 h 08 min · 89\u{00A0}%")
        #expect(en.wakingsPerNight(1) == "1.0")
        #expect(sv.wakingsPerNight(1.26) == "1,3")
        #expect(TodayFormat.clockMinute(19 * 60 + 30) == "19:30")
        #expect(TodayFormat.clockMinute(5) == "00:05")
    }

    /// SWF-173 AC13: the Sleep plan line has the night's length also without naps, and hides before any sleep.
    @Test func sleepPlanDayHasTheNightsLength() {
        let day = BabyDay(date: "2026-12-05", start: SleepFixture.at("2026-12-04", "19:30"))
        let unlogged = BabyDay(date: "2026-12-05", start: SleepFixture.at("2026-12-04", "22:00"), hasBedtime: false)
        func line(_ format: TodayFormat, _ day: BabyDay, _ totals: DailyTotals) -> String? {
            format.sleepPlanDay(DaySleep(day: day, totals: totals)).map { "\($0.label) | \($0.split)" }
        }
        let mixed = DailyTotals(sleepMinutes: 430, sleepCount: 3, nightMinutes: 370, napMinutes: 60, napCount: 2)
        let nightOnly = DailyTotals(sleepMinutes: 660, sleepCount: 1, nightMinutes: 660)
        let napOnly = DailyTotals(sleepMinutes: 75, sleepCount: 1, napMinutes: 75, napCount: 1)
        #expect(line(en, day, mixed) == "Since bedtime | 6h\u{00A0}10m night · 2 naps 1h")
        #expect(line(en, day, nightOnly) == "Since bedtime | 11h night")
        #expect(line(sv, day, nightOnly) == "Sedan läggdags | 11\u{00A0}h natt")
        #expect(line(en, unlogged, napOnly) == "Since 22:00 | 1 nap 1h\u{00A0}15m")
        #expect(line(sv, unlogged, napOnly) == "Sedan 22:00 | 1 tupplur 1\u{00A0}h\u{00A0}15\u{00A0}min")
        #expect(line(en, day, DailyTotals()) == nil)
        #expect(en.sleepPlanDay(nil) == nil)
    }
}
