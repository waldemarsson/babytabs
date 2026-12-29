import Foundation

/// Partial-update payload matching `PATCH /api/v1/events/{id}` semantics.
/// `nil` means "leave unchanged"; `notes: ""` clears notes.
public struct EventEditPatch: Sendable, Equatable {
    public var startTime: Date? = nil
    public var endTime: Date? = nil
    public var notes: String? = nil
    public var pee: Bool? = nil
    public var poop: Bool? = nil
    public var diaperSize: DiaperSize? = nil
    public var amountMl: Int? = nil
    public var measuredOn: String? = nil
    public var grams: Int? = nil
    public var segments: [BreastSegment]? = nil
    /// A sleep's explicit night/nap call (SWF-71); stored in its `dataJSON`.
    public var sleepKind: SleepKind? = nil
    public var solidsSize: SolidsSize? = nil

    public init(
        startTime: Date? = nil, endTime: Date? = nil, notes: String? = nil, pee: Bool? = nil, poop: Bool? = nil,
        diaperSize: DiaperSize? = nil, amountMl: Int? = nil, measuredOn: String? = nil, grams: Int? = nil,
        segments: [BreastSegment]? = nil, sleepKind: SleepKind? = nil, solidsSize: SolidsSize? = nil
    ) {
        self.startTime = startTime
        self.endTime = endTime
        self.notes = notes
        self.pee = pee
        self.poop = poop
        self.diaperSize = diaperSize
        self.amountMl = amountMl
        self.measuredOn = measuredOn
        self.grams = grams
        self.segments = segments
        self.sleepKind = sleepKind
        self.solidsSize = solidsSize
    }
}

/// Partial update for editing an event. Every field is optional and a `nil` one leaves the stored
/// value unchanged; `notes: ""` clears the note.
public struct EventEdit: Encodable, Equatable, Sendable {
    public var startTime: Date?
    public var endTime: Date?
    public var notes: String?
    public var pee: Bool?
    public var poop: Bool?
    public var size: DiaperSize?
    public var amountMl: Int?
    /// Replaces a completed breastfeed's segments wholesale.
    public var segments: [BreastSegment]?
    /// Marks a sleep night or nap (SWF-71).
    public var sleepKind: SleepKind?
    public var solidsSize: SolidsSize?

    public var isEmpty: Bool { self == EventEdit() }

    public var patch: EventEditPatch {
        EventEditPatch(
            startTime: startTime,
            endTime: endTime,
            notes: notes,
            pee: pee,
            poop: poop,
            diaperSize: size,
            amountMl: amountMl,
            segments: segments,
            sleepKind: sleepKind,
            solidsSize: solidsSize
        )
    }

    public init(
        startTime: Date? = nil, endTime: Date? = nil, notes: String? = nil, pee: Bool? = nil, poop: Bool? = nil,
        size: DiaperSize? = nil, amountMl: Int? = nil, segments: [BreastSegment]? = nil, sleepKind: SleepKind? = nil,
        solidsSize: SolidsSize? = nil
    ) {
        self.startTime = startTime
        self.endTime = endTime
        self.notes = notes
        self.pee = pee
        self.poop = poop
        self.size = size
        self.amountMl = amountMl
        self.segments = segments
        self.sleepKind = sleepKind
        self.solidsSize = solidsSize
    }
}

// I6: editing and deleting a completed timeline entry (PWA `routes/log/{sleep,feed,diaper}/[eventId]`,
// `log/feed/breastfeed/[eventId]`).

/// An edit sheet's fields, prefilled from the event, and the PATCH that saving them sends: only
/// what changed (`docs/architecture.md` "PATCH partial-update semantics").
public struct EventDraft: Equatable, Identifiable, Sendable {
    public enum Fields: Equatable, Sendable {
        /// The bottle log screen's state: a preset, or the custom field's text while it is open.
        case bottle(preset: Int?, customOpen: Bool, customText: String)
        case diaper(DiaperOption)
        /// `nil`: the stored size is missing or unknown, and stays that way until one is picked.
        case solids(SolidsSize?)
        case sleep(start: Date, end: Date)
        case breastfeed([EditableSegment])
    }

    public let original: EventResponse
    private let initialFields: Fields
    public var fields: Fields
    /// When a bottle, diaper or solids feed happened; the other kinds keep their times in `fields`.
    public var time: Date
    public var note: String
    /// A sleep's night/nap call; starts as stored (`nil` = automatic).
    public var sleepKind: SleepKind?

    public var id: String { original.id }

    /// `nil` for what has no edit sheet: vitamin D (the backend rejects every field on it) and
    /// running sessions (they open their live screens).
    public init?(_ event: EventResponse) {
        switch event.detail {
        case .bottle(let amountMl):
            fields =
                BottleRules.presets.contains(amountMl)
                ? .bottle(preset: amountMl, customOpen: false, customText: "")
                : .bottle(preset: nil, customOpen: true, customText: String(amountMl))
        case .diaper(let type, let size):
            fields = .diaper(DiaperOption(type: type, size: type == .empty ? nil : size ?? .small))
        case .solids(let size):
            fields = .solids(size)
        case .sleep(_, isActive: false):
            guard let end = event.endTime else { return nil }
            fields = .sleep(start: event.startTime, end: end)
        case .breastfeed(_, _, _, isActive: false):
            fields = .breastfeed(BreastfeedSegments.toEditable(event.segments ?? []))
        case .sleep, .breastfeed, .vitaminD:
            return nil
        }
        original = event
        initialFields = fields
        time = event.startTime
        note = event.notes ?? ""
        sleepKind = event.sleepKind
    }

    /// The breastfeed rule the rows break; `nil` for the other kinds.
    public var segmentError: SegmentValidationError? {
        guard case .breastfeed(let rows) = fields else { return nil }
        return BreastfeedSegments.validate(rows)
    }

    /// What Save sends; `nil` while the fields can't be saved (no bottle amount, a segment error).
    public var edit: EventEdit? {
        var edit = EventEdit()
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // "" clears a note; that is the one field where empty means something.
        if note != (original.notes ?? "") { edit.notes = note }
        switch fields {
        case .bottle, .diaper, .solids:
            // Compared by the minute: the picker drops the seconds, which isn't a change.
            if Self.minute(time) != Self.minute(original.startTime) { edit.startTime = time }
        case .sleep, .breastfeed: break
        }
        switch (fields, initialFields) {
        case (.bottle(let preset, let customOpen, let customText), _):
            guard let amount = BottleRules.amount(preset: preset, customOpen: customOpen, customText: customText) else {
                return nil
            }
            if case .bottle(let originalAmount) = original.detail, amount != originalAmount { edit.amountMl = amount }
        case (.diaper(let option), .diaper(let initial)):
            // Pee, poop and size go together: a partial pair can't express a type change (A3).
            if option != initial {
                let request = DiaperRequest(option: option, notes: nil)
                edit.pee = request.pee
                edit.poop = request.poop
                edit.size = request.size
            }
        case (.solids(let size), .solids(let initial)):
            if size != initial { edit.solidsSize = size }
        case (.sleep(let start, let end), .sleep(let initialStart, let initialEnd)):
            if start != initialStart { edit.startTime = start }
            if end != initialEnd { edit.endTime = end }
            if sleepKind != original.sleepKind { edit.sleepKind = sleepKind }
        case (.breastfeed(let rows), .breastfeed(let initialRows)):
            guard BreastfeedSegments.validate(rows) == nil else { return nil }
            // The list is replaced wholesale, and only when it changed.
            if rows != initialRows { edit.segments = BreastfeedSegments.toRequest(rows) }
        default:
            return nil
        }
        return edit
    }

    /// Save is disabled until something changed (D5).
    public var canSave: Bool { edit.map { !$0.isEmpty } ?? false }

    /// A picked time is on the minute, like the PWA's `datetime-local`; untouched ones keep their
    /// seconds (D3), so an unchanged row stays unchanged.
    public static func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }
}
