import Foundation

/// One row of the Development screen's merged timeline: notes and leaps interleave by date because
/// they describe the same stretch of the same baby's life.
public enum DevelopmentRow: Equatable, Sendable {
    case note(NoteState)
    case leap(LeapState)

    /// `YYYY-MM-DD` the row starts on; the sort key.
    public var on: String {
        switch self {
        case .note(let state): state.startsOn
        case .leap(let state): state.startsOn
        }
    }

    public var id: String {
        switch self {
        case .note(let state): state.note.key
        case .leap(let state): "leap\(state.number)"
        }
    }
}

/// The Development screen's sections (PWA `routes/development/+page.svelte`), from the two
/// catalogues already resolved for one baby on one day.
public struct DevelopmentOverview: Equatable, Sendable {
    /// How many rows Coming up shows before "Show all".
    public static let nearestCount = 4

    /// The note current today: Now's full card.
    public let current: NoteState?
    /// Ongoing or marked in progress: Now's leap cards.
    public let running: [LeapState]
    /// Upcoming notes and leaps, soonest first.
    public let upcoming: [DevelopmentRow]
    /// Past notes and past or completed leaps, most recent first.
    public let past: [DevelopmentRow]
    /// Past the last note with nothing current, coming or running. A running leap 10 (which never
    /// ends by age) suppresses it, so the block never sits above a populated Now.
    public let allDone: Bool

    public init(notes: [NoteState], leaps: [LeapState]) {
        current = notes.first { $0.status == .current }
        running = leaps.filter { $0.status == .ongoing || $0.status == .inProgress }
        let upcomingRows =
            notes.filter { $0.status == .upcoming }.map(DevelopmentRow.note)
            + leaps.filter { $0.status == .upcoming }.map(DevelopmentRow.leap)
        let pastRows =
            notes.filter { $0.status == .past }.map(DevelopmentRow.note)
            + leaps.filter { $0.status == .past || $0.status == .completed }.map(DevelopmentRow.leap)
        upcoming = Self.stableSorted(upcomingRows) { $0.on < $1.on }
        past = Self.stableSorted(pastRows) { $0.on > $1.on }
        allDone = !notes.isEmpty && current == nil && upcomingRows.isEmpty && running.isEmpty
    }

    /// Coming up as shown: the nearest rows, or all of them after "Show all".
    public func comingUp(showsAll: Bool) -> [DevelopmentRow] {
        showsAll ? upcoming : Array(upcoming.prefix(Self.nearestCount))
    }

    /// Like the PWA's `Array.sort` (stable): on a shared date the note stays before the leap.
    private static func stableSorted(_ rows: [DevelopmentRow], by before: (DevelopmentRow, DevelopmentRow) -> Bool)
        -> [DevelopmentRow]
    {
        rows.enumerated()
            .sorted { before($0.element, $1.element) || (!before($1.element, $0.element) && $0.offset < $1.offset) }
            .map(\.element)
    }
}

/// Today's one-line development card (PWA `DevelopmentCard.svelte`): the current note and the leap
/// `cardLeap` picks. Nil when tracking is off or there is neither.
public struct DevelopmentCardContent: Equatable, Sendable {
    public let note: NoteState?
    public let leap: LeapState?
    /// Every leap under way, also one `leap` doesn't show.
    public let runningLeaps: Set<Int>

    public init?(birthDate: String, dueDate: String?, marks: [Int: LeapMark], today: String, trackDevelopment: Bool) {
        guard trackDevelopment else { return nil }
        let origin = LeapSchedule.origin(birthDate: birthDate, dueDate: dueDate)
        note = DevelopmentNotes.current(DevelopmentNotes.buildStates(origin: origin, today: today))
        let leaps = LeapSchedule.buildStates(origin: origin, marks: marks, today: today)
        leap = LeapSchedule.cardLeap(leaps)
        runningLeaps = Set(leaps.filter { $0.status == .ongoing || $0.status == .inProgress }.map(\.number))
        if note == nil, leap == nil { return nil }
    }
}

/// What was on Today's development line when it was dismissed (SWF-189). It stays hidden while the same
/// note is current, unless a leap gets under way that wasn't yet.
public struct DevelopmentDismissal: Equatable, Sendable {
    /// Nil after the last note, when only a leap was showing.
    public let noteKey: String?
    /// Compared instead of the leap on the line, so one that ends or is marked done brings nothing back.
    public let leaps: Set<Int>

    public init(noteKey: String?, leaps: Set<Int>) {
        self.noteKey = noteKey
        self.leaps = leaps
    }

    /// Dismissing `card`. Leaps already dismissed during the same note stay so: each returns only once.
    public init(_ card: DevelopmentCardContent, after previous: DevelopmentDismissal?) {
        let key = card.note?.note.key
        let earlier = previous?.noteKey == key ? previous?.leaps ?? [] : []
        self.init(noteKey: key, leaps: card.runningLeaps.union(earlier))
    }

    public func hides(_ card: DevelopmentCardContent) -> Bool {
        card.note?.note.key == noteKey && card.runningLeaps.isSubset(of: leaps)
    }
}

/// The Sleep plan's calm note about a developmental leap (SWF-71): the leap Today's development card
/// shows, when it is under way or starts within the lookahead. `nil` with tracking off (no card).
public enum SleepPlanLeapNote: Equatable, Sendable {
    case underWay(leap: Int)
    case startsIn(leap: Int, days: Int)

    public init?(_ card: DevelopmentCardContent?) {
        guard let leap = card?.leap else { return nil }
        switch leap.status {
        case .ongoing, .inProgress: self = .underWay(leap: leap.number)
        case .upcoming: self = .startsIn(leap: leap.number, days: leap.daysUntilStart)
        case .past, .completed: return nil
        }
    }
}
