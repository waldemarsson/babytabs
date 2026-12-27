import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// An in-memory ActivityKit: requests become running activities until ended.
@MainActor
final class FakeSleepLiveActivityClient: SleepLiveActivityClient {
    struct Running {
        var attributes: SleepActivityAttributes
        var state: SleepActivityAttributes.ContentState
    }

    var areActivitiesEnabled = true
    /// What `Activity.request` throws, e.g. in the background.
    var requestError: (any Error)?
    private(set) var running: [String: Running] = [:]
    private(set) var order: [String] = []
    private(set) var requests = 0, updates = 0
    private(set) var ended: [String] = []
    private var nextId = 0
    /// Ended by iOS but still on the Lock Screen.
    private(set) var expired: Set<String> = []
    /// Suspends `end` this many turns, like ActivityKit's own round trip.
    var endDelay = 0

    var states: [SleepActivityAttributes.ContentState] { order.compactMap { running[$0]?.state } }
    /// Every card on the Lock Screen, ended ones included.
    var cards: [String] { order }

    func activeActivities() -> [SleepLiveActivitySnapshot] {
        visibleActivities().filter { !$0.isExpired }
    }

    func visibleActivities() -> [SleepLiveActivitySnapshot] {
        order.compactMap { id in
            running[id].map {
                SleepLiveActivitySnapshot(
                    id: id, eventId: UUID(uuidString: $0.attributes.eventId)!, state: $0.state,
                    isExpired: expired.contains(id))
            }
        }
    }

    func request(attributes: SleepActivityAttributes, state: SleepActivityAttributes.ContentState) throws {
        requests += 1
        if let requestError { throw requestError }
        nextId += 1
        let id = "activity-\(nextId)"
        running[id] = Running(attributes: attributes, state: state)
        order.append(id)
    }

    func update(activityId: String, state: SleepActivityAttributes.ContentState) async {
        updates += 1
        running[activityId]?.state = state
    }

    func end(activityId: String) async {
        ended.append(activityId)
        for _ in 0..<endDelay { await Task.yield() }
        running[activityId] = nil
        expired.remove(activityId)
        order.removeAll { $0 == activityId }
    }

    /// ActivityKit's 8-hour limit: ended, but iOS keeps showing the card for up to 4 more hours.
    func expire(_ id: String) { expired.insert(id) }
}

/// A session with Live Activities on a fake client, a movable clock and two weeks of regular sleep
/// plus today's 09:00–10:15 nap, so the afternoon sleep is nap 2.
@MainActor
final class LiveActivityTestEnv {
    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    static let day = "2026-12-11"
    let clock: Clock
    let env: LocalTestEnv
    let client = FakeSleepLiveActivityClient()
    let session: AppSession
    let baby: Baby

    var store: LocalStore { env.store }
    var controller: SleepLiveActivityController { session.liveActivities! }

    init(at hhmm: String = "14:12", sync: Bool = false, noiseBackend: (any NoiseAudioBackend)? = nil) throws {
        let clock = Clock(SleepFixture.at(Self.day, hhmm))
        self.clock = clock
        let env = try LocalTestEnv(language: "en", now: { clock.now })
        self.env = env
        let manager =
            sync ? CloudSyncManager(store: env.store, transports: [:], accountStatus: { .noAccount }) : nil
        let noise = noiseBackend.map {
            NoisePlayer(backend: $0, profile: env.profile, tickInterval: nil, wait: { _ in })
        }
        session = AppSession(store: env.store, profile: env.profile, sync: manager, noise: noise, liveActivity: client)
        baby = try env.seedBaby(name: "Elsa", birthDate: "2026-06-01")
        let context = env.store.context
        for sleep in SleepFixture.regularDays(before: Self.day, count: 14) + [
            SleepFixture.sleep(Self.day, "09:00", "10:15")
        ] {
            context.insert(
                StoredEvent(
                    babyId: baby.id, type: LocalEventType.sleep.rawValue, startTime: sleep.start, endTime: sleep.end,
                    createdAt: sleep.start, updatedAt: sleep.start, loggedByName: "Sam", dataJSON: "{}"))
        }
        try context.save()
    }

    func settle() async { await controller.settle() }

    func startSleep(_ baby: Baby? = nil) async throws -> EventResponse {
        let sleep = try await session.startSleep(babyId: (baby ?? self.baby).id)
        await settle()
        return sleep
    }

    /// Another caregiver's change, saved the way sync saves it (not echoed as a local change),
    /// then announced through `CloudSyncManager.onRemoteChange`.
    func remote(_ change: (StoredEvent) -> Void, eventId: String) async throws {
        let context = ModelContext(env.container)
        let id = try #require(UUID(uuidString: eventId))
        let event = try #require(
            try context.fetch(FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == id })).first)
        change(event)
        try context.save()
        session.sync?.onRemoteChange()
        await settle()
    }
}

/// SWF-73: one Live Activity per running sleep, following every local write, synced change and
/// settings change.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SleepLiveActivityTests {
    /// The widget extension that draws them needs iOS 27 (SWF-191).
    @Test func onlyIOS27GetsLiveActivities() {
        let client = BabyTabsApp.liveActivityClient()
        if #available(iOS 27.0, *) {
            #expect(client is ActivityKitSleepClient)
        } else {
            #expect(client is NoOpSleepLiveActivityClient)
        }
    }

    @Test func startingASleepStartsALiveActivityShowingWhatTodayShows() async throws {
        let t = try LiveActivityTestEnv()
        let sleep = try await t.startSleep()
        let activity = try #require(t.client.activeActivities().first)
        #expect(t.client.requests == 1)
        #expect(activity.eventId.uuidString.lowercased() == sleep.id.lowercased())
        #expect(t.client.running[activity.id]?.attributes.babyId == t.baby.id.uuidString)
        let state = activity.state
        #expect(state.babyName == "Elsa")
        #expect(state.startedAt == t.clock.now)
        #expect(state.headerTitle == "Elsa is sleeping")
        #expect(state.subtitle == "Nap 2 · since 14:12")
        #expect(state.expandedLeadingLabel == "Elsa · Nap")
        #expect(state.watchTitle == "Asleep")
        #expect(state.stopButtonTitle == "Stop sleep")
        #expect(state.multipleBabies == false)
        // Two weeks of history: a wake window, its labels and the Watch ring's end.
        let wakeEnd = try #require(state.expectedWakeEnd)
        let wakeStart = try #require(state.expectedWakeStart)
        #expect(wakeEnd > state.startedAt)
        #expect(
            state.wakeWindowLabel
                == "Wake \(TodayFormat.clockTime(wakeStart))–\(TodayFormat.clockTime(wakeEnd))")
        #expect(state.watchWakeLabel == "wake ~\(TodayFormat.clockTime(try #require(state.expectedWakePoint)))")
    }

    @Test func swedishAppLanguageGivesSwedishCopyWhateverTheDevice() async throws {
        let t = try LiveActivityTestEnv()
        _ = try await t.startSleep()
        try await t.session.updateAccount(name: "Alex", language: "sv")
        await t.settle()
        let state = try #require(t.client.states.first)
        #expect(t.client.requests == 1, "updated in place, not restarted")
        #expect(state.headerTitle == "Elsa sover")
        #expect(state.subtitle == "Tupplur 2 · sedan 14:12")
        #expect(state.expandedLeadingLabel == "Elsa · Tupplur")
        #expect(state.watchTitle == "Sover")
        #expect(state.stopButtonTitle == "Stoppa sömn")
        #expect(state.wakeWindowLabel?.hasPrefix("Vaknar ") == true)
    }

    @Test func predictionOffKeepsTheTimerAndStopButWithoutTheWakeWindow() async throws {
        let t = try LiveActivityTestEnv()
        _ = try await t.startSleep()
        t.env.profile.setShowsNapPrediction(false)
        await t.settle()
        let state = try #require(t.client.states.first)
        #expect(state.expectedWakeEnd == nil && state.expectedWakeStart == nil && state.expectedWakePoint == nil)
        #expect(state.wakeWindowLabel == nil && state.watchWakeLabel == nil)
        #expect(state.stopButtonTitle == "Stop sleep")
    }

    @Test func editsUpdateTheRunningActivityInPlace() async throws {
        let t = try LiveActivityTestEnv()
        let sleep = try await t.startSleep()
        let earlier = SleepFixture.at(LiveActivityTestEnv.day, "14:00")
        _ = try await t.session.editSleepStart(eventId: sleep.id, startTime: earlier)
        await t.settle()
        #expect(t.client.states.first?.startedAt == earlier)
        #expect(t.client.states.first?.subtitle == "Nap 2 · since 14:00")

        try await t.session.updateBaby(
            id: t.baby.id,
            NewBaby(name: "Elsie", birthDate: t.baby.birthDate, dueDate: nil, avatarColor: t.baby.avatarColor))
        await t.settle()
        #expect(t.client.states.first?.headerTitle == "Elsie is sleeping")

        _ = try await t.session.editEvent(eventId: sleep.id, EventEdit(sleepKind: .night))
        await t.settle()
        #expect(t.client.states.first?.subtitle == "Night sleep · since 14:00")
        #expect(t.client.requests == 1)
        #expect(t.client.ended.isEmpty)
    }

    @Test func aRefreshWithNothingChangedLeavesTheActivityAlone() async throws {
        let t = try LiveActivityTestEnv()
        _ = try await t.startSleep()
        let updates = t.client.updates
        t.controller.setNeedsRefresh()
        await t.settle()
        #expect(t.client.updates == updates)
    }

    @Test func stoppingEndsTheActivity() async throws {
        let t = try LiveActivityTestEnv()
        let sleep = try await t.startSleep()
        let id = try #require(t.client.activeActivities().first?.id)
        _ = try await t.session.stopSleep(eventId: sleep.id)
        await t.settle()
        #expect(t.client.ended == [id])
        #expect(t.client.activeActivities().isEmpty)
    }

    @Test func deletingTheSleepEndsTheActivity() async throws {
        let t = try LiveActivityTestEnv()
        let sleep = try await t.startSleep()
        try await t.session.deleteEvent(eventId: sleep.id)
        await t.settle()
        #expect(t.client.activeActivities().isEmpty)
    }

    @Test func turningSleepTrackingOffEndsTheActivity() async throws {
        let t = try LiveActivityTestEnv()
        _ = try await t.startSleep()
        var preferences = try #require(try t.store.household()?.preferences)
        preferences.trackSleep = false
        _ = try await t.session.savePreferences(preferences)
        await t.settle()
        #expect(t.client.activeActivities().isEmpty)
    }

    @Test func removingTheBabyEndsTheActivity() async throws {
        let t = try LiveActivityTestEnv()
        _ = try await t.startSleep()
        try await t.session.removeBaby(id: t.baby.id)
        await t.settle()
        #expect(t.client.activeActivities().isEmpty)
    }

    @Test func deletingTheHouseholdEndsTheActivity() async throws {
        let t = try LiveActivityTestEnv()
        _ = try await t.startSleep()
        try await t.session.deleteHousehold()
        await t.settle()
        #expect(t.client.activeActivities().isEmpty)
    }

    @Test func anotherCaregiversSyncedStopEndsTheActivity() async throws {
        let t = try LiveActivityTestEnv(sync: true)
        let sleep = try await t.startSleep()
        let stoppedAt = t.clock.now.addingTimeInterval(600)
        try await t.remote({ $0.endTime = stoppedAt }, eventId: sleep.id)
        #expect(t.client.activeActivities().isEmpty)
    }

    @Test func anotherCaregiversSyncedEditUpdatesAndDeleteEnds() async throws {
        let t = try LiveActivityTestEnv(sync: true)
        let sleep = try await t.startSleep()
        let earlier = SleepFixture.at(LiveActivityTestEnv.day, "13:50")
        try await t.remote({ $0.startTime = earlier }, eventId: sleep.id)
        #expect(t.client.states.first?.startedAt == earlier)
        try await t.remote({ $0.deletedAt = t.clock.now }, eventId: sleep.id)
        #expect(t.client.activeActivities().isEmpty)
    }

    @Test func aSyncedStartStartsOneWhenIOSAllowsIt() async throws {
        let t = try LiveActivityTestEnv(sync: true)
        // In the background iOS refuses the request; the sleep is saved all the same.
        t.client.requestError = CocoaError(.featureUnsupported)
        let context = ModelContext(t.env.container)
        context.insert(
            StoredEvent(
                babyId: t.baby.id, type: LocalEventType.sleep.rawValue, startTime: t.clock.now, endTime: nil,
                createdAt: t.clock.now, updatedAt: t.clock.now, loggedByName: "Sam", dataJSON: "{}"))
        try context.save()
        t.session.sync?.onRemoteChange()
        await t.settle()
        #expect(t.client.activeActivities().isEmpty)

        t.client.requestError = nil
        await t.session.becameActive()
        await t.settle()
        #expect(t.client.activeActivities().count == 1)
    }

    @Test func aRefusedRequestNeverFailsTheSleep() async throws {
        let t = try LiveActivityTestEnv()
        t.client.requestError = CocoaError(.featureUnsupported)
        let sleep = try await t.startSleep()
        #expect(try t.store.today(babyId: t.baby.id).lastSleep?.isActive == true)
        #expect(sleep.endTime == nil)
        #expect(t.client.activeActivities().isEmpty)
    }

    @Test func liveActivitiesSwitchedOffInSettingsRequestNothing() async throws {
        let t = try LiveActivityTestEnv()
        t.client.areActivitiesEnabled = false
        _ = try await t.startSleep()
        #expect(t.client.requests == 0)
        #expect(try t.store.today(babyId: t.baby.id).lastSleep?.isActive == true)
    }

    @Test func anExpiredOvernightActivityIsStartedAgainOnActivation() async throws {
        let t = try LiveActivityTestEnv(at: "21:02")
        let sleep = try await t.startSleep()
        let first = try #require(t.client.activeActivities().first?.id)
        t.client.expire(first)  // 8 hours on
        t.clock.now = SleepFixture.at(LiveActivityTestEnv.day, "29:10")
        await t.session.becameActive()
        await t.settle()
        let again = try #require(t.client.activeActivities().first)
        #expect(again.id != first)
        #expect(again.eventId.uuidString.lowercased() == sleep.id.lowercased())
        #expect(again.state.startedAt == SleepFixture.at(LiveActivityTestEnv.day, "21:02"))
        #expect(again.state.subtitle == "Night sleep · since 21:02")
        #expect(t.client.cards == [again.id], "the expired card went as the fresh one came")
    }

    @Test func anExpiredCardStaysWhileIOSRefusesAFreshOne() async throws {
        let t = try LiveActivityTestEnv(at: "21:02")
        _ = try await t.startSleep()
        let card = try #require(t.client.cards.first)
        t.client.expire(card)
        t.client.requestError = CocoaError(.featureUnsupported)  // in the background
        t.controller.setNeedsRefresh()
        await t.settle()
        #expect(t.client.cards == [card], "the running sleep keeps its Stop button")
    }

    @Test func anExpiredCardGoesOnceItsSleepIsNoLongerRunning() async throws {
        let t = try LiveActivityTestEnv(sync: true)
        let sleep = try await t.startSleep()
        t.client.expire(try #require(t.client.cards.first))
        let stoppedAt = t.clock.now.addingTimeInterval(600)
        try await t.remote({ $0.endTime = stoppedAt }, eventId: sleep.id)
        #expect(t.client.cards.isEmpty)
    }

    @Test func twoBabiesAsleepGetOneActivityEachNamedOnTheWatch() async throws {
        let t = try LiveActivityTestEnv()
        let rowan = try t.env.seedBaby(name: "Rowan", birthDate: "2026-06-01")
        let elsaSleep = try await t.startSleep()
        _ = try await t.startSleep(rowan)
        #expect(t.client.states.map(\.watchTitle).sorted() == ["Elsa", "Rowan"])
        #expect(t.client.states.allSatisfy { $0.multipleBabies })

        _ = try await t.session.stopSleep(eventId: elsaSleep.id)
        await t.settle()
        #expect(t.client.states.map(\.babyName) == ["Rowan"])
    }

    @Test func aTappedActivityOpensTodayOnItsBaby() throws {
        let t = try LiveActivityTestEnv()
        let url = SleepLiveActivityDeepLink.url(babyId: t.baby.id)
        let babyId = try #require(SleepLiveActivityDeepLink.babyId(from: url))
        t.session.openBaby(babyId, showsRunningSleep: true)
        #expect(t.session.takeOpenBabyRequest() == OpenBabyRequest(babyId: t.baby.id, showsRunningSleep: true))
        #expect(t.env.defaults.string(forKey: TodayStore.selectedBabyKey) == t.baby.id.uuidString)
    }
}

/// SWF-73: the Live Activity's Stop sleep button, run in the app's process.
@MainActor
@Suite(.timeLimit(.minutes(1)), .serialized)
struct SleepLiveActivityIntentTests {
    private let backend = FakeNoiseBackend()

    @Test func stopSleepStopsTheSleepEndsTheActivityAndStopsTheSound() async throws {
        let t = try LiveActivityTestEnv(noiseBackend: backend)
        let sleep = try await t.startSleep()
        let generation = t.session.syncGeneration
        t.session.noise.play()

        await t.session.stopSleepFromLiveActivity(eventId: sleep.id)

        #expect(try t.store.today(babyId: t.baby.id).lastSleep?.isActive == false)
        #expect(t.client.activeActivities().isEmpty)
        #expect(t.client.ended.count == 1)
        #expect(t.session.syncGeneration > generation, "Today reloads")
        #expect(t.session.noise.isPlaying == false, "stop sound with sleep")
        await t.session.noise.haltTask?.value
        #expect(backend.calls.last == .stop)
    }

    @Test func anAlreadyStoppedSleepStillEndsItsActivity() async throws {
        let t = try LiveActivityTestEnv(sync: true)
        let sleep = try await t.startSleep()
        // Caregiver B stopped it; this phone hasn't refreshed yet.
        let stoppedAt = t.clock.now.addingTimeInterval(300)
        let context = ModelContext(t.env.container)
        let id = try #require(UUID(uuidString: sleep.id))
        let event = try #require(
            try context.fetch(FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == id })).first)
        event.endTime = stoppedAt
        try context.save()

        await t.session.stopSleepFromLiveActivity(eventId: sleep.id)
        #expect(t.client.activeActivities().isEmpty)
        #expect(t.client.ended.count == 1)
        let last = try #require(try t.store.today(babyId: t.baby.id).lastSleep)
        #expect(last.endedAt == stoppedAt, "the other caregiver's stop stands")
    }

    @Test func stopOnAnExpiredCardStopsTheSleepAndRemovesTheCard() async throws {
        let t = try LiveActivityTestEnv(at: "21:02")
        let rowan = try t.env.seedBaby(name: "Rowan", birthDate: "2026-06-01")
        let sleep = try await t.startSleep()
        _ = try await t.startSleep(rowan)
        let elsaCard = try #require(t.client.cards.first)
        let rowanCard = try #require(t.client.cards.last)
        t.client.expire(elsaCard)
        t.clock.now = SleepFixture.at(LiveActivityTestEnv.day, "30:00")

        await t.session.stopSleepFromLiveActivity(eventId: sleep.id)
        let end = try #require(try t.store.today(babyId: t.baby.id).lastSleep?.endedAt)
        #expect(end == t.clock.now)
        #expect(t.client.cards == [rowanCard], "the other baby's card stays")

        // A second tap, with the card back as iOS may briefly show it: the first stop stands.
        t.clock.now = t.clock.now.addingTimeInterval(60)
        await t.session.stopSleepFromLiveActivity(eventId: sleep.id)
        #expect(try t.store.today(babyId: t.baby.id).lastSleep?.endedAt == end)
        #expect(t.client.cards == [rowanCard])
    }

    @Test func stopOnAnExpiredCardOfAStoppedSleepKeepsTheFirstStop() async throws {
        let t = try LiveActivityTestEnv()
        let sleep = try await t.startSleep()
        t.client.expire(try #require(t.client.cards.first))
        let stoppedAt = t.clock.now.addingTimeInterval(300)
        let context = ModelContext(t.env.container)
        let id = try #require(UUID(uuidString: sleep.id))
        let event = try #require(
            try context.fetch(FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == id })).first)
        event.endTime = stoppedAt
        try context.save()

        await t.session.stopSleepFromLiveActivity(eventId: sleep.id)
        #expect(t.client.cards.isEmpty)
        #expect(try t.store.today(babyId: t.baby.id).lastSleep?.endedAt == stoppedAt)
    }

    @Test func aDeletedSleepStillEndsItsActivity() async throws {
        let t = try LiveActivityTestEnv()
        let sleep = try await t.startSleep()
        let context = ModelContext(t.env.container)
        let id = try #require(UUID(uuidString: sleep.id))
        let event = try #require(
            try context.fetch(FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == id })).first)
        event.deletedAt = t.clock.now
        try context.save()

        await t.session.stopSleepFromLiveActivity(eventId: sleep.id)
        #expect(t.client.activeActivities().isEmpty)
    }

    /// F1: the Stop button cold-launches the app. The stop and the dismissal don't wait for iCloud,
    /// and the sleep (uploaded when it started) uploads its end once the account check resolves.
    @Test func aColdLaunchStopUploadsOnceTheAccountCheckResolves() async throws {
        let cloud = InMemoryCloud()
        let env = try LocalTestEnv()
        let transports: [CloudScope: any CloudSyncTransport] = [
            .private: InMemoryCloudTransport(cloud: cloud, peer: "Alex", scope: .private),
            .shared: InMemoryCloudTransport(cloud: cloud, peer: "Alex", scope: .shared),
        ]
        let baby = try env.seedBaby()
        let sleep: EventResponse
        do {
            // The previous launch uploaded the running sleep, then the app was terminated.
            let earlier = CloudSyncManager(store: env.store, transports: transports, accountStatus: { .available })
            await earlier.start()
            sleep = try env.store.startSleep(babyId: baby.id, startTime: nil)
            await earlier.syncNow()
        }
        let id = try #require(UUID(uuidString: sleep.id))
        let stored = { try #require(try env.store.context.fetch(FetchDescriptor<StoredEvent>()).first { $0.id == id }) }
        #expect(try stored().ckSystemFields != nil, "uploaded before the stop")
        let zone = try #require(try env.store.activeHousehold()).zoneName
        let record = "event-\(sleep.id.lowercased())"
        #expect(cloud.value("endTime", record: record, zone: zone) == nil)

        final class AccountCheck {
            var calls = 0
            var pending: CheckedContinuation<CKAccountStatus, Never>?
        }
        let check = AccountCheck()
        let sync = CloudSyncManager(
            store: env.store, transports: transports,
            accountStatus: {
                check.calls += 1
                return await withCheckedContinuation { check.pending = $0 }
            })
        let client = FakeSleepLiveActivityClient()
        let session = AppSession(store: env.store, profile: env.profile, sync: sync, liveActivity: client)
        session.liveActivities?.setNeedsRefresh()
        await session.liveActivities?.settle()
        #expect(client.activeActivities().count == 1)

        let launch = Task { await session.start() }
        let stop = Task { await session.stopSleepFromLiveActivity(eventId: sleep.id) }
        for _ in 0..<100 where check.pending == nil || !client.activeActivities().isEmpty { await Task.yield() }
        #expect(check.pending != nil, "the account check is still running")
        #expect(try stored().endTime != nil, "stopped locally without waiting for iCloud")
        #expect(client.activeActivities().isEmpty, "dismissed without waiting for iCloud")
        #expect(cloud.value("endTime", record: record, zone: zone) == nil)

        check.pending?.resume(returning: .available)
        await launch.value
        await stop.value
        #expect(check.calls == 1, "one shared start-up")
        #expect(cloud.value("endTime", record: record, zone: zone) as? Date == (try stored().endTime))
    }

    @Test func theIntentRunsTheAppsHandler() async throws {
        let saved = StopSleepLiveActivityIntent.handler
        defer { StopSleepLiveActivityIntent.handler = saved }
        var stopped: [String] = []
        StopSleepLiveActivityIntent.handler = { stopped.append($0) }
        _ = try await StopSleepLiveActivityIntent(eventId: "event-1").perform()
        #expect(stopped == ["event-1"])
    }

    @Test func aColdLaunchRoutesTheStopToTheBootstrapsSession() async throws {
        let t = try LiveActivityTestEnv()
        let sleep = try await t.startSleep()
        let saved = AppLaunch.bootstrap
        defer { AppLaunch.bootstrap = saved }
        AppLaunch.bootstrap = AppBootstrap(
            defaults: t.env.defaults, openContainer: { .success(t.env.container) },
            prepareContainer: { _, _ in }, makeSession: { _, _ in t.session })
        await AppLaunch.stopSleep(eventId: sleep.id)
        #expect(try t.store.today(babyId: t.baby.id).lastSleep?.isActive == false)
        #expect(t.client.activeActivities().isEmpty)
    }
}
