import Foundation
import Testing

@testable import BabyTabsCore

@Suite struct BreastfeedingStatsTests {
    private typealias F = SleepFixture
    private let end = "2026-12-05"

    private func feed(_ day: String, _ at: String, left: Int = 0, right: Int = 0) -> FinishedBreastfeed {
        FinishedBreastfeed(startedAt: F.at(day, at), leftSeconds: Double(left) * 60, rightSeconds: Double(right) * 60)
    }

    private func stats(_ feeds: [FinishedBreastfeed], days: Int = 7, now: String = "18:00") -> BreastfeedingStats {
        BreastfeedingStats(feeds: feeds, now: F.at(end, now), days: days)
    }

    private func back(_ days: Int) -> String { try! AppTimeZone.addDays(-days, to: end) }

    /// The pause between two segments is in neither side, and an open segment has no length.
    @Test func pausesAreExcluded() {
        let start = F.at(end, "10:00")
        func at(_ minute: Double) -> Date { start.addingTimeInterval(minute * 60) }
        let feed = FinishedBreastfeed(
            startedAt: start,
            segments: [
                BreastSegment(side: .left, startedAt: at(0), endedAt: at(10)),
                BreastSegment(side: .right, startedAt: at(25), endedAt: at(31)),
                BreastSegment(side: .left, startedAt: at(40), endedAt: at(42)),
                BreastSegment(side: .right, startedAt: at(50), endedAt: nil),
            ])
        #expect(feed.leftSeconds == 720 && feed.rightSeconds == 360)
    }

    /// Three feeds on one finished day, two on another, none on the rest; today's isn't averaged.
    @Test func averagesCountFinishedDaysWithAFeed() throws {
        let s = stats([
            feed(back(1), "08:00", left: 10, right: 10), feed(back(1), "12:00", left: 30),
            feed(back(1), "16:00", right: 12),
            feed(back(3), "09:00", left: 8, right: 10), feed(back(3), "14:00", left: 10, right: 10),
            feed(end, "09:00", left: 90),
        ])
        #expect(s.days.map(\.totalMinutes) == [0, 0, 0, 38, 0, 62, 90])
        #expect(s.days.last?.date == end)
        let k = try #require(s.summary)
        #expect(k.averageMinutes == 50)
        // 5 feeds over 2 days.
        #expect(k.feedsPerDay == 3)
        // 12, 18, 20, 20, 30: the median, not the mean.
        #expect(k.medianFeedMinutes == 20)
        // 58 of 100 minutes.
        #expect(k.leftPercent == 58)
        #expect(k.change == nil)
    }

    /// AC18: 23:50–00:10 is whole on the day it started.
    @Test func aFeedAcrossMidnightIsOnTheDayItStarted() {
        let s = stats([feed(back(1), "23:50", left: 10, right: 10), feed(end, "00:05", left: 6)])
        #expect(s.days.suffix(2).map(\.totalMinutes) == [20, 6])
    }

    @Test func aRangeWithOnlyTodayHasNoSummary() {
        let s = stats([feed(end, "09:00", left: 12)])
        #expect(s.summary == nil && s.days.last?.totalMinutes == 12)
        #expect(stats([]).summary == nil)
    }

    /// One feed a day of `now` minutes in the range, `before` minutes before it.
    private func change(_ days: Int, now: Int, before: Int, skip: (now: Int, before: Int) = (0, 0)) -> PeriodChange? {
        stats(
            (1..<days * 2).compactMap { back in
                let inRange = back < days
                guard back < (inRange ? days - skip.now : days * 2 - skip.before) else { return nil }
                return feed(self.back(back), "10:00", left: inRange ? now : before)
            }, days: days
        ).summary?.change
    }

    @Test(arguments: HistoryDays.allCases)
    func daysAreComparedToFiveMinutes(range: HistoryDays) {
        let days = range.rawValue
        #expect(change(days, now: 115, before: 126) == .less(minutes: 10))
        #expect(change(days, now: 126, before: 115) == .more(minutes: 10))
        #expect(change(days, now: 120, before: 115) == .same)
        #expect(change(days, now: 121, before: 115) == .more(minutes: 5))
        let spare = days - 1 - (days + 1) / 2
        #expect(change(days, now: 130, before: 100, skip: (spare, spare + 1)) == .more(minutes: 30))
        #expect(change(days, now: 130, before: 100, skip: (spare + 1, 0)) == nil)
        #expect(change(days, now: 130, before: 100, skip: (0, spare + 2)) == nil)
    }
}
