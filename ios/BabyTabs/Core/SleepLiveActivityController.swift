import ActivityKit
import BabyTabsCore
import Foundation
import OSLog

/// One of this app's sleep Live Activities on the Lock Screen.
struct SleepLiveActivitySnapshot: Equatable {
    let id: String
    let eventId: UUID
    let state: SleepActivityAttributes.ContentState
    /// iOS ends one after 8 hours and shows it, with a working Stop button, for up to 4 more.
    var isExpired = false
}

/// The parts of ActivityKit the controller uses, so tests and smoke UI tests can replace it.
protocol SleepLiveActivityClient: AnyObject {
    var areActivitiesEnabled: Bool { get }
    /// Every one the Lock Screen can show, expired ones included.
    func visibleActivities() -> [SleepLiveActivitySnapshot]
    func request(attributes: SleepActivityAttributes, state: SleepActivityAttributes.ContentState) throws
    func update(activityId: String, state: SleepActivityAttributes.ContentState) async
    /// Ends with `.immediate` dismissal (D3): a stopped sleep never lingers on the Lock Screen.
    func end(activityId: String) async
}

/// `nonisolated`: an `Activity` isn't `Sendable`, so it never leaves the client's own calls.
nonisolated final class ActivityKitSleepClient: SleepLiveActivityClient {
    var areActivitiesEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func visibleActivities() -> [SleepLiveActivitySnapshot] {
        Activity<SleepActivityAttributes>.activities
            .filter { $0.activityState != .dismissed }
            .compactMap { activity in
                UUID(uuidString: activity.attributes.eventId).map {
                    SleepLiveActivitySnapshot(
                        id: activity.id, eventId: $0, state: activity.content.state,
                        isExpired: activity.activityState == .ended)
                }
            }
    }

    func request(attributes: SleepActivityAttributes, state: SleepActivityAttributes.ContentState) throws {
        _ = try Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: nil))
    }

    func update(activityId: String, state: SleepActivityAttributes.ContentState) async {
        await Self.activity(activityId)?.update(ActivityContent(state: state, staleDate: nil))
    }

    func end(activityId: String) async {
        await Self.activity(activityId)?.end(nil, dismissalPolicy: .immediate)
    }

    private static func activity(_ id: String) -> Activity<SleepActivityAttributes>? {
        Activity<SleepActivityAttributes>.activities.first { $0.id == id }
    }
}

/// No Live Activities: unit tests and smoke UI tests (`-babytabs-disable-live-activity`).
final class NoOpSleepLiveActivityClient: SleepLiveActivityClient {
    var areActivitiesEnabled: Bool { false }
    func visibleActivities() -> [SleepLiveActivitySnapshot] { [] }
    func request(attributes: SleepActivityAttributes, state: SleepActivityAttributes.ContentState) throws {}
    func update(activityId: String, state: SleepActivityAttributes.ContentState) async {}
    func end(activityId: String) async {}
}

/// Keeps one Live Activity per running sleep in the active household, showing what Today shows
/// (SWF-73), after every local write, synced change, activation and settings change.
final class SleepLiveActivityController {
    static let log = Logger(subsystem: "com.narvallabs.babytabs", category: "LiveActivity")

    let client: any SleepLiveActivityClient
    private let store: LocalStore
    private let profile: LocalProfileStore
    private var refreshTask: Task<Void, Never>?
    private var refreshAgain = false

    init(client: any SleepLiveActivityClient, store: LocalStore, profile: LocalProfileStore) {
        self.client = client
        self.store = store
        self.profile = profile
    }

    /// Coalesces a burst of changes into one refresh, like `ReminderScheduler`.
    func setNeedsRefresh() {
        guard refreshTask == nil else {
            refreshAgain = true
            return
        }
        refreshTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                refreshAgain = false
                await refresh()
            } while refreshAgain
            refreshTask = nil
        }
    }

    /// Waits until no refresh is running or queued.
    func settle() async {
        while let task = refreshTask { await task.value }
    }

    func refresh() async {
        let visible = client.visibleActivities()
        let changes = SleepLiveActivityPlanner.reconcile(
            desired: desired(), active: visible.filter { !$0.isExpired }.map { ($0.id, $0.eventId) },
            expired: visible.filter(\.isExpired).map { ($0.id, $0.eventId) })
        let format = TodayFormat(language: profile.language.code)
        for id in changes.end { await client.end(activityId: id) }
        for (id, want) in changes.update {
            let state = format.liveActivityState(want)
            if visible.first(where: { $0.id == id })?.state != state {
                await client.update(activityId: id, state: state)
            }
        }
        guard !changes.start.isEmpty, client.areActivitiesEnabled else { return }
        for want in changes.start {
            let attributes = SleepActivityAttributes(
                eventId: want.eventId.uuidString, babyId: want.babyId.uuidString)
            do {
                try client.request(attributes: attributes, state: format.liveActivityState(want))
                for old in visible where old.isExpired && old.eventId == want.eventId {
                    await client.end(activityId: old.id)
                }
            } catch {
                // In the background (Start on a widget or reminder, a synced start) iOS refuses; the next
                // activation starts it. The sleep itself is already saved.
                Self.log.error("Live Activity not started: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Ends the sleep's activity now, whatever the store says (the Stop sleep button).
    func end(eventId: UUID) async {
        for activity in client.visibleActivities() where activity.eventId == eventId {
            await client.end(activityId: activity.id)
        }
    }

    /// Every running sleep, with the inputs Today's prediction uses.
    private func desired() -> [SleepLiveActivityDesired] {
        guard let household = try? store.household() else { return [] }
        let now = store.now()
        let tracks = TodayRules.tracks(household.preferences, .sleep)
        let shows = profile.showsNapPrediction
        let babies: [SleepLiveActivityPlanner.Baby] =
            tracks
            ? household.babies.map { baby in
                let last = (try? store.today(babyId: baby.id))?.lastSleep
                let running = last.flatMap { sleep -> (UUID, Date)? in
                    guard sleep.isActive, let id = sleep.eventId.flatMap(UUID.init(uuidString:)) else { return nil }
                    return (id, sleep.startedAt)
                }
                let sleeps =
                    running == nil ? [] : (try? store.sleepIntervalsForPrediction(babyId: baby.id, asOf: now)) ?? []
                let prediction =
                    running != nil && shows
                    ? SleepPredictionEngine.predict(
                        birthDate: baby.birthDate, dueDate: baby.dueDate, sleeps: sleeps, now: now,
                        overrides: profile.planOverrides(for: baby.id, nightWindow: baby.nightWindow),
                        nightWindow: baby.nightWindow) : nil
                return SleepLiveActivityPlanner.Baby(
                    id: baby.id, name: baby.name, running: running, sleeps: sleeps, prediction: prediction,
                    nightWindow: baby.nightWindow)
            } : []
        return SleepLiveActivityPlanner.desired(babies: babies, tracksSleep: tracks, showsPrediction: shows, now: now)
    }
}
