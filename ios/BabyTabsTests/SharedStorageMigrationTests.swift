import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// SWF-73: the sandbox store moves into the App Group by copy–stage–promote, never losing data and
/// never touching the legacy files until the group copy has opened.
@MainActor
struct SharedStorageMigrationTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "shared-storage-\(UUID().uuidString)")
    private var legacy: URL { root.appending(path: "sandbox/Library/Application Support") }
    private var group: URL { root.appending(path: "group") }
    private var groupDirectory: URL { SharedStorage.applicationSupport(in: group) }
    private let files = FileManager.default

    private func exists(_ url: URL, _ name: String) -> Bool { files.fileExists(atPath: url.appending(path: name).path) }

    /// A legacy store with one household and baby; the container stays open so its WAL is not
    /// checkpointed, like an app killed mid-session.
    private func makeLegacyStore(babyName: String = "Freja") throws -> ModelContainer {
        try files.createDirectory(at: legacy, withIntermediateDirectories: true)
        let container = try LocalModelContainer.make(url: legacy.appending(path: SharedStorage.storeName))
        let store = LocalStore(container: container)
        _ = try store.createHousehold()
        _ = try store.addBaby(name: babyName, birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage)
        return container
    }

    private func babyNames(_ container: ModelContainer) throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<StoredBaby>()).map(\.name)
    }

    private func open(
        _ open: (URL) -> Result<ModelContainer, StorageOpenError> = { LocalModelContainer.open(url: $0) },
        fileManager: FileManager = .default
    ) -> Result<ModelContainer, StorageOpenError> {
        SharedStorage.openStore(groupContainer: group, legacyDirectory: legacy, fileManager: fileManager, open: open)
    }

    @Test func freshInstallOpensAnEmptyGroupStore() throws {
        let container = try open().get()
        #expect(try babyNames(container).isEmpty)
        #expect(exists(groupDirectory, SharedStorage.storeName))
        #expect(!exists(legacy, SharedStorage.storeName))
    }

    @Test func legacyStoreWithWALMigratesEveryWriteAndRemovesTheOriginal() throws {
        let legacyContainer = try makeLegacyStore()
        #expect(exists(legacy, "default.store-wal"), "precondition: the write sits in the WAL")
        var openedURLs: [URL] = []
        let container = try withExtendedLifetime(legacyContainer) {
            try open({
                openedURLs.append($0)
                return LocalModelContainer.open(url: $0)
            }).get()
        }

        #expect(openedURLs == [groupDirectory.appending(path: SharedStorage.storeName)])
        #expect(try babyNames(container) == ["Freja"])
        #expect(exists(groupDirectory, SharedStorage.sentinelName))
        #expect(!exists(groupDirectory, SharedStorage.stagingName))
        for suffix in SharedStorage.sidecarSuffixes {
            #expect(!exists(legacy, SharedStorage.storeName + suffix), "legacy \(suffix) removed")
        }
    }

    @Test func alreadyMigratedOpensTheGroupStoreWithoutCopyingAgain() throws {
        _ = try makeLegacyStore(babyName: "Freja")
        _ = try open().get()
        // A legacy store that reappears (a failed cleanup) never replaces the group copy.
        _ = try makeLegacyStore(babyName: "Rowan")
        let container = try open().get()
        #expect(try babyNames(container) == ["Freja"])
        #expect(!exists(legacy, SharedStorage.storeName), "cleanup retried")
    }

    @Test func groupStoreWithoutLegacyOpensDirectly() throws {
        try files.createDirectory(at: groupDirectory, withIntermediateDirectories: true)
        let seeded = try LocalModelContainer.make(url: groupDirectory.appending(path: SharedStorage.storeName))
        _ = try LocalStore(container: seeded).createHousehold()
        let container = try open().get()
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<StoredHousehold>()) == 1)
    }

    @Test func failedOpenLeavesTheLegacyStoreIntactAndRetriesCleanly() throws {
        let legacyContainer = try makeLegacyStore()
        let before = try legacyBytes()
        let locked = StorageOpenError(category: .fileProtection, diagnosticCode: "NSPOSIXErrorDomain (13)")
        let failed = open { _ in .failure(locked) }
        #expect(failed.error == locked)
        #expect(try legacyBytes() == before, "legacy files untouched")
        _ = withExtendedLifetime(legacyContainer) { true }
        #expect(!exists(groupDirectory, SharedStorage.sentinelName))
        #expect(!exists(groupDirectory, SharedStorage.storeName))
        #expect(!exists(groupDirectory, SharedStorage.stagingName))

        // Try again: the migration completes.
        let container = try open().get()
        #expect(try babyNames(container) == ["Freja"])
    }

    @Test func diskFullDuringCopyLeavesTheLegacyStoreIntact() throws {
        let legacyContainer = try makeLegacyStore()
        let before = try legacyBytes()
        let full = FailingCopyFileManager(error: POSIXError(.ENOSPC))
        let failed = open(fileManager: full)
        #expect(failed.error?.category == .diskFull)
        #expect(try legacyBytes() == before)
        _ = withExtendedLifetime(legacyContainer) { true }
        #expect(!exists(groupDirectory, SharedStorage.stagingName))
        #expect(!exists(groupDirectory, SharedStorage.storeName))
        #expect(try babyNames(try open().get()) == ["Freja"])
    }

    @Test func interruptedStagingIsDiscardedBeforeMigrating() throws {
        _ = try makeLegacyStore()
        // A crash mid-migration: a staged half copy and a promoted store without the sentinel.
        let staging = groupDirectory.appending(path: SharedStorage.stagingName)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data("partial".utf8).write(to: staging.appending(path: SharedStorage.storeName))
        try Data("partial".utf8).write(to: groupDirectory.appending(path: SharedStorage.storeName))

        let container = try open().get()
        #expect(try babyNames(container) == ["Freja"])
        #expect(!exists(groupDirectory, SharedStorage.stagingName))
    }

    @Test func missingGroupContainerFailsInsteadOfCreatingAnIsolatedStore() throws {
        _ = try makeLegacyStore()
        let result = SharedStorage.openStore(groupContainer: nil, legacyDirectory: legacy)
        #expect(result.error == SharedStorage.missingContainer)
        #expect(result.error?.category == .fileProtection)
        #expect(exists(legacy, SharedStorage.storeName))
    }

    private func legacyBytes() throws -> [String: Data] {
        var bytes: [String: Data] = [:]
        // `-shm` is SQLite's shared-memory index, rewritten by the open legacy connection itself.
        for suffix in ["", "-wal"] where exists(legacy, SharedStorage.storeName + suffix) {
            bytes[suffix] = try Data(contentsOf: legacy.appending(path: SharedStorage.storeName + suffix))
        }
        return bytes
    }
}

/// Fails every copy, like a full disk or a locked file.
private final class FailingCopyFileManager: FileManager {
    let error: any Error
    init(error: any Error) { self.error = error }
    override func copyItem(at srcURL: URL, to dstURL: URL) throws { throw error }
}

extension Result {
    fileprivate var error: Failure? {
        if case .failure(let failure) = self { failure } else { nil }
    }
}

/// SWF-73: the `babytabs-*` settings move into the shared suite once, and Debug launch arguments
/// still reach it.
@MainActor
struct SharedDefaultsMigrationTests {
    private let suiteName = "shared-defaults-\(UUID().uuidString)"
    private var shared: UserDefaults { UserDefaults(suiteName: suiteName)! }

    @Test func copiesEveryBabytabsKeyOnce() {
        let baby = UUID()
        let legacy: [String: Any] = [
            TodayStore.selectedBabyKey: baby.uuidString,
            LocalStore.selectedHouseholdKey: "household",
            LanguageSetting.storageKey: "en",
            LocalProfileStore.napPredictionStorageKey: false,
            LocalProfileStore.followDeviceTimeZoneKey: true,
            LocalProfileStore.planNapsKey(baby): 2,
            "unrelated-key": "skip",
        ]
        SharedStorage.migrateDefaults(from: legacy, to: shared, sharedDomain: suiteName)
        #expect(shared.string(forKey: TodayStore.selectedBabyKey) == baby.uuidString)
        #expect(shared.string(forKey: LocalStore.selectedHouseholdKey) == "household")
        #expect(LanguageSetting(defaults: shared).code == "en")
        let profile = LocalProfileStore(defaults: shared)
        #expect(profile.showsNapPrediction == false)
        #expect(profile.followsDeviceTimeZone)
        #expect(profile.planOverrides(for: baby, nightWindow: .default).napCount == 2)
        #expect(shared.object(forKey: "unrelated-key") == nil)
        #expect(shared.bool(forKey: SharedStorage.defaultsSentinelKey))

        // Once only: a later change to the old domain never comes back over the shared value.
        shared.set("sv", forKey: LanguageSetting.storageKey)
        SharedStorage.migrateDefaults(
            from: [LanguageSetting.storageKey: "en"], to: shared, sharedDomain: suiteName)
        #expect(shared.string(forKey: LanguageSetting.storageKey) == "sv")
    }

    @Test func neverOverwritesANewerSharedValue() {
        shared.set("sv", forKey: LanguageSetting.storageKey)
        SharedStorage.migrateDefaults(
            from: [LanguageSetting.storageKey: "en", LocalProfileStore.nameStorageKey: "Alex"], to: shared,
            sharedDomain: suiteName)
        #expect(shared.string(forKey: LanguageSetting.storageKey) == "sv")
        #expect(shared.string(forKey: LocalProfileStore.nameStorageKey) == "Alex")
    }

    @Test func launchArgumentsReachTheSharedSuiteAndPersist() {
        SharedStorage.applyLaunchArguments(
            [
                LanguageSetting.storageKey: "en", LocalProfileStore.followDeviceTimeZoneKey: false,
                LocalProfileStore.napPredictionStorageKey: false, "babytabs-night-mode": true,
                "unrelated-key": "skip",
            ], to: shared)
        #expect(LanguageSetting(defaults: shared).code == "en")
        #expect(LocalProfileStore(defaults: shared).showsNapPrediction == false)
        #expect(LocalProfileStore(defaults: shared).nightMode.manual)
        #expect(shared.object(forKey: "unrelated-key") == nil)
        // Relaunched without the argument: the value stays (persistence tests omit `-babytabs-locale`).
        SharedStorage.applyLaunchArguments([:], to: shared)
        #expect(LanguageSetting(defaults: UserDefaults(suiteName: suiteName)!).code == "en")
    }
}
