import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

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

    // MARK: Trends' sentences and tiles

    /// `count` nights from 20:00 in each of two periods, the last one into yesterday; a nap a day.
    private func nights(_ days: Int, now: Int, before: Int, before skipped: Int = 0) -> SleepPatternStats {
        let end = "2026-12-05"
        let sleeps = (1..<days * 2 - skipped).flatMap { back -> [SleepInterval] in
            let day = try! AppTimeZone.addDays(-back, to: end)
            let bed = SleepFixture.at(try! AppTimeZone.addDays(-1, to: day), "20:00")
            let length = Double(back < days ? now : before) * 60
            return [
                SleepInterval(start: bed, end: bed.addingTimeInterval(length)),
                SleepFixture.sleep(day, "13:00", "16:00"),
            ]
        }
        return SleepPatternStats(
            rule: BabyDays(sleeps: sleeps, now: SleepFixture.at(end, "12:00")), days: days, ageDays: 200)
    }

    @Test func sleepSentences() {
        func both(_ stats: SleepPatternStats) -> [TrendsHeadline?] {
            [en.sleepHeadline(stats), sv.sleepHeadline(stats)]
        }
        #expect(
            both(nights(14, now: 582, before: 562)) == [
                TrendsHeadline(
                    title: "Nights are 20 min longer than the two weeks before", detail: "9h 42m on average"),
                TrendsHeadline(
                    title: "Nätterna är 20 min längre än de två veckorna innan", detail: "9 h 42 min i snitt"),
            ])
        #expect(
            both(nights(7, now: 562, before: 582)) == [
                TrendsHeadline(title: "Nights are 20 min shorter than the week before", detail: "9h 22m on average"),
                TrendsHeadline(title: "Nätterna är 20 min kortare än veckan innan", detail: "9 h 22 min i snitt"),
            ])
        #expect(
            both(nights(30, now: 582, before: 580)) == [
                TrendsHeadline(
                    title: "Nights are about as long as the 30 days before", detail: "9h 42m on average"),
                TrendsHeadline(
                    title: "Nätterna är ungefär lika långa som de 30 dagarna innan", detail: "9 h 42 min i snitt"),
            ])
        #expect(
            both(nights(90, now: 582, before: 507)).map(\.?.title) == [
                "Nights are 1h 15m longer than the 90 days before",
                "Nätterna är 1 h 15 min längre än de 90 dagarna innan",
            ])
        // Six nights in the period before: too few to compare.
        #expect(
            both(nights(14, now: 582, before: 562, before: 8)) == [
                TrendsHeadline(title: "Nights are 9h 42m on average"),
                TrendsHeadline(title: "Nätterna är 9 h 42 min i snitt"),
            ])
    }

    @Test func sleepWithoutNights() throws {
        func stats(_ sleeps: [SleepInterval]) -> SleepPatternStats {
            SleepPatternStats(
                rule: BabyDays(sleeps: sleeps, now: SleepFixture.at("2026-12-05", "12:00")), days: 14, ageDays: 200)
        }
        let nap = SleepFixture.sleep("2026-12-03", "13:00", "14:30")
        let naps = stats([nap])
        #expect(en.sleepHeadline(naps) == TrendsHeadline(title: "No nights logged in these 14 days"))
        #expect(sv.sleepHeadline(naps) == TrendsHeadline(title: "Inga nätter loggade de här 14 dagarna"))
        #expect(
            en.sleepTiles(try #require(naps.summary), typical: naps.typical).map(\.value)
                == ["—", "1h 30m", "—", "—", "—", "—", "—", "—"])
        // Last night is the first one: logged, but not finished with its day.
        #expect(en.sleepHeadline(stats([nap, SleepFixture.sleep("2026-12-04", "20:00", "30:00")])) == nil)
    }

    @Test func sleepTileCopy() throws {
        let stats = nights(14, now: 582, before: 562)
        let summary = try #require(stats.summary)
        func lines(_ format: TodayFormat) -> [String] {
            format.sleepTiles(summary, typical: stats.typical).map { "\($0.label) | \($0.value) | \($0.detail)" }
        }
        #expect(
            lines(en) == [
                "Night | 9h 42m | average", "Naps | 3h | a day", "Total | 12h 42m | typical 12–15h",
                "Longest | 9h 42m | without waking", "Wakings | 0.0 | a night", "Bedtime | 20:00 | usually",
                "Morning | 05:42 | usually", "At night | 76% | of all sleep",
            ])
        #expect(
            lines(sv) == [
                "Natt | 9 h 42 min | snitt", "Tupplurar | 3 h | om dagen", "Totalt | 12 h 42 min | typiskt 12–15 h",
                "Längsta | 9 h 42 min | utan uppvak", "Uppvak | 0,0 | per natt", "Läggdags | 20:00 | oftast",
                "Morgon | 05:42 | oftast", "På natten | 76\u{00A0}% | av all sömn",
            ])
        #expect(en.typicalLegend(stats.typical) == "Typical 12–15h")
        #expect(sv.typicalLegend(stats.typical) == "Typiskt 12–15 h")
        #expect(sv.wakingsPerNight(1.26) == "1,3")
        #expect(TodayFormat.clockMinute(5) == "00:05")
    }

    /// Two feeds a day, `now` minutes together in the range and `before` before it, a quarter on the left.
    private func feeds(_ days: Int, now: Double, before: Double?) -> BreastfeedingStats {
        let end = "2026-12-05"
        let feeds = (1..<days * 2).flatMap { back -> [FinishedBreastfeed] in
            guard let minutes = back < days ? now : before else { return [] }
            let day = try! AppTimeZone.addDays(-back, to: end)
            return ["10:00", "15:00"].map {
                FinishedBreastfeed(
                    startedAt: SleepFixture.at(day, $0), leftSeconds: minutes * 7.5, rightSeconds: minutes * 22.5)
            }
        }
        return BreastfeedingStats(
            feeds: feeds, rule: BabyDays(sleeps: [], now: SleepFixture.at(end, "12:00")), days: days)
    }

    @Test func breastfeedingSentences() {
        func both(_ stats: BreastfeedingStats) -> [TrendsHeadline?] {
            [en.breastfeedingHeadline(stats), sv.breastfeedingHeadline(stats)]
        }
        #expect(
            both(feeds(14, now: 114, before: 125)) == [
                TrendsHeadline(title: "About 1h 55m a day", detail: "10 min less than the two weeks before"),
                TrendsHeadline(
                    title: "Ungefär 1 h 55 min om dagen", detail: "10 min mindre än de två veckorna innan"),
            ])
        #expect(
            both(feeds(7, now: 60, before: 50)).map(\.?.detail) == [
                "10 min more than the week before", "10 min mer än veckan innan",
            ])
        #expect(
            both(feeds(14, now: 60, before: 60)).map(\.?.detail) == [
                "About the same as the two weeks before", "Ungefär som de två veckorna innan",
            ])
        // Under 10 minutes to the minute, and no second line without a period to compare with.
        #expect(
            both(feeds(14, now: 8, before: nil)) == [
                TrendsHeadline(title: "About 8 min a day"), TrendsHeadline(title: "Ungefär 8 min om dagen"),
            ])
    }

    @Test func breastfeedingTileCopy() throws {
        let summary = try #require(feeds(14, now: 38, before: nil).summary)
        func lines(_ format: TodayFormat) -> [String] {
            format.breastfeedingTiles(summary).map { "\($0.label) | \($0.value) | \($0.detail)" }
        }
        #expect(lines(en) == ["Feeds | 2 | a day", "Length | 19 min | usually", "Sides | 25 / 75% | left / right"])
        #expect(
            lines(sv) == [
                "Amningar | 2 | om dagen", "Längd | 19 min | oftast", "Sidor | 25 / 75\u{00A0}% | vänster / höger",
            ])
    }

    @Test func weightSentences() {
        func both(_ weights: [(String, Int)], today: String = "2026-12-05") -> [TrendsHeadline?] {
            let weights = weights.enumerated().map { Weight(id: "\($0)", measuredOn: $1.0, grams: $1.1) }
            return [en.weightHeadline(weights, today: today), sv.weightHeadline(weights, today: today)]
        }
        let svDate = ChartDate.short("2026-12-02", language: "sv")
        #expect(
            both([("2026-11-11", 4650), ("2026-12-02", 5200)]) == [
                TrendsHeadline(title: "5.2 kg on Dec 2", detail: "Up 550 g in 3 weeks, about 180 g a week"),
                TrendsHeadline(
                    title: "5,2 kg den \(svDate)", detail: "550 g mer på 3 veckor, ungefär 180 g i veckan"),
            ])
        #expect(
            both([("2026-11-27", 4730), ("2026-12-02", 4650)]) == [
                TrendsHeadline(title: "4.65 kg on Dec 2", detail: "Down 80 g in 5 days"),
                TrendsHeadline(title: "4,65 kg den \(svDate)", detail: "80 g mindre på 5 dagar"),
            ])
        #expect(
            both([("2026-11-11", 5000), ("2026-12-02", 5000)]) == [
                TrendsHeadline(title: "5 kg on Dec 2", detail: "No change in 3 weeks"),
                TrendsHeadline(title: "5 kg den \(svDate)", detail: "Oförändrad på 3 veckor"),
            ])
        func details(_ from: String, _ grams: Int) -> [String?] {
            both([(from, 5000), ("2026-12-02", grams)]).map(\.?.detail)
        }
        #expect(details("2026-12-01", 5040) == ["Up 40 g in 1 day", "40 g mer på 1 dag"])
        #expect(details("2026-11-19", 5260) == ["Up 260 g in 13 days", "260 g mer på 13 dagar"])
        #expect(
            details("2026-11-18", 5260) == [
                "Up 260 g in 2 weeks, about 130 g a week", "260 g mer på 2 veckor, ungefär 130 g i veckan",
            ])
        #expect(
            details("2026-11-18", 4900) == [
                "Down 100 g in 2 weeks, about 50 g a week", "100 g mindre på 2 veckor, ungefär 50 g i veckan",
            ])
        // A rate that rounds to nothing is left out.
        #expect(details("2026-11-04", 5010) == ["Up 10 g in 4 weeks", "10 g mer på 4 veckor"])
        #expect(details("2026-11-04", 4990) == ["Down 10 g in 4 weeks", "10 g mindre på 4 veckor"])
        // A single weight, two on one date, and another year.
        #expect(details("2026-12-02", 5010) == [nil, nil])
        #expect(
            both([("2026-12-02", 5200)], today: "2027-01-10") == [
                TrendsHeadline(title: "5.2 kg on Dec 2, 2026"),
                TrendsHeadline(title: "5,2 kg den \(ChartDate.long("2026-12-02", language: "sv"))"),
            ])
        #expect(both([]) == [nil, nil])
    }

    /// D3: rounded down; from two years on it's the header's age.
    @Test(arguments: [
        ("2026-07-29", nil, nil), ("2026-07-30", "Newborn", "Nyfödd"), ("2026-07-31", "1 day old", "1 dag gammal"),
        ("2026-08-04", "5 days old", "5 dagar gammal"), ("2026-08-12", "13 days old", "13 dagar gammal"),
        ("2026-08-13", "2 weeks old", "2 veckor gammal"), ("2026-10-07", "9 weeks old", "9 veckor gammal"),
        ("2026-10-29", "13 weeks old", "13 veckor gammal"), ("2026-10-30", "3 months old", "3 månader gammal"),
        ("2027-01-29", "5 months old", "5 månader gammal"), ("2028-07-29", "23 months old", "23 månader gammal"),
        ("2028-11-30", "2y 4mo", "2 år 4 mån"),
    ])
    func agesInTheWeightList(on date: String, english: String?, swedish: String?) {
        #expect(en.babyAgeOld(birthDate: "2026-07-30", on: date) == english)
        #expect(sv.babyAgeOld(birthDate: "2026-07-30", on: date) == swedish)
    }

    @Test(arguments: ["Each row is one night and the day after it", "First weight"])
    func fixedTextsAreTranslated(key: String) {
        #expect(en.t(String.LocalizationValue(key)) == key)
        #expect(sv.t(String.LocalizationValue(key)) != key)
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
