import Foundation
import Testing

@testable import BabyTabsCore

// Ports frontend/src/lib/weight-chart.test.ts, one test per `it`. The PWA asserts pixel positions;
// here the same rules show up as fractions of the plot (spec D2). The scheme runs in
// Pacific/Auckland, so a label read in the device zone would land on the wrong day.

/// The backend's validation range: the y-domain must never widen out to it.
private let validationMin = 200.0
private let validationMax = 30_000.0

private func weight(_ measuredOn: String, _ grams: Int, id: String? = nil) -> Weight {
    Weight(id: id ?? measuredOn, measuredOn: measuredOn, grams: grams)
}

private func scale(_ weights: [Weight], _ language: String = "en") -> WeightChartScale {
    WeightChartScale(weights: weights, language: language)
}

@Suite struct WeightChartTests {
    @Test func returnsNoPointsForAnEmptyHistory() {
        let empty = scale([])
        #expect(empty.points.isEmpty)
        #expect(empty.yTicks.isEmpty)
        #expect(empty.xTicks.isEmpty)
    }

    // MARK: y-domain

    @Test func bracketsTheDataWithoutAnchoringAtZero() {
        let s = scale([weight("2026-07-01", 3800), weight("2026-07-15", 4600)])
        #expect(s.yMin > 0)
        #expect(s.yMin <= 3800)
        #expect(s.yMax >= 4600)
    }

    @Test func staysFarInsideTheValidationRange() {
        let s = scale([weight("2026-07-01", 3800), weight("2026-07-15", 4600)])
        #expect(s.yMin > validationMin)
        #expect(s.yMax < validationMax)
    }

    @Test func synthesizesAWindowAroundASingleReading() {
        let s = scale([weight("2026-07-01", 4000)])
        #expect(s.yMin > 0)
        #expect(s.yMin < 4000)
        #expect(s.yMax > 4000)
    }

    @Test func synthesizesTheSameWindowForSeveralIdenticalReadings() {
        let single = scale([weight("2026-07-01", 4000)])
        let repeated = scale([weight("2026-07-01", 4000), weight("2026-07-08", 4000), weight("2026-07-15", 4000)])
        #expect(repeated.yMin == single.yMin)
        #expect(repeated.yMax == single.yMax)
    }

    @Test func appliesThe200GramMinimumSpan() {
        let s = scale([weight("2026-07-01", 4000), weight("2026-07-15", 4010)])
        #expect(s.yMax - s.yMin >= 200)
    }

    @Test func alwaysSpansAtLeastOneTickStep() {
        let s = scale([weight("2026-07-01", 4000)])
        #expect(s.yMax > s.yMin)
        #expect(s.yTicks.count > 1)
    }

    /// Not a PWA case: pins the values the PWA's builder returns for these inputs so the iOS axis reads the same.
    @Test func ticksMatchThePWAsNiceSteps() {
        let s = scale([weight("2026-07-01", 3800), weight("2026-07-15", 4600)])
        #expect(s.yMin == 3500 && s.yMax == 5000)
        #expect(s.yTicks == [3500, 4000, 4500, 5000])
        #expect(scale([weight("2026-07-01", 4000)]).yTicks == [3800, 3900, 4000, 4100, 4200])
    }

    // MARK: Point placement

    @Test func mapsTheHeaviestReadingNearestTheTop() {
        let s = scale([weight("2026-07-01", 3800), weight("2026-07-15", 4600)])
        #expect(s.yFraction(Double(s.points[1].grams)) > s.yFraction(Double(s.points[0].grams)))
    }

    @Test func spreadsPointsLeftToRightByDate() {
        let s = scale([weight("2026-07-01", 3800), weight("2026-07-08", 4100), weight("2026-07-15", 4600)])
        // The PWA's 18 / 150 / 282 px of 300: a 6 % inset at each end.
        let fractions = s.points.map { s.xFraction($0.date) }
        #expect(fractions.count == 3)
        for (actual, expected) in zip(fractions, [0.06, 0.5, 0.94]) {
            #expect(abs(actual - expected) < 1e-9)
        }
    }

    @Test func insetsTheFirstAndLastPoint() {
        let s = scale([weight("2026-07-01", 3800), weight("2026-07-15", 4600)])
        let first = s.xFraction(s.points[0].date)
        let last = s.xFraction(s.points[1].date)
        #expect(first > 0)
        #expect(last < 1)
        #expect(abs(first - (1 - last)) < 1e-9)
    }

    @Test func centersEveryPointWhenTheHistoryIsOneDate() {
        let s = scale([weight("2026-07-01", 4000, id: "a"), weight("2026-07-01", 4200, id: "b")])
        #expect(s.points.map { s.xFraction($0.date) } == [0.5, 0.5])
    }

    @Test func carriesTheSourceDataThrough() throws {
        let point = try #require(scale([weight("2026-07-01", 4000, id: "w1")]).points.first)
        #expect(point.id == "w1")
        #expect(point.grams == 4000)
        #expect(point.measuredOn == "2026-07-01")
    }

    // MARK: x-axis ticks

    @Test func labelsEveryDateOfAShortHistory() {
        let s = scale([weight("2026-07-01", 3800), weight("2026-07-15", 4600)])
        #expect(s.xTicks.map(\.label) == ["Jul 1", "Jul 15"])
    }

    @Test func collapsesRepeatedDatesToOneLabel() {
        let s = scale([weight("2026-07-01", 4000, id: "a"), weight("2026-07-01", 4200, id: "b")])
        #expect(s.xTicks.count == 1)
    }

    @Test func thinsALongHistoryToAtMostSixLabels() {
        let weights = (0..<10).map { weight(String(format: "2026-07-%02d", 1 + 2 * $0), 3800 + 50 * $0) }
        let labels = scale(weights).xTicks.map(\.label)
        #expect(labels.count <= 6)
        #expect(labels.first == "Jul 1")
        #expect(labels.last == "Jul 19")
    }

    @Test func localizesAxisDatesWithoutDisturbingTheGeometry() {
        let weights = [weight("2026-07-01", 3800), weight("2026-07-15", 4200), weight("2026-07-19", 4250)]
        let english = scale(weights, "en").xTicks
        let swedish = scale(weights, "sv").xTicks
        #expect(english.map(\.label) == ["Jul 1", "Jul 15", "Jul 19"])
        #expect(swedish.map(\.label) == ["1 juli", "15 juli", "19 juli"])
        #expect(swedish.map(\.date) == english.map(\.date))
    }
}
