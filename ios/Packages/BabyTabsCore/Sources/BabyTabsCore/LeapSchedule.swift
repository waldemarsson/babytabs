import Foundation

/// What a caregiver can record about a leap. Mirrors the backend's `LeapMark`.
public enum LeapMark: String, Codable, Sendable {
    case inProgress, completed
}

/// One caregiver mark against one leap.
public struct LeapMarkRecord: Decodable, Sendable, Equatable {
    public let leapNumber: Int
    public let mark: LeapMark
    public let markedAt: Date
    public let markedByName: String?

    public init(leapNumber: Int, mark: LeapMark, markedAt: Date, markedByName: String?) {
        self.leapNumber = leapNumber
        self.mark = mark
        self.markedAt = markedAt
        self.markedByName = markedByName
    }
}

/// Where a leap stands for a given baby on a given day. The three derived values come from the
/// baby's age; the two marks are what a caregiver said, and always win.
public enum LeapStatus: Equatable, Sendable {
    case upcoming, ongoing, past, inProgress, completed
}

/// One leap's fixed position in the catalogue, in whole days from the leap origin.
public struct LeapWindow: Equatable, Sendable {
    public let number: Int
    public let startDay: Int
    /// Inclusive; nil for the two leaps the source leaves open-ended.
    public let endDay: Int?

    public init(number: Int, startDay: Int, endDay: Int?) {
        self.number = number
        self.startDay = startDay
        self.endDay = endDay
    }
}

/// One leap resolved against a particular baby on a particular day.
public struct LeapState: Equatable, Sendable {
    public let number: Int
    public let status: LeapStatus
    /// `YYYY-MM-DD` the window opens.
    public let startsOn: String
    /// `YYYY-MM-DD` the window closes, or nil when the leap has no defined end.
    public let endsOn: String?
    /// Negative once the window has opened.
    public let daysUntilStart: Int

    public init(number: Int, status: LeapStatus, startsOn: String, endsOn: String?, daysUntilStart: Int) {
        self.number = number
        self.status = status
        self.startsOn = startsOn
        self.endsOn = endsOn
        self.daysUntilStart = daysUntilStart
    }
}

/// Port of `frontend/src/lib/leap-schedule.ts`: the leap catalogue and the rules for where a baby is
/// in it. Pure: `YYYY-MM-DD` dates in and out, copy lives in the String Catalog
/// (`leaps.catalogue.leapN.*`), so this only deals in numbers.
public enum LeapSchedule {
    /// How far ahead of a window opening the Today card appears: two weeks, so a hard week reads
    /// as a warning before it starts rather than an explanation after.
    public static let upcomingLookaheadDays = 14

    /// The leap numbers a mark or a backup may name.
    public static let minLeapNumber = 1
    public static let maxLeapNumber = 10

    /// Whole days from the leap origin. A product decision (see the TS source and
    /// `.trailmix/trail/development-leaps/spec.md`): port changes, never tweak. Leaps 9 and 10 have
    /// no stated duration; 9 runs until 10 opens, and 10 closes only by a caregiver's mark.
    public static let windows: [LeapWindow] = [
        LeapWindow(number: 1, startDay: 28, endDay: 32),
        LeapWindow(number: 2, startDay: 56, endDay: 65),
        LeapWindow(number: 3, startDay: 77, endDay: 81),
        LeapWindow(number: 4, startDay: 126, endDay: 151),
        LeapWindow(number: 5, startDay: 182, endDay: 203),
        LeapWindow(number: 6, startDay: 252, endDay: 284),
        LeapWindow(number: 7, startDay: 322, endDay: 357),
        LeapWindow(number: 8, startDay: 385, endDay: 417),
        LeapWindow(number: 9, startDay: 448, endDay: nil),
        LeapWindow(number: 10, startDay: 525, endDay: nil),
    ]

    /// The due date when there is one (the framework counts from it), otherwise the birth date.
    public static func origin(birthDate: String, dueDate: String?) -> String {
        dueDate ?? birthDate
    }

    /// Whole days from `from` to `to`; nil when either is not a `YYYY-MM-DD` date. Both are
    /// already Stockholm calendar dates, so the arithmetic runs in UTC and no DST hour can shift it.
    public static func daysBetween(_ from: String, _ to: String) -> Int? {
        guard let start = utcDate(from), let end = utcDate(to) else { return nil }
        return utc.dateComponents([.day], from: start, to: end).day
    }

    /// The `YYYY-MM-DD` that is `days` after `date`; nil when `date` is not a `YYYY-MM-DD` date.
    public static func addDays(_ date: String, _ days: Int) -> String? {
        guard let start = utcDate(date), let end = utc.date(byAdding: .day, value: days, to: start) else { return nil }
        let c = utc.dateComponents([.year, .month, .day], from: end)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The whole catalogue for one baby on one Stockholm day (`today` from `AppTimeZone`). `marks`
    /// holds only the leaps a caregiver has an opinion about; a mark is the status. Empty when a
    /// date does not parse.
    public static func buildStates(origin: String, marks: [Int: LeapMark], today: String) -> [LeapState] {
        guard let ageDays = daysBetween(origin, today) else { return [] }
        return windows.enumerated().compactMap { index, window in
            // An open-ended leap gives way to the next; leap 10 has none, so it stays ongoing.
            let next = windows.indices.contains(index + 1) ? windows[index + 1].startDay : nil
            let effectiveEnd = window.endDay ?? next
            let derived: LeapStatus =
                if let effectiveEnd, ageDays > effectiveEnd {
                    .past
                } else if ageDays >= window.startDay {
                    .ongoing
                } else {
                    .upcoming
                }
            guard let startsOn = addDays(origin, window.startDay) else { return nil }
            let status: LeapStatus =
                switch marks[window.number] {
                case .inProgress: .inProgress
                case .completed: .completed
                case nil: derived
                }
            return LeapState(
                number: window.number,
                status: status,
                startsOn: startsOn,
                endsOn: window.endDay.flatMap { addDays(origin, $0) },
                daysUntilStart: window.startDay - ageDays
            )
        }
    }

    /// The single leap the Today card shows. Ongoing (or marked in progress) beats upcoming within
    /// the lookahead, and the lower number breaks a tie (days 63–65: leap 2 ongoing, 3 upcoming).
    /// `completed` and `past` never surface.
    public static func cardLeap(_ states: [LeapState], lookaheadDays: Int = upcomingLookaheadDays) -> LeapState? {
        states.first { $0.status == .ongoing || $0.status == .inProgress }
            ?? states.first { $0.status == .upcoming && $0.daysUntilStart <= lookaheadDays }
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static func utcDate(_ date: String) -> Date? {
        guard let m = date.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})/),
            let year = Int(m.1), let month = Int(m.2), let day = Int(m.3)
        else { return nil }
        return utc.date(from: DateComponents(year: year, month: month, day: day))
    }
}
