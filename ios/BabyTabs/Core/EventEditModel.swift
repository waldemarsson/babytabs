import Foundation
import Observation

/// Partial update for editing an event. Every field is optional and a `nil` one leaves the stored
/// value unchanged; `notes: ""` clears the note.
nonisolated struct EventEdit: Encodable, Equatable, Sendable {
    var startTime: Date?
    var endTime: Date?
    var notes: String?
    var pee: Bool?
    var poop: Bool?
    var size: DiaperSize?
    var amountMl: Int?
    /// Replaces a completed breastfeed's segments wholesale.
    var segments: [BreastSegment]?

    var isEmpty: Bool { self == EventEdit() }

    var patch: EventEditPatch {
        EventEditPatch(
            startTime: startTime,
            endTime: endTime,
            notes: notes,
            pee: pee,
            poop: poop,
            diaperSize: size,
            amountMl: amountMl,
            segments: segments
        )
    }
}

// I6: editing and deleting a completed timeline entry (PWA `routes/log/{sleep,feed,diaper}/[eventId]`,
// `log/feed/breastfeed/[eventId]`).

/// An edit sheet's fields, prefilled from the event, and the PATCH that saving them sends: only
/// what changed (`docs/architecture.md` "PATCH partial-update semantics").
nonisolated struct EventDraft: Equatable, Sendable {
    enum Fields: Equatable, Sendable {
        /// The bottle log screen's state: a preset, or the custom field's text while it is open.
        case bottle(preset: Int?, customOpen: Bool, customText: String)
        case diaper(DiaperOption)
        case sleep(start: Date, end: Date)
        case breastfeed([EditableSegment])
    }

    let original: EventResponse
    private let initialFields: Fields
    var fields: Fields
    var note: String

    /// `nil` for what has no edit sheet: vitamin D (the backend rejects every field on it) and
    /// running sessions (they open their live screens).
    init?(_ event: EventResponse) {
        switch event.detail {
        case .bottle(let amountMl):
            fields =
                BottleRules.presets.contains(amountMl)
                ? .bottle(preset: amountMl, customOpen: false, customText: "")
                : .bottle(preset: nil, customOpen: true, customText: String(amountMl))
        case .diaper(let type, let size):
            fields = .diaper(DiaperOption(type: type, size: type == .empty ? nil : size ?? .small))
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
        note = event.notes ?? ""
    }

    /// The breastfeed rule the rows break; `nil` for the other kinds.
    var segmentError: SegmentValidationError? {
        guard case .breastfeed(let rows) = fields else { return nil }
        return BreastfeedSegments.validate(rows)
    }

    /// What Save sends; `nil` while the fields can't be saved (no bottle amount, a segment error).
    var edit: EventEdit? {
        var edit = EventEdit()
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // "" clears a note; that is the one field where empty means something.
        if note != (original.notes ?? "") { edit.notes = note }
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
        case (.sleep(let start, let end), .sleep(let initialStart, let initialEnd)):
            if start != initialStart { edit.startTime = start }
            if end != initialEnd { edit.endTime = end }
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
    var canSave: Bool { edit.map { !$0.isEmpty } ?? false }

    /// A picked time is on the minute, like the PWA's `datetime-local`; untouched ones keep their
    /// seconds (D3), so an unchanged row stays unchanged.
    static func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }
}

/// An edit sheet's save and delete. Either ends by refreshing Today and closing the sheet; a failure
/// keeps the sheet and its edits.
@Observable
final class EventEditModel {
    enum Action: Equatable { case save, delete }

    var draft: EventDraft
    private(set) var pending: Action?
    private(set) var error: FlowError?
    /// The sheet closes when this turns true.
    private(set) var finished = false

    @ObservationIgnored private let store: TodayStore

    init(store: TodayStore, draft: EventDraft) {
        self.store = store
        self.draft = draft
    }

    var canSave: Bool { pending == nil && draft.canSave }

    func save() async {
        guard pending == nil, let edit = draft.edit, !edit.isEmpty else { return }
        await run(.save) { session throws(FlowError) in
            _ = try await session.editEvent(eventId: self.draft.original.id, edit)
        }
    }

    func delete() async {
        guard pending == nil else { return }
        await run(.delete) { session throws(FlowError) in
            try await session.deleteEvent(eventId: self.draft.original.id)
        }
    }

    private func run(_ action: Action, _ write: (AppSession) async throws(FlowError) -> Void) async {
        pending = action
        error = nil
        do throws(FlowError) {
            try await write(store.session)
        } catch .eventGone {
            // Deleted on another device: there is nothing left to edit.
        } catch {
            self.error = error
            pending = nil
            return
        }
        store.clearTileError()
        await store.refresh()
        pending = nil
        finished = true
    }
}
