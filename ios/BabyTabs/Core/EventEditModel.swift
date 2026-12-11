import BabyTabsCore
import Foundation
import Observation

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
