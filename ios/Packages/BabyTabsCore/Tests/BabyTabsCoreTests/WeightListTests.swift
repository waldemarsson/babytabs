import Testing

@testable import BabyTabsCore

// Ports frontend/src/lib/weight-list.test.ts. Fixtures are oldest first, as the backend returns them.

private func weight(_ measuredOn: String, _ grams: Int) -> Weight {
    Weight(id: "\(measuredOn)-\(grams)", measuredOn: measuredOn, grams: grams)
}

@Suite struct WeightListTests {
    @Test func returnsNoRowsForAnEmptyHistory() {
        #expect(WeightRow.build([]) == [])
    }

    @Test func flipsTheBackendOrderToNewestFirst() {
        let rows = WeightRow.build([weight("2026-07-01", 3800), weight("2026-07-15", 4100), weight("2026-07-30", 4400)])
        #expect(rows.map(\.weight.measuredOn) == ["2026-07-30", "2026-07-15", "2026-07-01"])
    }

    @Test func givesEachRowItsChangeSinceThePreviousMeasurement() {
        let rows = WeightRow.build([weight("2026-07-01", 3800), weight("2026-07-15", 4100), weight("2026-07-30", 4400)])
        #expect(rows.map(\.deltaGrams) == [300, 300, nil])
    }

    @Test func givesTheOldestMeasurementNoDelta() {
        let rows = WeightRow.build([weight("2026-07-01", 3800), weight("2026-07-15", 4100)])
        #expect(rows.count == 2)
        #expect(rows.last?.deltaGrams == nil)
    }

    @Test func reportsALossAsANegativeDelta() {
        let rows = WeightRow.build([weight("2026-07-01", 3800), weight("2026-07-15", 3720)])
        #expect(rows.first?.deltaGrams == -80)
    }

    @Test func reportsAnUnchangedWeightAsAZeroDelta() {
        let rows = WeightRow.build([weight("2026-07-01", 3800), weight("2026-07-15", 3800)])
        #expect(rows.first?.deltaGrams == 0)
    }

    @Test func comparesSameDateReadingsInBackendOrder() {
        let rows = WeightRow.build([weight("2026-07-01", 3000), weight("2026-07-30", 3000), weight("2026-07-30", 3100)])
        #expect(rows.map(\.deltaGrams) == [100, 0, nil])
    }

    // From ChartsFormatTests: the pure halves of the weight list copy and input.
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

    @Test func aDateOutsideThisYearHasItsYear() {
        #expect(ChartDate.short("2026-07-01", today: "2026-12-05", language: "en") == "Jul 1")
        #expect(ChartDate.short("2026-07-01", today: "2027-01-02", language: "en") == "Jul 1, 2026")
        #expect(ChartDate.short("2026-07-01", today: "2027-01-02", language: "sv") == "1 juli 2026")
    }

    // MARK: The latest change

    @Test func changeIsTheLatestAgainstTheOneBefore() throws {
        let up = try #require(
            WeightChange([weight("2026-10-14", 3800), weight("2026-11-11", 4650), weight("2026-12-02", 5200)]))
        #expect(up.deltaGrams == 550 && up.days == 21 && up.weeks == 3)
        #expect(up.gramsPerWeek == 180)
        let down = try #require(WeightChange([weight("2026-07-01", 3800), weight("2026-07-06", 3720)]))
        #expect(down.deltaGrams == -80 && down.days == 5 && down.weeks == nil && down.gramsPerWeek == nil)
        let same = try #require(WeightChange([weight("2026-07-01", 3800), weight("2026-07-22", 3800)]))
        #expect(same.deltaGrams == 0 && same.weeks == 3 && same.gramsPerWeek == nil)
    }

    /// Whole weeks and a rate from 14 days on, the rate from the exact days.
    @Test func weeksStartAtFourteenDays() throws {
        let days13 = try #require(WeightChange([weight("2026-07-01", 3800), weight("2026-07-14", 4060)]))
        #expect(days13.days == 13 && days13.weeks == nil && days13.gramsPerWeek == nil)
        let days14 = try #require(WeightChange([weight("2026-07-01", 3800), weight("2026-07-15", 4060)]))
        #expect(days14.weeks == 2 && days14.gramsPerWeek == 130)
        // 20 days: "2 weeks", but 260 g over 20 days is 91 g a week, not 130.
        let days20 = try #require(WeightChange([weight("2026-07-01", 3800), weight("2026-07-21", 4060)]))
        #expect(days20.weeks == 2 && days20.gramsPerWeek == 90)
        // 10 g in 4 weeks rounds to nothing a week.
        #expect(WeightChange([weight("2026-07-01", 3800), weight("2026-07-29", 3810)])?.gramsPerWeek == nil)
    }

    @Test func noChangeForASingleWeightOrTwoOnOneDate() {
        #expect(WeightChange([]) == nil)
        #expect(WeightChange([weight("2026-07-01", 3800)]) == nil)
        #expect(WeightChange([weight("2026-07-01", 3800), weight("2026-07-01", 3900)]) == nil)
    }
}
