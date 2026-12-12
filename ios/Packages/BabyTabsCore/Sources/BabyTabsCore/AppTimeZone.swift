import Foundation
import os

/// The single calendar zone the app resolves days in, mirroring `frontend/src/lib/app-timezone.ts`
/// and `BabyTabs.Domain.Common.AppTimeZone`: by default "today" is the Stockholm calendar day for
/// everyone, never the UTC day. With "Follow device timezone" on (per iPhone, SWF-71) it is the
/// device's day instead; `current` is that resolved zone and every function here defaults to it.
public enum AppTimeZone {
    /// The IANA id of the app's default calendar zone; the one place this literal appears in Swift.
    public static let id = "Europe/Stockholm"
    // The tz database ships with the OS; a missing Stockholm entry is a broken install, not input.
    public static let defaultZone = TimeZone(identifier: id)!

    private static let followsDeviceState = OSAllocatedUnfairLock(initialState: false)

    /// Set by the app from the per-iPhone setting, at launch and when it changes.
    public static var followsDevice: Bool {
        get { followsDeviceState.withLock { $0 } }
        set { followsDeviceState.withLock { $0 = newValue } }
    }

    /// The zone days, clock times and the sleep engine use now.
    public static var current: TimeZone { resolve(followsDevice: followsDevice, device: .current) }

    public static func resolve(followsDevice: Bool, device: TimeZone) -> TimeZone {
        followsDevice ? device : defaultZone
    }

    /// A zone's place for Settings: "New York" from `America/New_York`; the abbreviation for an id
    /// with no place ("GMT").
    public static func displayName(_ zone: TimeZone) -> String {
        let parts = zone.identifier.split(separator: "/")
        guard parts.count > 1, let place = parts.last else { return zone.abbreviation() ?? zone.identifier }
        return place.replacingOccurrences(of: "_", with: " ")
    }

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

    private static let stockholm = calendar(defaultZone)
    // Date-only arithmetic runs in UTC so no DST transition can shift the result.
    private static let utc = calendar(TimeZone(identifier: "UTC")!)

    /// A Gregorian calendar in `zone`; the Stockholm one is built once.
    public static func calendar(in zone: TimeZone) -> Calendar {
        zone == defaultZone ? stockholm : calendar(zone)
    }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    /// The calendar date `at` falls on in `zone`, as `YYYY-MM-DD` (the `/events?date=` spelling).
    public static func appDateString(at: Date, in zone: TimeZone = current) -> String {
        format(appDateParts(at: at, in: zone))
    }

    /// The clock hour `at` falls in, 0–23.
    public static func appHour(at: Date, in zone: TimeZone = current) -> Int {
        calendar(in: zone).component(.hour, from: at)
    }

    /// The calendar date of `at`, with a 1-based month.
    public static func appDateParts(at: Date, in zone: TimeZone = current) -> DateParts {
        partsOf(at, in: calendar(in: zone))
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

    /// Today and yesterday, newest first: the two dates the Today screen fetches.
    public static func timelineDates(now: Date, in zone: TimeZone = current) -> (today: String, yesterday: String) {
        let today = appDateParts(at: now, in: zone)
        return (format(today), format(addDays(-1, to: today)))
    }

    /// The calendar day `days` offset from a `YYYY-MM-DD` date.
    public static func addDays(_ days: Int, to date: String) throws -> String {
        let parts = try parse(date, function: "addDays")
        return format(addDays(days, to: parts))
    }

    /// The half-open UTC range `[start, end)` of a calendar date in `zone`. Both bounds are
    /// converted independently, so DST days come out 23 or 25 hours long.
    public static func dayRange(_ date: String, in zone: TimeZone = current) throws -> (start: Date, end: Date) {
        let parts = try parse(date, function: "dayRange")
        let calendar = calendar(in: zone)
        return (startOfDay(parts, calendar), startOfDay(addDays(1, to: parts), calendar))
    }

    /// How much of `[start, end)` falls inside a calendar date; never negative.
    public static func overlapWithDay(_ date: String, start: Date, end: Date, in zone: TimeZone = current) throws
        -> TimeInterval
    {
        let (dayStart, dayEnd) = try dayRange(date, in: zone)
        let clippedStart = max(start, dayStart)
        let clippedEnd = min(end, dayEnd)
        return clippedEnd > clippedStart ? clippedEnd.timeIntervalSince(clippedStart) : 0
    }

    /// Splits `[start, end)` at every midnight it crosses, oldest first.
    public static func splitByDay(start: Date, end: Date, in zone: TimeZone = current)
        -> [(date: String, duration: TimeInterval)]
    {
        guard end > start else { return [] }
        var parts: [(date: String, duration: TimeInterval)] = []
        var day = appDateString(at: start, in: zone)
        let last = appDateString(at: end, in: zone)
        while day <= last {
            if let overlap = try? overlapWithDay(day, start: start, end: end, in: zone), overlap > 0 {
                parts.append((date: day, duration: overlap))
            }
            guard let next = try? nextDateString(day) else { break }
            day = next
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

    private static func startOfDay(_ parts: DateParts, _ calendar: Calendar) -> Date {
        // From noon: a zone whose DST switch skips midnight (America/Santiago) still has a start.
        let noon = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12))!
        return calendar.startOfDay(for: noon)
    }

    private static func partsOf(_ instant: Date, in calendar: Calendar) -> DateParts {
        let c = calendar.dateComponents([.year, .month, .day], from: instant)
        return DateParts(year: c.year!, month: c.month!, day: c.day!)
    }

    private static func format(_ parts: DateParts) -> String {
        String(format: "%04d-%02d-%02d", parts.year, parts.month, parts.day)
    }
}
