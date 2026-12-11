import Foundation
import Testing

@testable import BabyTabsCore

// Ports frontend/src/lib/app-timezone.test.ts and the DayRange/ToAppDate cases of
// backend/BabyTabs.Domain.Tests/AppTimeZoneTests.cs. The scheme's Test action pins TZ to
// Pacific/Auckland (10–12 h ahead of Stockholm), so a helper that reads the device zone lands on a
// different calendar date instead of a plausible wrong hour. `swift test` doesn't read the scheme:
// CI sets TZ=Pacific/Auckland itself, and the zone check runs only under CI so a plain local run
// passes in any zone (BabyTabsTests keeps the unconditional check for the Xcode test plans).

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

struct TestHarnessZone {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] != nil))
    func processZoneIsAuckland() {
        #expect(TimeZone.current.identifier == "Pacific/Auckland")
    }
}

struct AppDateStringTests {
    @Test func stockholmDateNotUTCDateLateInTheUTCDay() {
        #expect(AppTimeZone.appDateString(at: instant("2026-07-15T22:30:00Z")) == "2026-07-16")
    }

    @Test func stockholmDateNotDeviceDateWhenDeviceIsADayAhead() {
        #expect(AppTimeZone.appDateString(at: instant("2026-07-15T21:00:00Z")) == "2026-07-15")
    }

    @Test func stockholmDateAtTheFarEndOfTheSameOffset() {
        #expect(AppTimeZone.appDateString(at: instant("2026-07-15T23:30:00Z")) == "2026-07-16")
    }

    @Test(arguments: [
        ("2026-03-28T22:59:59Z", "2026-03-28"),
        ("2026-03-28T23:00:00Z", "2026-03-29"),
        ("2026-03-29T21:59:59Z", "2026-03-29"),
        ("2026-03-29T22:00:00Z", "2026-03-30"),
    ])
    func acrossSpringForward(at: String, expected: String) {
        #expect(AppTimeZone.appDateString(at: instant(at)) == expected)
    }

    @Test(arguments: [
        ("2026-10-24T21:59:59Z", "2026-10-24"),
        ("2026-10-24T22:00:00Z", "2026-10-25"),
        ("2026-10-25T00:30:00Z", "2026-10-25"),
        ("2026-10-25T01:30:00Z", "2026-10-25"),
        ("2026-10-25T22:59:59Z", "2026-10-25"),
        ("2026-10-25T23:00:00Z", "2026-10-26"),
    ])
    func acrossFallBackIncludingTheRepeatedHour(at: String, expected: String) {
        #expect(AppTimeZone.appDateString(at: instant(at)) == expected)
    }

    @Test func zeroPadsMonthsAndDays() {
        #expect(AppTimeZone.appDateString(at: instant("2026-01-05T12:00:00Z")) == "2026-01-05")
    }
}

struct AppHourTests {
    @Test func stockholmHourWhileDeviceIsAuckland() {
        #expect(AppTimeZone.appHour(at: instant("2026-07-15T13:00:00Z")) == 15)
    }

    @Test func midnightIsZero() {
        #expect(AppTimeZone.appHour(at: instant("2026-07-14T22:00:00Z")) == 0)
    }

    @Test func consistentWithAppDateString() {
        let at = instant("2026-07-15T22:30:00Z")
        #expect(AppTimeZone.appDateString(at: at) == "2026-07-16")
        #expect(AppTimeZone.appHour(at: at) == 0)
    }

    @Test(arguments: [
        ("2026-03-29T00:59:00Z", 1),
        ("2026-03-29T01:00:00Z", 3),
        ("2026-03-28T12:00:00Z", 13),
        ("2026-03-29T12:00:00Z", 14),
    ])
    func acrossSpringForward(at: String, expected: Int) {
        #expect(AppTimeZone.appHour(at: instant(at)) == expected)
    }

    @Test(arguments: [
        ("2026-10-24T12:00:00Z", 14),
        ("2026-10-25T12:00:00Z", 13),
        ("2026-10-25T00:30:00Z", 2),
        ("2026-10-25T01:30:00Z", 2),
    ])
    func acrossFallBack(at: String, expected: Int) {
        #expect(AppTimeZone.appHour(at: instant(at)) == expected)
    }
}

struct PreviousDateStringTests {
    @Test(arguments: [
        ("2026-07-16", "2026-07-15"),
        ("2026-07-01", "2026-06-30"),
        ("2026-01-01", "2025-12-31"),
        ("2028-02-29", "2028-02-28"),
        ("2028-03-01", "2028-02-29"),
        ("2026-03-01", "2026-02-28"),
        ("2026-03-29", "2026-03-28"),
        ("2026-03-30", "2026-03-29"),
        ("2026-10-25", "2026-10-24"),
        ("2026-10-26", "2026-10-25"),
    ])
    func mapsToTheDayBefore(date: String, expected: String) throws {
        #expect(try AppTimeZone.previousDateString(date) == expected)
    }

    // The JS version rolls 2026-02-30 forward; this one rejects it (spec edge case).
    @Test(arguments: ["nonsense", "2026-7-1", "2026-07", "", "2026-13-45", "2026-00-10", "2026-02-30", "２０２６-07-16"])
    func rejectsWithAnErrorNamingTheInput(bad: String) {
        let error = #expect(throws: AppTimeZone.InvalidDate.self) {
            try AppTimeZone.previousDateString(bad)
        }
        #expect(error?.input == bad)
        #expect(error.map { String(describing: $0) }?.contains("previousDateString expects a YYYY-MM-DD") == true)
    }
}

struct NextDateStringTests {
    @Test(arguments: [
        ("2026-07-15", "2026-07-16"),
        ("2026-07-31", "2026-08-01"),
        ("2026-12-31", "2027-01-01"),
        ("2028-02-28", "2028-02-29"),
        ("2026-02-28", "2026-03-01"),
        // DST: the 23-hour and 25-hour Stockholm days still step one calendar day.
        ("2026-03-28", "2026-03-29"),
        ("2026-03-29", "2026-03-30"),
        ("2026-10-24", "2026-10-25"),
        ("2026-10-25", "2026-10-26"),
    ])
    func mapsToTheDayAfter(date: String, expected: String) throws {
        #expect(try AppTimeZone.nextDateString(date) == expected)
    }

    @Test func undoesPreviousDateString() throws {
        #expect(try AppTimeZone.nextDateString(AppTimeZone.previousDateString("2026-03-30")) == "2026-03-30")
    }

    @Test func rejectsAnImpossibleDate() {
        let error = #expect(throws: AppTimeZone.InvalidDate.self) { try AppTimeZone.nextDateString("2026-02-30") }
        #expect(error.map { String(describing: $0) }?.contains("nextDateString expects a YYYY-MM-DD") == true)
    }
}

struct AppDatePartsTests {
    @Test func splitsIntoOneBasedParts() {
        #expect(AppTimeZone.appDateParts(at: instant("2026-01-05T12:00:00Z")) == .init(year: 2026, month: 1, day: 5))
    }

    @Test func reportsTheStockholmDayNotTheHostOne() {
        #expect(AppTimeZone.appDateParts(at: instant("2026-07-15T22:30:00Z")) == .init(year: 2026, month: 7, day: 16))
    }

    @Test func agreesWithAppDateString() {
        let at = instant("2026-12-31T23:30:00Z")
        let p = AppTimeZone.appDateParts(at: at)
        #expect(String(format: "%04d-%02d-%02d", p.year, p.month, p.day) == AppTimeZone.appDateString(at: at))
    }
}

struct TimelineDatesTests {
    @Test(arguments: [
        ("2026-07-15T12:00:00Z", "2026-07-15", "2026-07-14"),
        ("2026-07-15T22:30:00Z", "2026-07-16", "2026-07-15"),
        ("2027-01-01T12:00:00Z", "2027-01-01", "2026-12-31"),
        ("2026-10-25T12:00:00Z", "2026-10-25", "2026-10-24"),
        ("2026-03-29T12:00:00Z", "2026-03-29", "2026-03-28"),
    ])
    func todayAndYesterday(now: String, today: String, yesterday: String) {
        let dates = AppTimeZone.timelineDates(now: instant(now))
        #expect(dates.today == today)
        #expect(dates.yesterday == yesterday)
    }
}

struct DayRangeTests {
    @Test(arguments: [
        ("2026-07-15", "2026-07-14T22:00:00Z", "2026-07-15T22:00:00Z", 24),  // summer
        ("2026-01-15", "2026-01-14T23:00:00Z", "2026-01-15T23:00:00Z", 24),  // winter
        ("2026-03-29", "2026-03-28T23:00:00Z", "2026-03-29T22:00:00Z", 23),  // spring forward
        ("2026-10-25", "2026-10-24T22:00:00Z", "2026-10-25T23:00:00Z", 25),  // fall back
    ])
    func boundsAndLength(date: String, start: String, end: String, hours: Int) throws {
        let range = try AppTimeZone.dayRange(date)
        #expect(range.start == instant(start))
        #expect(range.end == instant(end))
        #expect(range.end.timeIntervalSince(range.start) == TimeInterval(hours * 3600))
    }

    static let adjacent = [
        ("2026-07-15", "2026-07-16"),
        ("2026-01-15", "2026-01-16"),
        ("2026-03-28", "2026-03-29"),
        ("2026-03-29", "2026-03-30"),
        ("2026-10-24", "2026-10-25"),
        ("2026-10-25", "2026-10-26"),
    ]

    @Test(arguments: adjacent)
    func halfOpenWhenDatesAreAdjacent(date: String, next: String) throws {
        #expect(try AppTimeZone.dayRange(date).end == AppTimeZone.dayRange(next).start)
    }

    @Test(arguments: adjacent)
    func splitsAtMidnightWhenInstantsStraddleTheDayEnd(date: String, next: String) throws {
        let end = try AppTimeZone.dayRange(date).end
        #expect(AppTimeZone.appDateString(at: end.addingTimeInterval(-0.001)) == date)
        #expect(AppTimeZone.appDateString(at: end) == next)
        #expect(AppTimeZone.appDateString(at: end.addingTimeInterval(0.001)) == next)
    }

    @Test func rejectsABadDate() {
        #expect(throws: AppTimeZone.InvalidDate.self) { try AppTimeZone.dayRange("2026-02-30") }
    }
}

struct AppTimeZoneIdTests {
    @Test func isTheStockholmIanaId() {
        #expect(AppTimeZone.id == "Europe/Stockholm")
    }
}

struct AppTimeZoneSplitTests {
    @Test func overlapWithDayHandlesSpringForward23HourDay() throws {
        // 2026-03-29 in Stockholm is 23 hours: 2026-03-28T23:00:00Z .. 2026-03-29T22:00:00Z
        let overlap = try AppTimeZone.overlapWithDay(
            "2026-03-29",
            start: instant("2026-03-28T22:00:00Z"),
            end: instant("2026-03-30T00:00:00Z")
        )
        #expect(overlap == 23 * 3600)
    }

    @Test func overlapWithDayHandlesFallBack25HourDay() throws {
        // 2026-10-25 in Stockholm is 25 hours: 2026-10-24T22:00:00Z .. 2026-10-25T23:00:00Z
        let overlap = try AppTimeZone.overlapWithDay(
            "2026-10-25",
            start: instant("2026-10-24T20:00:00Z"),
            end: instant("2026-10-26T00:00:00Z")
        )
        #expect(overlap == 25 * 3600)
    }

    @Test func splitByDaySplitsOvernightAcrossDSTBoundaries() throws {
        // Spring forward: 2026-03-28 23:30 CET (22:30Z) to 2026-03-29 03:30 CEST (01:30Z) = 3 hours total:
        // 30m on 2026-03-28 (22:30Z..23:00Z) and 150m on 2026-03-29 (23:00Z..01:30Z)
        let spring = AppTimeZone.splitByDay(
            start: instant("2026-03-28T22:30:00Z"),
            end: instant("2026-03-29T01:30:00Z")
        )
        try #require(spring.count == 2)
        #expect(spring[0].date == "2026-03-28")
        #expect(spring[0].duration == 30 * 60)
        #expect(spring[1].date == "2026-03-29")
        #expect(spring[1].duration == 150 * 60)

        // Fall back: 2026-10-24 23:30 CEST (21:30Z) to 2026-10-25 03:30 CET (02:30Z) = 5 hours total:
        // 30m on 2026-10-24 (21:30Z..22:00Z) and 270m on 2026-10-25 (22:00Z..02:30Z)
        let fall = AppTimeZone.splitByDay(
            start: instant("2026-10-24T21:30:00Z"),
            end: instant("2026-10-25T02:30:00Z")
        )
        try #require(fall.count == 2)
        #expect(fall[0].date == "2026-10-24")
        #expect(fall[0].duration == 30 * 60)
        #expect(fall[1].date == "2026-10-25")
        #expect(fall[1].duration == 270 * 60)
    }

    @Test func splitByDayReturnsEmptyWhenEndNotAfterStart() {
        let t = instant("2026-07-15T10:00:00Z")
        #expect(AppTimeZone.splitByDay(start: t, end: t).isEmpty)
        #expect(AppTimeZone.splitByDay(start: t, end: t.addingTimeInterval(-60)).isEmpty)
    }
}
