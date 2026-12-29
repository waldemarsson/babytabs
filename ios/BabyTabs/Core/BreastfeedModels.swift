import BabyTabsCore
import Foundation
import Observation

extension TodayStore {
    fileprivate var activeBreastSession: BreastSession? {
        guard case .loaded(let model) = content, let active = model.activeBreastfeed else { return nil }
        return BreastSession(active)
    }
}

/// The Feed sheet before a breastfeed runs: the two start buttons, the bottle and solids. One thing is started or
/// saved at a time.
@Observable
final class LogFeedModel {
    /// What one tap logs.
    enum Entry: Equatable {
        case bottle(Int)
        case solids(SolidsSize)
    }

    /// Typed in the sheet; goes with whatever is logged or started from it.
    var note = ""
    /// `nil` without an earlier feed, or when it couldn't be read; Left then comes first.
    private(set) var suggestion: BreastSuggestion?
    private(set) var starting: BreastSide?
    private(set) var startError: FlowError?
    /// A session runs (just started here, or elsewhere): the screen opens it.
    private(set) var opensRunning = false
    /// The start buttons wait for the suggestion, so their order doesn't flip under a finger.
    private(set) var loaded = false
    private(set) var saving: Entry?

    @ObservationIgnored private let store: TodayStore
    private let entry = SaveModel<Entry>()

    init(store: TodayStore) {
        self.store = store
    }

    var order: [BreastSide] { BreastfeedRules.startOrder(suggested: suggestion?.side) }
    var saved: Entry? { entry.saved }
    var error: FlowError? { startError ?? entry.error }
    private var hasEntry: Bool { saving != nil || saved != nil }
    /// Every other button is off meanwhile.
    var isBusy: Bool { starting != nil || opensRunning || hasEntry }

    /// Re-reads Today first: Feed opened while a session runs switches to it, unless a bottle or solids
    /// are being saved or were just saved.
    func load() async {
        defer { loaded = true }
        await store.refresh()
        if store.activeBreastSession != nil {
            if !hasEntry { opensRunning = true }
            return
        }
        guard let baby = store.selectedBaby else { return }
        suggestion = try? await store.session.breastRecommendation(babyId: baby.id)
    }

    func start(_ side: BreastSide) async {
        guard !isBusy, let baby = store.selectedBaby else { return }
        starting = side
        startError = nil
        do throws(FlowError) {
            store.stashStartedBreastSession(
                try await store.session.startBreastfeed(
                    babyId: baby.id, side: side, notes: NoteRules.trimmed(note)))
            store.clearTileError()
            opensRunning = true
        } catch .breastfeedAlreadyRunning {
            // Started on another device meanwhile (D1): the running screen reads it from the server.
            opensRunning = true
        } catch {
            startError = error
        }
        starting = nil
        if opensRunning { await store.refresh() }
    }

    /// `time` is when it was given; `nil` = now.
    func log(_ new: Entry, at time: Date?) async {
        guard !isBusy else { return }
        saving = new
        startError = nil
        let notes = NoteRules.trimmed(note)
        await entry.save(store) { session, baby throws(FlowError) in
            switch new {
            case .bottle(let amount):
                _ = try await session.logBottle(babyId: baby, amountMl: amount, at: time, notes: notes)
            case .solids(let size):
                _ = try await session.logSolids(babyId: baby, size: size, at: time, notes: notes)
            }
            return new
        }
        saving = nil
    }
}

/// The running-breastfeed screen. It shows the server's session as last returned and never banks
/// minutes itself.
@Observable
final class BreastfeedModel {
    enum Phase: Equatable {
        case loading
        case running(BreastSession)
        case saved(SavedBreastfeed)
        /// No running session: back to Today.
        case gone
    }

    struct SavedBreastfeed: Equatable {
        var durationMinutes: Int
        var leftMinutes: Int
        var rightMinutes: Int
    }

    enum Action: Equatable {
        case session(BreastfeedAction)
        case finish
    }

    private(set) var phase = Phase.loading
    /// The action in flight; every button is disabled while there is one.
    private(set) var pending: Action?
    private(set) var error: FlowError?

    @ObservationIgnored private let store: TodayStore

    init(store: TodayStore) {
        self.store = store
    }

    /// A session just started on Feed arrives with the hand-off; otherwise Today is read.
    func load() async {
        if let started = store.takeStartedBreastSession() {
            phase = .running(started)
        } else {
            await reload()
        }
    }

    /// Re-reads Today (on open, back from the background and after a sync): the session may have been
    /// switched, paused or finished on another device. A saved confirmation stays.
    func reload() async {
        await store.refresh()
        if case .saved = phase { return }
        phase = store.activeBreastSession.map(Phase.running) ?? .gone
    }

    func perform(_ action: BreastfeedAction) async {
        guard case .running(let session) = phase, pending == nil else { return }
        pending = .session(action)
        error = nil
        do throws(FlowError) {
            phase = .running(try await store.session.breastfeedAction(action, eventId: session.eventId))
            store.clearTileError()
            await store.refresh()
        } catch .breastfeedChanged {
            await reload()
            if case .running = phase { error = .breastfeedChanged }
        } catch .breastfeedGone {
            await store.refresh()
            phase = .gone
        } catch {
            self.error = error
        }
        pending = nil
    }

    func finish() async {
        guard case .running(let session) = phase, pending == nil else { return }
        pending = .finish
        error = nil
        do throws(FlowError) {
            let finished = try await store.session.finishBreastfeed(eventId: session.eventId)
            if case .breastfeed(let minutes, let left, let right, _) = finished.detail {
                phase = .saved(SavedBreastfeed(durationMinutes: minutes, leftMinutes: left, rightMinutes: right))
            } else {
                phase = .gone
            }
            store.clearTileError()
            await store.refresh()
        } catch .breastfeedGone {
            await store.refresh()
            phase = .gone
        } catch {
            self.error = error
        }
        pending = nil
    }
}
