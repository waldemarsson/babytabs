import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// SWF-64: launch opens the on-disk store or stays on the recovery state until a retry succeeds.
@MainActor
struct AppBootstrapTests {
    private let defaults = UserDefaults(suiteName: "bootstrap-\(UUID().uuidString)")!
    private let diskFull = StorageOpenError(category: .diskFull, diagnosticCode: "NSPOSIXErrorDomain (28)")
    private let locked = StorageOpenError(category: .fileProtection, diagnosticCode: "NSPOSIXErrorDomain (13)")

    /// Scripted open results, in order; records what the bootstrap did with them.
    @MainActor private final class Harness {
        var results: [Result<ModelContainer, StorageOpenError>]
        var opens = 0, prepares = 0, sessions = 0
        var logged: [StorageOpenError] = []
        var prepare: (ModelContainer, UserDefaults) -> Void = { _, _ in }

        init(_ results: [Result<ModelContainer, StorageOpenError>]) { self.results = results }

        func make(defaults: UserDefaults) -> AppBootstrap {
            AppBootstrap(
                defaults: defaults,
                openContainer: { [self] in
                    opens += 1
                    return results.removeFirst()
                },
                prepareContainer: { [self] container, defaults in
                    prepares += 1
                    prepare(container, defaults)
                },
                makeSession: { [self] container, profile in
                    sessions += 1
                    return AppSession(store: LocalStore(container: container, profile: profile), profile: profile)
                },
                onFailure: { [self] in logged.append($0) }
            )
        }
    }

    private func memory() throws -> ModelContainer { try LocalModelContainer.make(inMemory: true) }

    @Test func opensStraightIntoASession() throws {
        let harness = Harness([.success(try memory())])
        let bootstrap = harness.make(defaults: defaults)
        let session = try #require(bootstrap.session)
        #expect(session.profile === bootstrap.profile)
        #expect((harness.opens, harness.prepares, harness.sessions) == (1, 1, 1))
        #expect(harness.logged.isEmpty)
        #expect(bootstrap.retryCount == 0)
    }

    @Test func aFailedOpenStaysFailedWithoutAFallback() {
        defaults.set("en", forKey: LanguageSetting.storageKey)
        let harness = Harness([.failure(diskFull)])
        let bootstrap = harness.make(defaults: defaults)
        guard case .failed(let failure) = bootstrap.state else {
            Issue.record("expected the failed state")
            return
        }
        #expect(failure == diskFull)
        #expect(bootstrap.session == nil)
        #expect((harness.opens, harness.prepares, harness.sessions) == (1, 0, 0))
        #expect(harness.logged == [diskFull])
        // The recovery screen still follows the chosen language.
        #expect(bootstrap.profile.language.code == "en")
    }

    @Test func repeatedFailuresCountAndShowTheLatestError() {
        let harness = Harness([.failure(diskFull), .failure(locked), .failure(locked)])
        let bootstrap = harness.make(defaults: defaults)
        bootstrap.retry()
        bootstrap.retry()
        guard case .failed(let failure) = bootstrap.state else {
            Issue.record("expected the failed state")
            return
        }
        #expect(failure == locked)
        #expect(bootstrap.retryCount == 2)
        #expect(harness.logged == [diskFull, locked, locked])
        #expect(harness.sessions == 0)
    }

    @Test func retryRecoversThroughPrepareAndReloadsTheProfile() throws {
        let harness = Harness([.failure(diskFull), .success(try memory())])
        // Like the Debug seed: write the caregiver name to defaults while preparing the store.
        harness.prepare = { _, defaults in defaults.set("Alex", forKey: LocalProfileStore.nameStorageKey) }
        let bootstrap = harness.make(defaults: defaults)
        let staleProfile = bootstrap.profile
        #expect(staleProfile.name == nil)

        bootstrap.retry()
        let session = try #require(bootstrap.session)
        #expect(bootstrap.profile !== staleProfile)
        #expect(bootstrap.profile.name == "Alex")
        #expect(session.profile === bootstrap.profile)
        #expect((harness.opens, harness.prepares, harness.sessions) == (2, 1, 1))
        #expect(harness.logged == [diskFull])
    }

    @Test func retryDoesNothingOnceReady() throws {
        let harness = Harness([.success(try memory())])
        let bootstrap = harness.make(defaults: defaults)
        let session = try #require(bootstrap.session)
        bootstrap.retry()
        #expect(bootstrap.session === session)
        #expect((harness.opens, harness.sessions) == (1, 1))
        #expect(bootstrap.retryCount == 0)
    }
}
