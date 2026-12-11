import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SettingsStoreTests {
    private let fixedNow = APIDate.parse("2026-07-30T10:00:00Z")!

    @Test func loadsHouseholdAndSavesTrackingPreferences() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        _ = try env.seedBaby()
        let store = SettingsStore(session: env.session)
        await store.load()
        #expect(store.household != nil)
        #expect(store.household?.preferences?.trackSleep == true)

        var next = try #require(store.household?.preferences)
        next.trackSleep = false
        next.vitaminDWarningHour = 16
        await store.setPreferences(next)

        #expect(store.household?.preferences?.trackSleep == false)
        #expect(store.household?.preferences?.vitaminDWarningHour == 16)
        #expect(!store.preferencesFailed && !store.savingPreferences)
        #expect(try env.store.household()?.preferences?.trackSleep == false)
    }

    @Test func invalidPreferenceHourRevertsAndSetsPreferencesFailed() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        _ = try env.seedBaby()
        let store = SettingsStore(session: env.session)
        await store.load()

        var next = try #require(store.household?.preferences)
        next.vitaminDWarningHour = 25
        await store.setPreferences(next)

        #expect(store.household?.preferences?.vitaminDWarningHour == 14)
        #expect(store.preferencesFailed)
        #expect(!store.savingPreferences)
    }

    @Test func deleteHouseholdWipesStoreAndRoutesToAddBaby() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        _ = try env.seedBaby()
        await env.session.start()
        let store = SettingsStore(session: env.session)
        await store.load()
        await store.delete()
        #expect(env.session.screen == .addBaby)
        #expect(try env.store.household() == nil)
    }
}
