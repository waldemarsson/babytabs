import Foundation

/// Which unit an entry is labelled in.
public enum NoteUnit: Equatable, Sendable {
    case week, month
}

/// One entry's fixed position in the catalogue.
public struct DevelopmentNote: Equatable, Sendable {
    /// String Catalog key under `development.notes` — `week9`, `month18`.
    public let key: String
    public let unit: NoteUnit
    /// The number shown beside the unit: week 9, month 18.
    public let value: Int
    /// First day the entry is current, in whole days from the leap origin.
    public let fromDay: Int

    public init(key: String, unit: NoteUnit, value: Int, fromDay: Int) {
        self.key = key
        self.unit = unit
        self.value = value
        self.fromDay = fromDay
    }
}

public enum NoteStatus: Equatable, Sendable {
    case past, current, upcoming
}

public struct NoteState: Equatable, Sendable {
    public let note: DevelopmentNote
    public let status: NoteStatus
    /// `YYYY-MM-DD` the entry becomes current.
    public let startsOn: String

    public init(note: DevelopmentNote, status: NoteStatus, startsOn: String) {
        self.note = note
        self.status = status
        self.startsOn = startsOn
    }
}

/// Port of `frontend/src/lib/development-notes.ts`: the week-by-week catalogue and the rule for
/// which entry a baby is in. Pure, integer days from the same origin as `LeapSchedule`; copy lives in
/// the String Catalog (`development.notes.<key>.{name,body}`).
public enum DevelopmentNotes {
    /// How long month 24, which has no successor, stays current before the catalogue retires.
    public static let lastNoteDurationDays = 30

    /// The one-line budget for an entry name on the Today card, in UTF-16 units like the PWA.
    public static let maxNoteNameLength = 24

    /// Mean days per month; only places the monthly anchors.
    private static let daysPerMonth = 30.44

    /// 52 anchors: weekly through week 26, fortnightly to week 50, monthly (on the mean month) to
    /// month 24. Labels come from `unit`/`value`, never from the baby's calendar age.
    public static let all: [DevelopmentNote] =
        Array(stride(from: 0, through: 26, by: 1)).map(week)
        + Array(stride(from: 28, through: 50, by: 2)).map(week)
        + Array(stride(from: 12, through: 24, by: 1)).map(month)

    private static func week(_ value: Int) -> DevelopmentNote {
        DevelopmentNote(key: "week\(value)", unit: .week, value: value, fromDay: value * 7)
    }

    private static func month(_ value: Int) -> DevelopmentNote {
        DevelopmentNote(
            key: "month\(value)", unit: .month, value: value, fromDay: Int((Double(value) * daysPerMonth).rounded()))
    }

    /// Day from which no entry is current: the last anchor plus its month.
    private static let catalogueEndDay = (all.map(\.fromDay).max() ?? 0) + lastNoteDurationDays

    /// The index current at `ageDays`: -1 before the origin, `all.count` once the catalogue retired.
    private static func currentIndex(_ ageDays: Int) -> Int {
        if ageDays < 0 { return -1 }
        if ageDays >= catalogueEndDay { return all.count }
        return (all.lastIndex { ageDays >= $0.fromDay }) ?? 0
    }

    /// The whole catalogue for one baby on one Stockholm day. Empty when a date does not parse.
    public static func buildStates(origin: String, today: String) -> [NoteState] {
        guard let ageDays = LeapSchedule.daysBetween(origin, today) else { return [] }
        let current = currentIndex(ageDays)
        return all.enumerated().compactMap { index, note in
            guard let startsOn = LeapSchedule.addDays(origin, note.fromDay) else { return nil }
            let status: NoteStatus = index == current ? .current : index < current ? .past : .upcoming
            return NoteState(note: note, status: status, startsOn: startsOn)
        }
    }

    /// The entry a leap starts in: its label is the leap's week, or its month once the entries are monthly.
    public static func atStart(ofLeap number: Int) -> DevelopmentNote? {
        guard let window = LeapSchedule.windows.first(where: { $0.number == number }) else { return nil }
        return all.last { $0.fromDay <= window.startDay }
    }

    /// The single entry Today shows, or nil before the first anchor and after the last.
    public static func current(_ states: [NoteState]) -> NoteState? {
        states.first { $0.status == .current }
    }
}
