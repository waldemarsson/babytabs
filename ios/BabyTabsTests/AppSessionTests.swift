import BabyTabsCore
import Foundation
import SwiftUI
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppSessionTests {
    private let fixedNow = APIDate.parse("2026-07-30T10:00:00Z")!

    @Test func freshLaunchRoutesToNameStep() async throws {
        let env = try LocalTestEnv(caregiverName: nil, now: { fixedNow })
        await env.session.start()
        #expect(env.session.screen == .name)
    }

    @Test func savingProfileCreatesNoHouseholdAndRoutesToTheChoice() async throws {
        let env = try LocalTestEnv(caregiverName: nil, now: { fixedNow })
        await env.session.start()
        env.session.saveProfile(name: "Alex", language: "sv")
        #expect(env.session.caregiverName == "Alex")
        #expect(env.session.language.code == "sv")
        #expect(try env.store.household() == nil)
        #expect(env.session.screen == .start)

        // SWF-198 AC2: closed and opened again.
        let relaunched = AppSession(
            store: LocalStore(container: env.container, profile: env.profile), profile: env.profile)
        await relaunched.start()
        #expect(relaunched.screen == .start)
    }

    /// SWF-182 AC2: Continue saves the language shown, so the iPhone's own no longer matters.
    @Test func continueSavesTheLanguageShown() async throws {
        let env = try LocalTestEnv(caregiverName: nil, now: { fixedNow })
        let defaults = UserDefaults(suiteName: "babytabs-test-\(UUID().uuidString)")!
        let profile = LocalProfileStore(defaults: defaults, preferredLanguages: ["de"])
        let session = AppSession(
            store: LocalStore(container: env.container, profile: profile, now: { fixedNow }), profile: profile)
        #expect(session.language.code == "en")
        session.saveProfile(name: "Alex", language: session.language.code)
        #expect(LocalProfileStore(defaults: defaults, preferredLanguages: ["sv"]).language.code == "en")
    }

    /// SWF-182 AC7.
    @Test func addButtonNamesTheBabyOnceTyped() {
        #expect(AddBabyView.addTitle(name: "") == "Add baby")
        #expect(AddBabyView.addTitle(name: "  ") == "Add baby")
        // Keys with arguments never compare equal; their descriptions show both.
        let named: LocalizedStringKey = "Add \("Freja")"
        #expect(String(describing: AddBabyView.addTitle(name: " Freja ")) == String(describing: named))
    }

    @Test func addingFirstBabyRoutesToHomeAndPersistsAcrossNewSession() async throws {
        let env = try LocalTestEnv(caregiverName: nil, now: { fixedNow })
        await env.session.start()
        env.session.saveProfile(name: "Alex", language: "en")
        try await env.session.addBaby(NewBaby(name: "Freja", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage))
        #expect(env.session.screen == .home)
        #expect(env.session.household?.babies.count == 1)

        // Simulate relaunch against the same container and defaults.
        let relaunchedProfile = LocalProfileStore(defaults: env.defaults)
        let relaunchedStore = LocalStore(container: env.container, profile: relaunchedProfile, now: { fixedNow })
        let relaunched = AppSession(store: relaunchedStore, profile: relaunchedProfile)
        await relaunched.start()
        #expect(relaunched.screen == .home)
        #expect(relaunched.caregiverName == "Alex")
        #expect(relaunched.household?.babies.first?.name == "Freja")
    }

    @Test func removingLastBabyRoutesBackToAddBaby() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        let baby = try env.seedBaby()
        await env.session.start()
        #expect(env.session.screen == .home)

        try await env.session.removeBaby(id: baby.id)
        #expect(env.session.screen == .addBaby)
        #expect(env.session.household?.babies.isEmpty == true)
    }

    @Test func deletingHouseholdWipesDataAndRoutesToTheChoice() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        let baby = try env.seedBaby()
        _ = try env.store.logBottle(babyId: baby.id, amountMl: 90)
        await env.session.start()
        #expect(env.session.screen == .home)

        try await env.session.deleteHousehold()
        #expect(env.session.screen == .start)
        #expect(env.session.household == nil)
        #expect(try env.store.household() == nil)

        // Adding a baby afterwards auto-creates a fresh household.
        try await env.session.addBaby(NewBaby(name: "Milo", birthDate: "2026-07-01", dueDate: nil, avatarColor: .peach))
        #expect(env.session.screen == .home)
        #expect(env.session.household?.babies.first?.name == "Milo")
    }

    @Test func updatingAccountPersistsNameAndLanguage() async throws {
        let env = try LocalTestEnv(caregiverName: "Alex", language: "en", now: { fixedNow })
        _ = try env.seedBaby()
        try await env.session.updateAccount(name: "Sam", language: "sv")
        #expect(env.session.caregiverName == "Sam")
        #expect(env.session.language.code == "sv")

        let reloaded = LocalProfileStore(defaults: env.defaults)
        #expect(reloaded.name == "Sam")
        #expect(reloaded.language.code == "sv")
    }

    @Test func addBabyMapsValidationErrorsToFlowError() async throws {
        let env = try LocalTestEnv(now: { fixedNow })
        await #expect(throws: FlowError.birthDateFuture) {
            try await env.session.addBaby(
                NewBaby(name: "Freja", birthDate: "2026-08-01", dueDate: nil, avatarColor: .sage))
        }
        await #expect(throws: FlowError.dueDateRange) {
            try await env.session.addBaby(
                NewBaby(name: "Freja", birthDate: "2026-06-01", dueDate: "2026-09-01", avatarColor: .sage))
        }
        // SWF-198 AC2: a baby that couldn't be added leaves no household behind.
        #expect(try env.store.household() == nil)
    }
}
