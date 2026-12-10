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

    @Test func weightRowDates() {
        #expect(ChartDate.long("2026-07-01", language: "en") == "Jul 1, 2026")
        #expect(ChartDate.long("2026-07-01", language: "sv") == "1 juli 2026")
    }

    @Test func gramsInputKeepsDigitsAndNeedsAPositiveNumber() {
        #expect(WeightRules.sanitize("4 1a00") == "4100")
        #expect(WeightRules.sanitize("1234567") == "12345")
        #expect(WeightRules.grams("4100") == 4100)
        #expect(WeightRules.grams("") == nil)
        #expect(WeightRules.grams("0") == nil)
        #expect(WeightRules.grams("00") == nil)
    }
}
