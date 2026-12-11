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
}
