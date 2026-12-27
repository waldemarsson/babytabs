import AppIntents
import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

@MainActor
final class FakeWidgetReloader: WidgetTimelineReloader {
    private(set) var reloads = 0
    func reloadSleepWidgets() { reloads += 1 }
    func reset() { reloads = 0 }
}

@MainActor
@Suite(.timeLimit(.minutes(1)), .serialized)
struct SleepWidgetIntentTests {
    private let fixedNow = APIDate.parse("2026-12-11T10:00:00Z")!

    /// Only the app's process can end the card and send the change. After a `LiveActivityIntent` iOS holds
    /// the widget's redraw back for 3 s.
    @available(iOS 27.0, *)
    @Test func theWidgetsButtonRunsInTheApp() {
        let intent: any AppIntent = ToggleSleepWidgetIntent(babyId: UUID())
        #expect(type(of: intent).allowedExecutionTargets == .main)
        #expect(!(intent is any LiveActivityIntent))
    }

    @Test func theWidgetsButtonStartsAndStopsOnceHoweverOftenItIsTapped() async throws {
        let t = try LiveActivityTestEnv()
        let rowan = try t.env.seedBaby(name: "Rowan", birthDate: "2026-06-01")
        _ = try await t.startSleep(rowan)
        let rowanCard = try #require(t.client.cards.first)
        let running = { try t.store.today(babyId: t.baby.id).lastSleep }

        await t.session.toggleSleepFromWidget(babyId: t.baby.id.uuidString, stopEventId: nil)
        let sleepId = try #require(try running()?.eventId)
        #expect(try running()?.isActive == true)
        #expect(t.client.cards.count == 2)

        // A second tap before the widget redrew.
        t.clock.now += 5
        await t.session.toggleSleepFromWidget(babyId: t.baby.id.uuidString, stopEventId: nil)
        #expect(try running()?.eventId == sleepId)
        #expect(t.client.cards.count == 2)

        t.clock.now += 600
        await t.session.toggleSleepFromWidget(babyId: t.baby.id.uuidString, stopEventId: sleepId)
        let end = t.clock.now
        #expect(try running()?.endedAt == end)
        #expect(t.client.cards == [rowanCard], "only the stopped sleep's card goes")

        t.clock.now += 5
        await t.session.toggleSleepFromWidget(babyId: t.baby.id.uuidString, stopEventId: sleepId)
        #expect(try running()?.endedAt == end, "the first stop stands")
        #expect(t.client.cards == [rowanCard])
    }

    @Test func aTapThatChangesNothingStillReloadsTheWidget() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        let reloader = FakeWidgetReloader()
        let session = AppSession(store: env.store, profile: env.profile, widgetReloader: reloader)
        await session.toggleSleepFromWidget(babyId: UUID().uuidString, stopEventId: nil)
        #expect(reloader.reloads == 1, "a removed baby")
        await session.toggleSleepFromWidget(babyId: UUID().uuidString, stopEventId: UUID().uuidString)
        #expect(reloader.reloads == 2, "a deleted sleep")
    }

    @Test func theIntentRunsTheAppsHandler() async throws {
        let saved = ToggleSleepWidgetIntent.handler
        defer { ToggleSleepWidgetIntent.handler = saved }
        let baby = UUID()
        let sleep = UUID()
        var taps: [[String?]] = []
        ToggleSleepWidgetIntent.handler = { taps.append([$0, $1]) }
        _ = try await ToggleSleepWidgetIntent(babyId: baby).perform()
        _ = try await ToggleSleepWidgetIntent(babyId: baby, stopEventId: sleep).perform()
        #expect(taps == [[baby.uuidString, nil], [baby.uuidString, sleep.uuidString]])
    }

    @Test func withTheStoreFailedToOpenATapChangesNothing() async {
        let saved = AppLaunch.bootstrap
        defer { AppLaunch.bootstrap = saved }
        AppLaunch.bootstrap = AppBootstrap(
            defaults: UserDefaults(suiteName: "widget-\(UUID().uuidString)")!,
            openContainer: { .failure(StorageOpenError(category: .unknown, diagnosticCode: "")) },
            makeSession: { container, profile in
                AppSession(store: LocalStore(container: container, profile: profile), profile: profile)
            }, onFailure: { _ in })
        await AppLaunch.toggleSleep(babyId: UUID().uuidString, stopEventId: UUID().uuidString)
        #expect(AppLaunch.bootstrap?.session == nil)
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
