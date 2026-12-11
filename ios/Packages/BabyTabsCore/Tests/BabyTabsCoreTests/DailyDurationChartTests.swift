import Foundation
import Testing

@testable import BabyTabsCore

// Ports frontend/src/lib/daily-duration-chart.test.ts, one test per `it`. Bars sit on a categorical
// x-axis (one even slot per day), so the PWA's pixel slot assertions become bar order and count
// (spec D2). The scheme runs in Pacific/Auckland.

/// An oldest-first run of `n` days from `start`, with `totals` by index and zero elsewhere.
private func days(_ start: String, _ n: Int, _ totals: [Int: Int] = [:]) -> [DailyDuration] {
    let first = ChartDate.date(start)!
    return (0..<n).map { i in
        let day = ChartDate.utc.date(byAdding: .day, value: i, to: first)!
        let c = ChartDate.utc.dateComponents([.year, .month, .day], from: day)
        return DailyDuration(
            date: String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!), totalMinutes: totals[i] ?? 0)
    }
}

private func chart(
    _ days: [DailyDuration], _ language: String = "en", _ yAxis: DailyDurationChartScale.YAxis = .minutes
) -> DailyDurationChartScale {
    DailyDurationChartScale(days: days, language: language, yAxis: yAxis)
}

@Suite struct DailyDurationChartTests {
    @Test func returnsEmptyGeometryForAnEmptyRange() {
        let s = chart([])
        #expect(s.bars.isEmpty)
        #expect(s.yTicks.isEmpty)
        #expect(s.xTicks.isEmpty)
        #expect(s.yMax == 0)
    }

    @Test(arguments: [7, 30, 90])
    func rendersOneBarPerDayInOrder(n: Int) {
        let range = days("2026-07-01", n, [0: 20])
        let s = chart(range)
        #expect(s.bars.count == n)
        #expect(s.bars.map(\.date) == range.map(\.date))
        for bar in s.bars {
            #expect(bar.totalMinutes >= 0 && Double(bar.totalMinutes) <= s.yMax)
        }
    }

    // MARK: All-zero and flat totals

    @Test func givesEveryBarZeroWhenEveryDayIsZeroWithALegibleAxis() {
        let s = chart(days("2026-07-01", 30))
        #expect(s.bars.allSatisfy { $0.totalMinutes == 0 })
        #expect(s.yMax == 30)
    }

    @Test func keepsAFlatTotalOffTheTopOfThePlot() {
        let s = chart(days("2026-07-01", 7, Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, 20) })))
        #expect(s.yMax > 20)
        #expect(s.bars.allSatisfy { $0.totalMinutes > 0 && Double($0.totalMinutes) < s.yMax })
    }

    // MARK: y-domain and ticks

    @Test func isAlwaysZeroAnchored() {
        #expect(chart(days("2026-07-01", 7, [3: 45])).yTicks.first == 0)
    }

    @Test func ticksIncreaseUpTheAxis() {
        let ticks = chart(days("2026-07-01", 7, [3: 45])).yTicks
        #expect(ticks.count > 1)
        #expect(ticks == ticks.sorted() && Set(ticks).count == ticks.count)
        // Pins the PWA's values: 45 min → 0, 20, 40, 60.
        #expect(ticks == [0, 20, 40, 60])
    }

    @Test func theTallestBarsShareOfYMax() {
        let s = chart(days("2026-07-01", 7, [3: 45]))
        #expect(s.bars[3].totalMinutes == 45)
        #expect(s.yMax == 60)
    }

    // MARK: x-axis ticks

    @Test func labelsEveryDayInASevenDayRange() {
        let s = chart(days("2026-07-27", 7))
        #expect(s.xTicks.map(\.label) == ["Jul 27", "Jul 28", "Jul 29", "Jul 30", "Jul 31", "Aug 1", "Aug 2"])
    }

    @Test func thinsA30DayRangeToAtMostSixLabels() {
        let ticks = chart(days("2026-07-01", 30)).xTicks
        #expect(ticks.count <= 6)
        #expect(ticks.first?.label == "Jul 1")
        #expect(ticks.last?.label == "Jul 30")
    }

    @Test func thinsA90DayRangeToAtMostSixLabels() {
        let ticks = chart(days("2026-05-01", 90)).xTicks
        #expect(ticks.count <= 6)
        #expect(ticks.first?.label == "May 1")
        #expect(ticks.last?.label == "Jul 29")
    }

    @Test func localizesTheDateLabelsWithoutDisturbingTheGeometry() {
        let range = days("2026-07-01", 7, [2: 33])
        let english = chart(range, "en")
        let swedish = chart(range, "sv")
        #expect(english.xTicks.first?.label == "Jul 1")
        #expect(swedish.xTicks.first?.label == "1 juli")
        #expect(swedish.bars.map(\.label) == ["1 juli", "2 juli", "3 juli", "4 juli", "5 juli", "6 juli", "7 juli"])
        #expect(swedish.xTicks.map(\.date) == english.xTicks.map(\.date))
    }

    @Test func formatsTheBarLabelFromTheDateStringAlone() {
        #expect(
            chart(days("2026-01-01", 7)).bars.map(\.label) == [
                "Jan 1", "Jan 2", "Jan 3", "Jan 4", "Jan 5", "Jan 6", "Jan 7",
            ])
    }

    // MARK: The hours y-axis (sleep)

    @Test func stepsA20HourDayInSixHourGridlines() {
        let s = chart(days("2026-07-01", 7, [2: 20 * 60, 4: 13 * 60]), "en", .hours)
        #expect(s.yTicks == [0, 360, 720, 1080, 1440])
        #expect(s.yMax == 1440)
        #expect(Double(s.bars[2].totalMinutes) < s.yMax)
    }

    @Test func stepsA14HourDayInWholeHours() {
        let s = chart(days("2026-07-01", 30, [5: 14 * 60 + 20]), "en", .hours)
        #expect(s.yTicks.first == 0)
        #expect(s.yTicks.count > 2)
        #expect(s.yTicks.allSatisfy { $0.truncatingRemainder(dividingBy: 60) == 0 })
        #expect(s.yMax > 14 * 60 + 20)
    }

    @Test func usesHourlyGridlinesForAThreeHourDay() {
        #expect(chart(days("2026-07-01", 7, [0: 180]), "en", .hours).yTicks == [0, 60, 120, 180, 240])
    }

    @Test func fallsBackToHalfHourGridlinesForShortNaps() {
        #expect(chart(days("2026-07-01", 7, [3: 25]), "en", .hours).yTicks == [0, 30])
    }

    @Test func hoursChangesOnlyTheYDomain() {
        let range = days("2026-07-01", 30, [4: 600, 9: 45])
        let minutes = chart(range)
        let hours = chart(range, "en", .hours)
        #expect(hours.bars == minutes.bars)
        #expect(hours.xTicks == minutes.xTicks)
        #expect(hours.yTicks != minutes.yTicks)
    }

    @Test func defaultsToTheMinutesYAxis() {
        let range = days("2026-07-01", 7, [3: 45])
        #expect(DailyDurationChartScale(days: range, language: "en") == chart(range, "en", .minutes))
        #expect(chart(range).yTicks == [0, 20, 40, 60])
    }

    @Test func carriesTheSourceDateAndTotalThroughEachBar() {
        let bar = chart(days("2026-07-01", 7, [2: 33])).bars[2]
        #expect(bar.date == "2026-07-03" && bar.totalMinutes == 33 && bar.label == "Jul 3")
    }
}
