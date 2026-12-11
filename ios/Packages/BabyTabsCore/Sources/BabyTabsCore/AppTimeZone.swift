import Foundation

/// The single calendar zone the app resolves days in, mirroring `frontend/src/lib/app-timezone.ts`
/// and `BabyTabs.Domain.Common.AppTimeZone`: "today" is the Stockholm calendar day for everyone,
/// never the device's day and never the UTC day. Nothing here reads the device zone or locale.
public enum AppTimeZone {
    /// The IANA id of the app's calendar zone; the one place this literal appears in Swift code.
    public static let id = "Europe/Stockholm"

    public struct DateParts: Equatable, Sendable {
        public let year: Int
        public let month: Int
        public let day: Int

        public init(year: Int, month: Int, day: Int) {
            self.year = year
            self.month = month
            self.day = day
        }
    }

    public struct InvalidDate: Error, CustomStringConvertible {
        public let function: String
        public let input: String
        public var description: String { "\(function) expects a YYYY-MM-DD date, received \"\(input)\"." }

        public init(function: String, input: String) {
            self.function = function
            self.input = input
        }
    }

    // The tz database ships with the OS; a missing Stockholm entry is a broken install, not input.
    private static let stockholm = calendar(TimeZone(identifier: id)!)
    // Date-only arithmetic runs in UTC so no DST transition can shift the result.
    private static let utc = calendar(TimeZone(identifier: "UTC")!)

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    /// The Stockholm calendar date `at` falls on, as `YYYY-MM-DD` (the `/events?date=` spelling).
    public static func appDateString(at: Date) -> String {
        format(appDateParts(at: at))
    }

    /// The Stockholm clock hour `at` falls in, 0–23.
    public static func appHour(at: Date) -> Int {
        stockholm.component(.hour, from: at)
    }

    /// The Stockholm calendar date of `at`, with a 1-based month.
    public static func appDateParts(at: Date) -> DateParts {
        partsOf(at, in: stockholm)
    }

    /// The calendar day before a `YYYY-MM-DD` date. Calendar arithmetic, never a 24-hour
    /// subtraction: a Stockholm day holds 23, 24 or 25 hours.
    public static func previousDateString(_ date: String) throws -> String {
        let parts = try parse(date, function: "previousDateString")
        return format(addDays(-1, to: parts))
    }

    /// The calendar day after a `YYYY-MM-DD` date; calendar arithmetic like `previousDateString`.
    public static func nextDateString(_ date: String) throws -> String {
        let parts = try parse(date, function: "nextDateString")
        return format(addDays(1, to: parts))
    }

    /// Today and yesterday in Stockholm, newest first: the two dates the Today screen fetches.
    public static func timelineDates(now: Date) -> (today: String, yesterday: String) {
        let today = appDateParts(at: now)
        return (format(today), format(addDays(-1, to: today)))
    }

    /// The calendar day `days` offset from a `YYYY-MM-DD` date.
    public static func addDays(_ days: Int, to date: String) throws -> String {
        let parts = try parse(date, function: "addDays")
        return format(addDays(days, to: parts))
    }

    /// The half-open UTC range `[start, end)` of a Stockholm calendar date. Both bounds are
    /// converted independently, so DST days come out 23 or 25 hours long.
    public static func dayRange(_ date: String) throws -> (start: Date, end: Date) {
        let parts = try parse(date, function: "dayRange")
        return (startOfDay(parts), startOfDay(addDays(1, to: parts)))
    }

    /// How much of `[start, end)` falls inside a Stockholm calendar date; never negative.
    public static func overlapWithDay(_ date: String, start: Date, end: Date) throws -> TimeInterval {
        let (dayStart, dayEnd) = try dayRange(date)
        let clippedStart = max(start, dayStart)
        let clippedEnd = min(end, dayEnd)
        return clippedEnd > clippedStart ? clippedEnd.timeIntervalSince(clippedStart) : 0
    }

    /// Splits `[start, end)` at every Stockholm midnight it crosses, oldest first.
    public static func splitByDay(start: Date, end: Date) -> [(date: String, duration: TimeInterval)] {
        guard end > start else { return [] }
        var parts: [(date: String, duration: TimeInterval)] = []
        var current = appDateString(at: start)
        let last = appDateString(at: end)
        while current <= last {
            if let overlap = try? overlapWithDay(current, start: start, end: end), overlap > 0 {
                parts.append((date: current, duration: overlap))
            }
            guard let next = try? nextDateString(current) else { break }
            current = next
        }
        return parts
    }

    private static func parse(_ date: String, function: String) throws -> DateParts {
        let invalid = InvalidDate(function: function, input: date)
        guard let match = date.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})/),
            let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        else { throw invalid }
        let parts = DateParts(year: year, month: month, day: day)
        // Round-trip through the calendar rejects impossible parts (2026-13-45, 2026-02-30)
        // instead of rolling them over the way JS Date does.
        guard let instant = utc.date(from: DateComponents(year: year, month: month, day: day)),
            partsOf(instant, in: utc) == parts
        else { throw invalid }
        return parts
    }

    private static func addDays(_ days: Int, to parts: DateParts) -> DateParts {
        let start = utc.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day))!
        return partsOf(utc.date(byAdding: .day, value: days, to: start)!, in: utc)
    }

    private static func startOfDay(_ parts: DateParts) -> Date {
        // Stockholm's DST switches happen at 02:00/03:00, so local midnight always exists.
        stockholm.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day))!
    }

    private static func partsOf(_ instant: Date, in calendar: Calendar) -> DateParts {
        let c = calendar.dateComponents([.year, .month, .day], from: instant)
        return DateParts(year: c.year!, month: c.month!, day: c.day!)
    }

    private static func format(_ parts: DateParts) -> String {
        String(format: "%04d-%02d-%02d", parts.year, parts.month, parts.day)
    }
}
