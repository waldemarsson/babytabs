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
        var kind: SleepKind? = nil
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
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = AppTimeZone.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        return tomorrow.addingTimeInterval(-1)
    }

    func load() async {
        await store.refresh()
        if case .loaded(let model) = store.content, let id = model.runningSleepId,
            let start = model.runningSleepStartedAt
        {
            phase = .running(id: id, startedAt: start)
            savedNote = store.event(id: id)?.notes ?? ""
            note = savedNote
            kind = store.event(id: id)?.sleepKind
        } else {
            phase = .gone
        }
    }

    /// The parent's night/nap call on the running sleep; `nil` = automatic (SWF-71).
    private(set) var kind: SleepKind?

    /// The Night sleep switch: the effective call, as Today's line shows it.
    func isNight(now: Date) -> Bool {
        guard case .running(_, let start) = phase else { return false }
        let predicted = store.sleepPrediction?.state
        return NightSleepRule.effectiveKind(
            start: start, end: max(start, now), kind: kind, predicted: predicted, window: store.nightWindow) == .night
    }

    /// Flipping the switch saves an explicit call at once (D1); Today's prediction and totals follow.
    func setNight(_ isNight: Bool) async {
        guard case .running(let id, _) = phase, !pending else { return }
        pending = true
        error = nil
        do throws(FlowError) {
            let updated = try await store.session.editEvent(eventId: id, EventEdit(sleepKind: isNight ? .night : .nap))
            kind = updated.sleepKind
        } catch {
            self.error = error
        }
        pending = false
        await store.refresh()
    }

    /// The running sleep's note, editable while it runs; saved on submit and before Stop.
    var note = ""
    @ObservationIgnored private var savedNote = ""

    /// A backdate chip: moves the current start back from where it is now and saves at once (spec
    /// D4). Ignored while a save is pending or the wheel editor is open.
    func backdate(minutes: Int) async {
        guard case .running(let id, let start) = phase, !pending, editingStart == nil else { return }
        await writeStart(id: id, start.addingTimeInterval(-Double(minutes) * 60))
    }

    /// Writes a changed note; empty or whitespace clears it.
    func saveNote() async {
        guard case .running(let id, _) = phase, !pending else { return }
        await writeNote(id: id)
    }

    private func writeNote(id: String) async {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != savedNote else { return }
        pending = true
        error = nil
        do throws(FlowError) {
            _ = try await store.session.editSleepNote(eventId: id, notes: trimmed)
            savedNote = trimmed
        } catch {
            self.error = error
        }
        pending = false
    }

    private func writeStart(id: String, _ start: Date) async {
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
        await writeStart(id: id, start)
    }

    func stop() async {
        guard case .running(let id, _) = phase, !pending, editingStart == nil else { return }
        error = nil
        await writeNote(id: id)
        guard error == nil else { return }
        pending = true
        error = nil
        do throws(FlowError) {
            let stopped = try await store.session.stopSleep(eventId: id)
            store.clearTileError()
            if case .sleep(let minutes, _) = stopped.detail, let end = stopped.endTime {
                phase = .saved(
                    SavedSleep(minutes: minutes, startedAt: stopped.startTime, endedAt: end, kind: stopped.sleepKind))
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

/// The Log past sleep sheet (SWF-68): a sleep that already ended, in one save.
@Observable
final class PastSleepModel {
    var fellAsleep: Date
    var wokeUp: Date
    var note = ""
    /// The Night sleep switch once flipped; `nil` = automatic.
    var kind: SleepKind?
    private(set) var pending = false
    private(set) var error: FlowError?
    private(set) var saved: RunningSleepModel.SavedSleep?

    @ObservationIgnored private let store: TodayStore

    /// Defaults to the last 30 minutes, on the minute: a nap logged just after it ended.
    init(store: TodayStore, clock: @Sendable () -> Date = Date.init) {
        self.store = store
        let now = Self.onTheMinute(clock())
        wokeUp = now
        fellAsleep = now.addingTimeInterval(-30 * 60)
    }

    static func onTheMinute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    /// Saves for the baby Today shows; the store's rules (order, future, birth date, 24 h, overlap)
    /// come back as the error to show.
    func save() async {
        guard !pending, saved == nil, let baby = store.selectedBaby else { return }
        pending = true
        error = nil
        do throws(FlowError) {
            let event = try await store.session.logCompletedSleep(
                babyId: baby.id, startTime: Self.onTheMinute(fellAsleep), endTime: Self.onTheMinute(wokeUp),
                notes: note, kind: kind)
            store.clearTileError()
            if case .sleep(let minutes, _) = event.detail, let end = event.endTime {
                saved = RunningSleepModel.SavedSleep(
                    minutes: minutes, startedAt: event.startTime, endedAt: end, kind: event.sleepKind)
            }
        } catch {
            self.error = error
        }
        pending = false
        if saved != nil { await store.refresh() }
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
