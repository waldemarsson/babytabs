import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

@MainActor
final class FakeWidgetReloader: WidgetTimelineReloader {
    private(set) var reloads = 0
    func reloadSleepWidgets() { reloads += 1 }
    func reset() { reloads = 0 }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SleepWidgetIntentTests {
    private let fixedNow = APIDate.parse("2026-12-11T10:00:00Z")!

    @Test func toggleStartsStopsAndIsIdempotentOnDoubleTapAndStaleState() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        let baby = try env.seedBaby(name: "Freja", birthDate: "2026-06-01")
        var endedActivities: [UUID] = []
        var notifications = 0
        var reloads = 0

        // Start sleep.
        let started = await SleepWidgetActions.toggle(
            babyId: baby.id.uuidString,
            stopEventId: nil,
            store: env.store,
            defaults: env.defaults,
            endLiveActivity: { endedActivities.append($0) },
            postNotification: { notifications += 1 },
            reload: { reloads += 1 }
        )
        guard case .started(let eventId) = started else {
            Issue.record("Expected started, got \(started)")
            return
        }
        #expect(try env.store.today(babyId: baby.id).lastSleep?.isActive == true)
        #expect(notifications == 1)
        #expect(reloads == 1)
        #expect(SharedStorage.drainWidgetPendingSync(defaults: env.defaults) == [eventId])

        // Double-tap start sleep while already asleep -> idempotent no-op, reloads widget.
        let duplicateStart = await SleepWidgetActions.toggle(
            babyId: baby.id.uuidString,
            stopEventId: nil,
            store: env.store,
            defaults: env.defaults,
            endLiveActivity: { endedActivities.append($0) },
            postNotification: { notifications += 1 },
            reload: { reloads += 1 }
        )
        #expect(duplicateStart == .noOp)
        #expect(notifications == 1)
        #expect(reloads == 2)

        // Stop sleep.
        let stopped = await SleepWidgetActions.toggle(
            babyId: baby.id.uuidString,
            stopEventId: eventId.uuidString,
            store: env.store,
            defaults: env.defaults,
            endLiveActivity: { endedActivities.append($0) },
            postNotification: { notifications += 1 },
            reload: { reloads += 1 }
        )
        #expect(stopped == .stopped(eventId))
        #expect(try env.store.today(babyId: baby.id).lastSleep?.isActive == false)
        #expect(endedActivities == [eventId])
        #expect(notifications == 2)
        #expect(reloads == 3)
        #expect(SharedStorage.drainWidgetPendingSync(defaults: env.defaults) == [eventId])

        // Double-tap stop sleep after already stopped -> idempotent no-op, still ends Live Activity.
        let duplicateStop = await SleepWidgetActions.toggle(
            babyId: baby.id.uuidString,
            stopEventId: eventId.uuidString,
            store: env.store,
            defaults: env.defaults,
            endLiveActivity: { endedActivities.append($0) },
            postNotification: { notifications += 1 },
            reload: { reloads += 1 }
        )
        #expect(duplicateStop == .noOp)
        #expect(endedActivities == [eventId, eventId])
        #expect(notifications == 2)
        #expect(reloads == 4)

        // Stale stop on nonexistent event -> idempotent no-op, still ends Live Activity.
        let missingId = UUID()
        let missingStop = await SleepWidgetActions.toggle(
            babyId: baby.id.uuidString,
            stopEventId: missingId.uuidString,
            store: env.store,
            defaults: env.defaults,
            endLiveActivity: { endedActivities.append($0) },
            postNotification: { notifications += 1 },
            reload: { reloads += 1 }
        )
        #expect(missingStop == .noOp)
        #expect(endedActivities.last == missingId)
    }

    @Test func reconcileWidgetWritesUploadsAlreadySyncedStoppedSleepToCloud() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "babytabs-widget-cloud-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appending(path: SharedStorage.storeName)

        let cloud = InMemoryCloud()
        let defaults = UserDefaults(suiteName: "babytabs-cloud-widget-\(UUID().uuidString)")!
        let profile = LocalProfileStore(defaults: defaults)
        profile.setName("Sam")

        let mainContainer = try LocalModelContainer.make(url: storeURL)
        let mainStore = LocalStore(container: mainContainer, profile: profile, now: { fixedNow })
        let privateTransport = InMemoryCloudTransport(cloud: cloud, peer: "Sam", scope: .private)
        let sharedTransport = InMemoryCloudTransport(cloud: cloud, peer: "Sam", scope: .shared)
        let manager = CloudSyncManager(
            store: mainStore,
            transports: [.private: privateTransport, .shared: sharedTransport],
            accountStatus: { .available }
        )
        let reloader = FakeWidgetReloader()
        let session = AppSession(store: mainStore, profile: profile, sync: manager, widgetReloader: reloader)
        await session.start()

        let household = try mainStore.createHousehold()
        let baby = try mainStore.addBaby(name: "Freja", birthDate: "2026-06-01", avatarColor: .sage)
        let started = try mainStore.startSleep(babyId: baby.id)
        let eventUUID = try #require(UUID(uuidString: started.id))
        await manager.syncNow()

        // Confirm the running sleep has already been uploaded (ckSystemFields != nil).
        var descriptor = FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == eventUUID })
        descriptor.fetchLimit = 1
        let uploaded = try #require(try mainStore.context.fetch(descriptor).first)
        #expect(uploaded.ckSystemFields != nil)
        #expect(
            cloud.value(
                "endTime", record: "event-\(started.id)", zone: "household-\(household.id.uuidString.lowercased())")
                == nil)

        // Widget stops that already-synced sleep in a separate ModelContainer.
        let stopTime = fixedNow.addingTimeInterval(35 * 60)
        let widgetContainer = try LocalModelContainer.make(url: storeURL)
        let widgetStore = LocalStore(container: widgetContainer, profile: profile, now: { stopTime })
        let toggleResult = await SleepWidgetActions.toggle(
            babyId: baby.id.uuidString,
            stopEventId: eventUUID.uuidString,
            store: widgetStore,
            defaults: defaults,
            endLiveActivity: { _ in },
            postNotification: {},
            reload: {}
        )
        #expect(toggleResult == .stopped(eventUUID))

        // Main app reconciles -> rolls back, enqueues eventId explicitly, and uploads endTime.
        let drained = await session.reconcileWidgetWrites()
        #expect(drained == [eventUUID])
        let uploadedEnd =
            cloud.value(
                "endTime",
                record: "event-\(started.id)",
                zone: "household-\(household.id.uuidString.lowercased())"
            ) as? Date
        #expect(uploadedEnd != nil)
    }

    @Test func appSessionAndTodayStoreReloadWidgetsOnRelevantChanges() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        let reloader = FakeWidgetReloader()
        let session = AppSession(store: env.store, profile: env.profile, widgetReloader: reloader)
        let today = TodayStore(session: session, defaults: env.defaults, clock: { fixedNow })

        await session.start()
        #expect(reloader.reloads >= 1)

        reloader.reset()
        try await session.addBaby(NewBaby(name: "Freja", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage))
        #expect(reloader.reloads >= 1)
        let first = try #require(session.household?.babies.first)

        reloader.reset()
        try await session.addSettingsBaby(
            NewBaby(name: "Rowan", birthDate: "2026-06-15", dueDate: nil, avatarColor: .peach))
        #expect(reloader.reloads >= 1)
        // Both babies share the pinned clock's `createdAt`, so their order is not stable; pick by name.
        let second = try #require(session.household?.babies.first { $0.name == "Rowan" })

        reloader.reset()
        _ = try await session.startSleep(babyId: first.id)
        #expect(reloader.reloads >= 1)

        reloader.reset()
        env.profile.setShowsNapPrediction(false)
        #expect(reloader.reloads >= 1)

        reloader.reset()
        env.profile.setPlanOverrides(SleepPlanOverrides(napCount: 3), for: first.id)
        #expect(reloader.reloads >= 1)

        reloader.reset()
        env.profile.setFollowsDeviceTimeZone(true)
        #expect(reloader.reloads >= 1)

        reloader.reset()
        env.profile.language.setLanguage("sv")
        #expect(reloader.reloads >= 1)

        reloader.reset()
        _ = try await session.savePreferences(.default)
        #expect(reloader.reloads >= 1)

        reloader.reset()
        session.openBaby(second.id)
        #expect(reloader.reloads >= 1)

        await today.start()
        reloader.reset()
        await today.selectBaby(first.id)
        #expect(reloader.reloads == 1)

        reloader.reset()
        try await session.updateBaby(
            id: first.id, NewBaby(name: "Freja Updated", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage))
        #expect(reloader.reloads >= 1)

        reloader.reset()
        await session.becameActive()
        #expect(reloader.reloads >= 1)
    }

    @Test func widgetBabyEntityLookupIncludesFollowSelectedAndActiveBabies() throws {
        let env = try LocalTestEnv(now: { fixedNow })
        let freja = try env.seedBaby(name: "Freja", birthDate: "2026-06-01")
        let rowan = try env.store.addBaby(name: "Rowan", birthDate: "2026-06-15", avatarColor: .peach)

        let suggested = SleepWidgetActions.suggestedBabies(store: env.store)
        #expect(suggested.count == 3)
        #expect(suggested.first?.id == WidgetBabyEntity.followSelectedID)
        #expect(suggested.first?.babyUUID == nil)
        #expect(Set(suggested.dropFirst().map(\.name)) == ["Freja", "Rowan"])

        let resolved = SleepWidgetActions.babies(
            for: [WidgetBabyEntity.followSelectedID, rowan.id.uuidString, UUID().uuidString],
            store: env.store
        )
        #expect(resolved.map(\.id) == [WidgetBabyEntity.followSelectedID, rowan.id.uuidString])

        // Removed baby is dropped from entity lookup and falls back in SleepWidgetTimelineBuilder.
        try env.store.removeBaby(id: freja.id)
        let afterRemoval = SleepWidgetActions.suggestedBabies(store: env.store)
        #expect(afterRemoval.map(\.id) == [WidgetBabyEntity.followSelectedID, rowan.id.uuidString])
    }
}
