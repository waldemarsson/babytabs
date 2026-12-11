import BabyTabsCore
import Foundation
import Observation

/// The running-sleep screen (PWA `routes/log/sleep/+page.svelte`).
@Observable
final class RunningSleepModel {
    enum Phase: Equatable {
        case loading
        case running(id: String, startedAt: Date)
        case saved(SavedSleep)
        /// No running sleep: back to Today.
        case gone
    }

    struct SavedSleep: Equatable {
        var minutes: Int
        var startedAt: Date
        var endedAt: Date
    }

    private(set) var phase = Phase.loading
    /// The start-time editor's value; `nil` while it is closed.
    var editingStart: Date?
    private(set) var pending = false
    private(set) var error: FlowError?

    @ObservationIgnored private let store: TodayStore
    @ObservationIgnored private let clock: @Sendable () -> Date

    init(store: TodayStore, clock: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        self.clock = clock
    }

    /// Re-reads Today: the sleep may have been stopped or changed on another device.
    /// The editor offers today and earlier. A later time today stays pickable so the future-start
    /// message can show, as the PWA's typed input allows.
    static func latestPickableStart(now: Date) -> Date {
        var stockholm = Calendar(identifier: .gregorian)
        stockholm.timeZone = TimeZone(identifier: AppTimeZone.id)!
        let tomorrow = stockholm.date(byAdding: .day, value: 1, to: stockholm.startOfDay(for: now))!
        return tomorrow.addingTimeInterval(-1)
    }

    func load() async {
        await store.refresh()
        if case .loaded(let model) = store.content, let id = model.runningSleepId,
            let start = model.runningSleepStartedAt
        {
            phase = .running(id: id, startedAt: start)
        } else {
            phase = .gone
        }
    }

    func openEditor() {
        guard case .running(_, let start) = phase else { return }
        error = nil
        editingStart = start
    }

    func cancelEditor() {
        error = nil
        editingStart = nil
    }

    /// The editor picks minutes, so the start is sent on the minute, like the PWA's
    /// `datetime-local`. A future start is caught here so its message is localized; the server
    /// checks it too.
    func saveStart() async {
        guard case .running(let id, _) = phase, let value = editingStart, !pending else { return }
        let start = Date(timeIntervalSince1970: (value.timeIntervalSince1970 / 60).rounded(.down) * 60)
        guard start <= clock() else {
            error = .startInFuture
            return
        }
        pending = true
        error = nil
        do throws(FlowError) {
            let updated = try await store.session.editSleepStart(eventId: id, startTime: start)
            phase = .running(id: id, startedAt: updated.startTime)
            editingStart = nil
            store.clearTileError()
            pending = false
            await store.refresh()
        } catch {
            self.error = error
            pending = false
        }
    }

    func stop() async {
        guard case .running(let id, _) = phase, !pending, editingStart == nil else { return }
        pending = true
        error = nil
        do throws(FlowError) {
            let stopped = try await store.session.stopSleep(eventId: id)
            store.clearTileError()
            if case .sleep(let minutes, _) = stopped.detail, let end = stopped.endTime {
                phase = .saved(SavedSleep(minutes: minutes, startedAt: stopped.startTime, endedAt: end))
            } else {
                phase = .gone
            }
        } catch {
            self.error = error
        }
        pending = false
        await store.refresh()
    }
}

/// A log screen's one save: pending, the error to show, and what was saved for the confirmation.
@Observable
final class SaveModel<Saved: Equatable> {
    private(set) var pending = false
    private(set) var error: FlowError?
    private(set) var saved: Saved?

    /// Writes for the baby Today shows, then refreshes Today behind the confirmation; a failed
    /// refresh keeps Today's last data and the save still counts.
    func save(_ store: TodayStore, _ write: (AppSession, UUID) async throws(FlowError) -> Saved) async {
        guard !pending, saved == nil, let baby = store.selectedBaby else { return }
        pending = true
        error = nil
        do throws(FlowError) {
            saved = try await write(store.session, baby.id)
            store.clearTileError()
        } catch {
            self.error = error
        }
        pending = false
        if saved != nil { await store.refresh() }
    }
}
