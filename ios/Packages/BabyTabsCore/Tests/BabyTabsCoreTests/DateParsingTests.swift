import Foundation
import Testing

@testable import BabyTabsCore

// SWF-112: one hand-written `YYYY-MM-DD` parser behind AppTimeZone, ChartDate and LeapSchedule.

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

@Suite struct ParseDatePartsTests {
    @Test(arguments: [
        ("2026-07-16", 2026, 7, 16),
        ("2000-02-29", 2000, 2, 29),  // divisible by 400: leap
        ("2028-02-29", 2028, 2, 29),
        ("0001-01-01", 1, 1, 1),
        ("9999-12-31", 9999, 12, 31),
        ("2026-04-30", 2026, 4, 30),
    ])
    func acceptsRealDates(text: String, year: Int, month: Int, day: Int) {
        #expect(AppTimeZone.parseDateParts(text) == .init(year: year, month: month, day: day))
    }

    @Test(arguments: [
        "0000-01-01", "2026-00-10", "2026-13-45", "2026-02-29", "1900-02-29", "2026-02-30", "2026-04-31",
        "2026-01-00", "2026-01-32",
    ])
    func rejectsImpossibleDates(text: String) {
        #expect(AppTimeZone.parseDateParts(text) == nil)
        #expect(AppTimeZone.utcMidnight(text) == nil)
        #expect(ChartDate.date(text) == nil)
        #expect(throws: AppTimeZone.InvalidDate.self) { try AppTimeZone.dayRange(text) }
    }

    @Test(arguments: [
        "２０２６-07-16", "٢٠٢٦-٠٧-١٦", " 2026-07-16", "2026-07-16 ", "2026-7-1", "2026-07-01T00:00:00Z", "", "nonsense",
        "2026/07/16", "2026-07-1a", "+026-07-16", "-026-07-16", "2026-07_16", "2026-07-16\n", "2026-0é-16",
    ])
    func rejectsAnythingButExactAsciiDigits(text: String) {
        #expect(AppTimeZone.parseDateParts(text) == nil)
        #expect(ChartDate.date(text) == nil)
        #expect(LeapSchedule.daysBetween(text, "2026-07-16") == nil)
    }

    @Test func utcMidnightIsMidnightUTC() {
        #expect(AppTimeZone.utcMidnight("2026-07-16") == instant("2026-07-16T00:00:00Z"))
        #expect(ChartDate.date("2028-02-29") == instant("2028-02-29T00:00:00Z"))
    }

    @Test func leapScheduleStillCountsDays() {
        #expect(LeapSchedule.daysBetween("2026-01-01", "2026-07-15") == 195)
        #expect(LeapSchedule.daysBetween("2028-02-28", "2028-03-01") == 2)
    }

    // The pure day stepping must agree with Foundation's Gregorian calendar wherever that calendar
    // is Gregorian (after 1582), including century and 400-year leap rules.
    @Test(arguments: [("1899-12-30", 2000), ("1999-12-30", 800), ("2026-01-01", 4000), ("2096-12-25", 3000)])
    func addDaysMatchesFoundation(from start: String, days: Int) throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let origin = try #require(AppTimeZone.utcMidnight(start))
        let offsets: [Int] = Array(stride(from: -days, through: days, by: 7)) + [-1, 1, 59, 60, 365, 366]
        for offset in offsets {
            let expected = utc.date(byAdding: .day, value: offset, to: origin)!
            let c = utc.dateComponents([.year, .month, .day], from: expected)
            let text = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
            #expect(try AppTimeZone.addDays(offset, to: start) == text, "\(start) + \(offset)")
        }
    }
}

@Suite struct SplitByDayFastPathTests {
    @Test func sameDayIsOnePieceOfTheWholeInterval() {
        let pieces = AppTimeZone.splitByDay(
            start: instant("2026-07-15T08:00:00Z"), end: instant("2026-07-15T08:17:30Z"))
        #expect(pieces.count == 1)
        #expect(pieces.first?.date == "2026-07-15")
        #expect(pieces.first?.duration == 17.5 * 60)
    }

    @Test func wholeSpringForwardAndFallBackDaysUseElapsedTime() {
        // Same day, across the switch: 01:00–05:00 local is 3 h in spring and 5 h in autumn.
        let spring = AppTimeZone.splitByDay(
            start: instant("2026-03-29T00:00:00Z"), end: instant("2026-03-29T03:00:00Z"))
        #expect(spring.map(\.date) == ["2026-03-29"])
        #expect(spring.first?.duration == TimeInterval(3 * 3600))
        let fall = AppTimeZone.splitByDay(start: instant("2026-10-24T23:00:00Z"), end: instant("2026-10-25T04:00:00Z"))
        #expect(fall.map(\.date) == ["2026-10-25"])
        #expect(fall.first?.duration == TimeInterval(5 * 3600))
    }

    @Test func multiDayCoversEveryDayInBetweenWithItsRealLength() {
        // 2026-03-28 12:00 CET → 2026-03-30 12:00 CEST: 12 h, the 23 h day, 12 h.
        let pieces = AppTimeZone.splitByDay(
            start: instant("2026-03-28T11:00:00Z"), end: instant("2026-03-30T10:00:00Z"))
        #expect(pieces.map(\.date) == ["2026-03-28", "2026-03-29", "2026-03-30"])
        #expect(pieces.map(\.duration) == [TimeInterval](arrayLiteral: 43_200, 82_800, 43_200))
    }

    @Test func endingExactlyAtMidnightEmitsNoEmptySecondDay() throws {
        let (start, end) = try AppTimeZone.dayRange("2026-07-15")
        let pieces = AppTimeZone.splitByDay(start: start.addingTimeInterval(3600), end: end)
        #expect(pieces.map(\.date) == ["2026-07-15"])
        #expect(pieces.first?.duration == TimeInterval(23 * 3600))
    }

    @Test func zoneWhoseDSTSkipsMidnightStillSplits() {
        // Santiago springs forward at 00:00 on 2026-09-06: the day starts at 01:00 local (04:00Z).
        let santiago = TimeZone(identifier: "America/Santiago")!
        let pieces = AppTimeZone.splitByDay(
            start: instant("2026-09-06T02:00:00Z"), end: instant("2026-09-06T06:00:00Z"), in: santiago)
        #expect(pieces.map(\.date) == ["2026-09-05", "2026-09-06"])
        #expect(pieces.map(\.duration) == [TimeInterval](arrayLiteral: 7200, 7200))
    }
}

// Regression guards, not benchmarks: unoptimized Debug builds on a loaded CI runner, median of 3.
// Before SWF-112 each took 0.14–0.17 s in Debug on an Apple-silicon Mac; now each takes 1–20 ms.
@Suite struct DateHotPathPerformanceTests {
    private typealias F = SleepFixture
    private let today = "2026-11-20"

    private func median(_ label: String, _ work: () -> Void) -> Duration {
        work()
        let clock = ContinuousClock()
        let runs = (0..<3).map { _ in clock.measure(work) }.sorted()
        print("\(label): \(runs[1]) (median of \(runs))")
        return runs[1]
    }

    @Test("90 days of breastfeeding segments split by day under 100 ms")
    func breastfeedingSplit() throws {
        let (first, _) = try AppTimeZone.dayRange(AppTimeZone.addDays(-89, to: today))
        // 1,800 segments of 15 min every 71 min; some cross midnight.
        let segments = (0..<1800).map { i in
            let start = first.addingTimeInterval(Double(i) * 71 * 60)
            return (start, start.addingTimeInterval(15 * 60))
        }
        var pieces = 0
        let elapsed = median("90d breast splitByDay") {
            pieces = segments.reduce(0) { $0 + AppTimeZone.splitByDay(start: $1.0, end: $1.1).count }
        }
        #expect(pieces > 1800)
        #expect(elapsed < .milliseconds(100), "took \(elapsed)")
    }

    @Test("90-day sleep pattern over 96 days of sleeps: 2 builds under 100 ms")
    func sleepPattern() {
        let sleeps = SyntheticBaby.generate(
            .init(seed: 7, firstWake: (85, 95), wakeGrowthPerNap: 15), lastDay: today, days: 96)
        #expect(sleeps.count >= 400, "\(sleeps.count)")
        let now = F.at(today, "18:00")
        let elapsed = median("90d SleepPatternStats x2 (\(sleeps.count) sleeps)") {
            for _ in 0..<2 { _ = SleepPatternStats(rule: BabyDays(sleeps: sleeps, now: now), days: 90, ageDays: 120) }
        }
        #expect(elapsed < .milliseconds(100), "took \(elapsed)")
    }

    @Test("Sleep plan strip from 60 days of sleeps: 10 calls under 50 ms")
    func dayMap() {
        let sleeps = SyntheticBaby.generate(.init(seed: 7, firstWake: (85, 95), wakeGrowthPerNap: 15), lastDay: today)
        #expect(sleeps.count >= 280, "\(sleeps.count)")
        let now = F.at(today, "14:00")
        let day = BabyDays(sleeps: sleeps, now: now).current
        var strip: SleepPlanStrip?
        let elapsed = median("60d SleepPlanStrip x10 (\(sleeps.count) sleeps)") {
            for _ in 0..<10 { strip = SleepPlanStrip(sleeps: sleeps, day: day, prediction: nil, now: now) }
        }
        #expect(strip?.blocks.first?.kind == .night, "the strip starts with last night")
        #expect(elapsed < .milliseconds(50), "took \(elapsed)")
    }
}
