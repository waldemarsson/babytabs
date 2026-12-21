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
        let calendar = calendar(in: zone)
        var day = partsOf(start, in: calendar)
        // Most logged sessions sit inside one day: no midnight to find.
        if partsOf(end, in: calendar) == day { return [(date: format(day), duration: end.timeIntervalSince(start))] }
        var parts: [(date: String, duration: TimeInterval)] = []
        var dayStart = startOfDay(day, calendar)
        while dayStart < end {
            let next = addDays(1, to: day)
            let dayEnd = startOfDay(next, calendar)
            let overlap = min(end, dayEnd).timeIntervalSince(max(start, dayStart))
            if overlap > 0 { parts.append((date: format(day), duration: overlap)) }
            day = next
            dayStart = dayEnd
        }
        return parts
    }

    /// The parts of an exact `YYYY-MM-DD` date (ASCII digits only), or `nil` for anything else,
    /// including impossible Gregorian dates (`2026-02-30`, `1900-02-29`, year 0). Hand-written:
    /// a regex literal is rebuilt on every call (~34 µs), which day-splitting multiplies.
    public static func parseDateParts(_ date: String) -> DateParts? {
        let bytes = date.utf8
        guard bytes.count == 10 else { return nil }
        var year = 0
        var month = 0
        var day = 0
        for (i, byte) in bytes.enumerated() {
            if i == 4 || i == 7 {
                guard byte == UInt8(ascii: "-") else { return nil }
                continue
            }
            guard byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") else { return nil }
            let digit = Int(byte - UInt8(ascii: "0"))
            switch i {
            case 0..<4: year = year * 10 + digit
            case 5, 6: month = month * 10 + digit
            default: day = day * 10 + digit
            }
        }
        guard year >= 1, (1...12).contains(month), day >= 1, day <= daysInMonth(month, year: year) else { return nil }
        return DateParts(year: year, month: month, day: day)
    }

    /// UTC midnight of a `YYYY-MM-DD` date, or `nil` when `parseDateParts` rejects it.
    public static func utcMidnight(_ date: String) -> Date? {
        parseDateParts(date).flatMap { utc.date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day)) }
    }

    private static func parse(_ date: String, function: String) throws -> DateParts {
        guard let parts = parseDateParts(date) else { throw InvalidDate(function: function, input: date) }
        return parts
    }

    private static func daysInMonth(_ month: Int, year: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Pure Gregorian day arithmetic (days-from-civil and back), no `Calendar` round trip.
    private static func addDays(_ days: Int, to parts: DateParts) -> DateParts {
        let y = parts.month <= 2 ? parts.year - 1 : parts.year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * ((parts.month + 9) % 12) + 2) / 5 + parts.day - 1
        let z = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear + days
        let era2 = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era2 * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return DateParts(year: yoe + era2 * 400 + (month <= 2 ? 1 : 0), month: month, day: doy - (153 * mp + 2) / 5 + 1)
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
