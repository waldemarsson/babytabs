import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

@MainActor
struct LocalModelsTests {
    private func instant(_ iso: String) -> Date {
        try! Date(iso, strategy: .iso8601)
    }

    @Test func inMemoryContainerPersistsAllModelsIncludingTombstonesAndCloudKitMetadata() throws {
        let container = try LocalModelContainer.make(inMemory: true)
        let context = ModelContext(container)

        let createdAt = instant("2026-07-01T10:00:00Z")
        let updatedAt = instant("2026-07-01T11:00:00Z")
        let deletedAt = instant("2026-07-01T12:00:00Z")
        let ckBytes = Data([0x01, 0x02, 0x03, 0x04])

        let household = StoredHousehold(
            createdAt: createdAt,
            updatedAt: updatedAt,
            zoneScope: "shared",
            zoneName: "household-zone",
            zoneOwnerName: "_owner123",
            ckSystemFields: ckBytes
        )
        #expect(household.preferences == .default)

        let baby = StoredBaby(
            householdId: household.id,
            name: "Astrid",
            birthDate: "2026-06-15",
            dueDate: "2026-06-20",
            avatarColor: AvatarColor.sage.rawValue,
            createdAt: createdAt,
            updatedAt: updatedAt,
            ckSystemFields: ckBytes
        )
        let event = StoredEvent(
            babyId: baby.id,
            type: "vitamind",
            startTime: createdAt,
            endTime: createdAt,
            createdAt: createdAt,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            notes: "5 drops",
            loggedByName: "Martin",
            eventDate: "2026-07-01",
            dataJSON: #"{"drops":5}"#,
            ckSystemFields: ckBytes
        )
        let leap = StoredLeapMark(
            babyId: baby.id,
            leapNumber: 2,
            mark: LeapMark.completed.rawValue,
            markedAt: createdAt,
            markedByName: "Martin",
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            ckSystemFields: ckBytes
        )

        context.insert(household)
        context.insert(baby)
        context.insert(event)
        context.insert(leap)
        try context.save()

        let fresh = ModelContext(container)
        let fetchedHousehold = try #require(try fresh.fetch(FetchDescriptor<StoredHousehold>()).first)
        #expect(fetchedHousehold.id == household.id)
        #expect(fetchedHousehold.preferences == .default)
        #expect(fetchedHousehold.zoneScope == "shared")
        #expect(fetchedHousehold.zoneName == "household-zone")
        #expect(fetchedHousehold.zoneOwnerName == "_owner123")
        #expect(fetchedHousehold.ckSystemFields == ckBytes)
        #expect(fetchedHousehold.deletedAt == nil)

        let fetchedBaby = try #require(try fresh.fetch(FetchDescriptor<StoredBaby>()).first)
        #expect(fetchedBaby.householdId == household.id)
        #expect(fetchedBaby.name == "Astrid")
        #expect(fetchedBaby.dueDate == "2026-06-20")
        #expect(fetchedBaby.ckSystemFields == ckBytes)

        let fetchedEvent = try #require(try fresh.fetch(FetchDescriptor<StoredEvent>()).first)
        #expect(fetchedEvent.babyId == baby.id)
        #expect(fetchedEvent.type == "vitamind")
        #expect(fetchedEvent.eventDate == "2026-07-01")
        #expect(fetchedEvent.deletedAt == deletedAt)
        #expect(fetchedEvent.loggedByName == "Martin")
        #expect(fetchedEvent.ckSystemFields == ckBytes)

        let fetchedLeap = try #require(try fresh.fetch(FetchDescriptor<StoredLeapMark>()).first)
        #expect(fetchedLeap.babyId == baby.id)
        #expect(fetchedLeap.leapNumber == 2)
        #expect(fetchedLeap.mark == "completed")
        #expect(fetchedLeap.deletedAt == deletedAt)
        #expect(fetchedLeap.ckSystemFields == ckBytes)
    }

    @Test func onDiskContainerReloadsPersistedRecordsAcrossInstances() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "babytabs-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("babytabs.store")
        let householdId = UUID()
        let babyId = UUID()

        do {
            let writer = try LocalModelContainer.make(url: storeURL)
            let context = ModelContext(writer)
            context.insert(StoredHousehold(id: householdId, zoneName: "zone-1"))
            context.insert(
                StoredBaby(
                    id: babyId, householdId: householdId, name: "Sigrid", birthDate: "2026-05-01", avatarColor: "peach")
            )
            try context.save()
        }

        let reader = try LocalModelContainer.make(url: storeURL)
        let readContext = ModelContext(reader)
        let households = try readContext.fetch(FetchDescriptor<StoredHousehold>())
        let babies = try readContext.fetch(FetchDescriptor<StoredBaby>())
        #expect(households.count == 1)
        #expect(households.first?.id == householdId)
        #expect(households.first?.zoneName == "zone-1")
        #expect(babies.count == 1)
        #expect(babies.first?.id == babyId)
        #expect(babies.first?.name == "Sigrid")
    }

    @Test func localProfileStoreTrimsPersistsAndClearsNameAlongsideLanguage() {
        let suite = "LocalProfileStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalProfileStore(defaults: defaults, preferredLanguages: ["sv-SE"])
        #expect(store.name == nil)
        #expect(store.language.code == "sv")

        store.setName("  Martin  ")
        store.language.setLanguage("en")
        #expect(store.name == "Martin")
        #expect(store.language.code == "en")

        let reloaded = LocalProfileStore(defaults: defaults)
        #expect(reloaded.name == "Martin")
        #expect(reloaded.language.code == "en")

        reloaded.setName("   \n\t  ")
        #expect(reloaded.name == nil)
        #expect(LocalProfileStore(defaults: defaults).name == nil)
    }

    /// AC9: Ultra-Dim is off with a 22:00–06:00 schedule by default and kept on this iPhone.
    @Test func nightModeIsOffByDefaultAndStoredOnThisDevice() {
        let suite = "LocalProfileStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalProfileStore(defaults: defaults)
        #expect(store.nightMode == NightModeSettings(manual: false, scheduled: false, fromMinute: 1320, toMinute: 360))
        let changed = NightModeSettings(
            manual: true, scheduled: true, usesCustomSchedule: true, fromMinute: 21 * 60, toMinute: 7 * 60)
        store.setNightMode(changed)
        #expect(LocalProfileStore(defaults: defaults).nightMode == changed)
        var following = changed
        following.usesCustomSchedule = false
        store.setNightMode(following)
        #expect(LocalProfileStore(defaults: defaults).nightMode == following)
    }

    /// SWF-114 Q3: times saved before the follow-the-baby switch stay custom only if someone chose them.
    @Test(arguments: [(nil, nil, false), (22 * 60, 6 * 60, false), (21 * 60, 7 * 60, true)] as [(Int?, Int?, Bool)])
    func nightModeMigratesSavedTimes(from: Int?, to: Int?, custom: Bool) {
        let suite = "LocalProfileStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: LocalProfileStore.nightModeScheduleStorageKey)
        if let from, let to {
            defaults.set(from, forKey: LocalProfileStore.nightModeFromStorageKey)
            defaults.set(to, forKey: LocalProfileStore.nightModeToStorageKey)
        }
        let mode = LocalProfileStore(defaults: defaults).nightMode
        #expect(mode.scheduled)
        #expect(mode.usesCustomSchedule == custom)
        #expect(mode.fromMinute == from ?? 22 * 60 && mode.toMinute == to ?? 6 * 60)
    }

    @Test func napPredictionIsOnByDefaultAndStoredOnThisDevice() {
        let suite = "LocalProfileStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalProfileStore(defaults: defaults)
        #expect(store.showsNapPrediction)
        store.setShowsNapPrediction(false)
        #expect(!store.showsNapPrediction)
        #expect(defaults.object(forKey: LocalProfileStore.napPredictionStorageKey) as? Bool == false)
        #expect(!LocalProfileStore(defaults: defaults).showsNapPrediction)
        store.setShowsNapPrediction(true)
        #expect(LocalProfileStore(defaults: defaults).showsNapPrediction)
    }

    /// SWF-71 AC7: "Follow device timezone" is off by default and stored on this iPhone.
    @Test func followDeviceTimeZoneIsOffByDefaultAndStoredOnThisDevice() {
        let suite = "LocalProfileStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalProfileStore(defaults: defaults)
        #expect(!store.followsDeviceTimeZone)
        var changes = 0
        store.onTimeZoneChange = { changes += 1 }
        store.setFollowsDeviceTimeZone(true)
        #expect(store.followsDeviceTimeZone && changes == 1)
        #expect(LocalProfileStore(defaults: defaults).followsDeviceTimeZone)
        store.setFollowsDeviceTimeZone(false)
        #expect(!LocalProfileStore(defaults: defaults).followsDeviceTimeZone && changes == 2)
    }

    /// SWF-69 AC1: every reminder is off on a fresh install; the choices stay on this iPhone.
    @Test func remindersAreOffByDefaultAndStoredOnThisDevice() {
        let suite = "LocalProfileStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LocalProfileStore(defaults: defaults)
        #expect(store.reminders == ReminderSettings())
        #expect(!store.reminders.anyOn && store.reminders.napLeadMinutes == 20 && store.reminders.vitaminDMinute == 540)
        var changes = 0
        store.onReminderInputsChange = { changes += 1 }
        let changed = ReminderSettings(
            napHeadsUp: true, napLeadMinutes: 30, bedtime: true, vitaminD: true, vitaminDMinute: 8 * 60 + 15)
        store.setReminders(changed)
        store.setShowsNapPrediction(false)
        #expect(changes == 2)
        #expect(LocalProfileStore(defaults: defaults).reminders == changed)
    }
}
