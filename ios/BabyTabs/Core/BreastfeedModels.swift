import Foundation
import Observation

/// A running or paused breastfeed session. The minutes are closed segments only; the open one runs
/// from `currentSideStartedAt`, which is `nil` while paused.
nonisolated struct BreastSession: Decodable, Sendable, Equatable {
    var eventId: String
    var isActive: Bool
    var leftMinutes: Int
    var rightMinutes: Int
    var currentSide: BreastSide?
    var currentSideStartedAt: Date?
    var isPaused: Bool
}

nonisolated enum BreastfeedAction: Sendable, Equatable {
    case `switch`, pause
    /// On the given side; `nil` continues the last one.
    case resume(BreastSide?)
}

/// Live numbers on the running screen (PWA `log/feed/breastfeed/+page.svelte`): the banked minutes
/// plus the open segment, which only the clock moves.
nonisolated enum BreastfeedRules {
    struct Totals: Equatable {
        var left: Int
        var right: Int
        var total: Int { left + right }
    }

    /// Time on the open segment; 0 while paused.
    static func currentSideElapsed(_ session: BreastSession, now: Date) -> TimeInterval {
        guard let start = session.currentSideStartedAt else { return 0 }
        return max(0, now.timeIntervalSince(start))
    }

    /// Per side: the server's closed minutes, plus the open segment's rounded minutes on the current
    /// side (the page's `sideTotals`).
    static func totals(_ session: BreastSession, now: Date) -> Totals {
        let open = Int((currentSideElapsed(session, now: now) / 60).rounded())
        return Totals(
            left: session.leftMinutes + (session.currentSide == .left ? open : 0),
            right: session.rightMinutes + (session.currentSide == .right ? open : 0)
        )
    }

    /// The suggested side first; without a suggestion, Left (PWA `?? 'left'`).
    static func startOrder(suggested: BreastSide?) -> [BreastSide] {
        suggested == .right ? [.right, .left] : [.left, .right]
    }
}

extension BreastSession {
    /// Today's running breastfeed as the session the screen acts on; `nil` without an event id.
    init?(_ active: ActiveBreastfeed) {
        guard let eventId = active.eventId else { return nil }
        self.init(
            eventId: eventId, isActive: true, leftMinutes: active.leftMinutes, rightMinutes: active.rightMinutes,
            currentSide: active.currentSide, currentSideStartedAt: active.currentSideStartedAt,
            isPaused: active.isPaused
        )
    }
}

extension TodayStore {
    fileprivate var activeBreastSession: BreastSession? {
        guard case .loaded(let model) = content, let active = model.activeBreastfeed else { return nil }
        return BreastSession(active)
    }
}

/// The breastfeed start buttons on Feed (PWA `routes/log/feed/+page.svelte`).
@Observable
final class BreastStartModel {
    private(set) var suggested = BreastSide.left
    /// A failed recommendation shows no banner; Left still comes first.
    private(set) var showsSuggestion = false
    private(set) var starting: BreastSide?
    private(set) var error: FlowError?
    /// A session runs (just started here, or elsewhere): the screen opens it.
    private(set) var opensRunning = false
    /// The buttons wait for the recommendation, so their order doesn't flip under a finger.
    private(set) var loaded = false

    @ObservationIgnored private let store: TodayStore

    init(store: TodayStore) {
        self.store = store
    }

    var order: [BreastSide] { BreastfeedRules.startOrder(suggested: showsSuggestion ? suggested : nil) }

    /// Re-reads Today first: Feed opened while a session runs redirects to it.
    func load() async {
        defer { loaded = true }
        await store.refresh()
        if store.activeBreastSession != nil {
            opensRunning = true
            return
        }
        guard let baby = store.selectedBaby else { return }
        do throws(FlowError) {
            suggested = try await store.session.breastRecommendation(babyId: baby.id) ?? .left
            showsSuggestion = true
        } catch {
            showsSuggestion = false
        }
    }

    func start(_ side: BreastSide) async {
        guard starting == nil, !opensRunning, let baby = store.selectedBaby else { return }
        starting = side
        error = nil
        do throws(FlowError) {
            store.stashStartedBreastSession(try await store.session.startBreastfeed(babyId: baby.id, side: side))
            store.clearTileError()
            opensRunning = true
        } catch .breastfeedAlreadyRunning {
            // Started on another device meanwhile (D1): the running screen reads it from the server.
            opensRunning = true
        } catch {
            self.error = error
        }
        starting = nil
        if opensRunning { await store.refresh() }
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

    /// Re-reads Today (on open and back from the background): the session may have been paused or
    /// finished on another device. A saved confirmation stays.
    func reload() async {
        if case .saved = phase { return }
        await store.refresh()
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
