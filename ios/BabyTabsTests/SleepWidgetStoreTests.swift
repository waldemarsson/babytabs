import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SleepWidgetStoreTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "babytabs-widget-store-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func openWidgetStoreFailsWithoutContainer() {
        let result = SharedStorage.openWidgetStore(groupContainer: nil)
        guard case .failure(let error) = result else {
            Issue.record("Expected failure without container")
            return
        }
        #expect(error == SharedStorage.missingContainer)
    }

    @Test func openWidgetStoreFailsWhenStoreFileIsAbsentWithoutCreatingIt() throws {
        let groupDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: groupDir) }

        var openCalled = false
        let result = SharedStorage.openWidgetStore(groupContainer: groupDir) { url in
            openCalled = true
            return LocalModelContainer.open(url: url)
        }
        guard case .failure(let error) = result else {
            Issue.record("Expected failure when store file is missing")
            return
        }
        #expect(error == SharedStorage.missingWidgetStore)
        #expect(openCalled == false)
    }

    @Test func openWidgetStoreOpensExistingStoreDirectly() throws {
        let groupDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: groupDir) }

        let appSupport = SharedStorage.applicationSupport(in: groupDir)
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        let storeURL = appSupport.appending(path: SharedStorage.storeName)
        let seededContainer = try LocalModelContainer.make(url: storeURL)
        let seededStore = LocalStore(container: seededContainer)
        _ = try seededStore.createHousehold()
        let baby = try seededStore.addBaby(name: "Freja", birthDate: "2026-06-01", avatarColor: .sage)

        let opened = try SharedStorage.openWidgetStore(groupContainer: groupDir).get()
        let widgetStore = LocalStore(container: opened)
        #expect(try widgetStore.household()?.babies.first?.id == baby.id)
    }

    @Test func pendingSyncQueueDeduplicatesAndClearsOnDrain() {
        let defaults = UserDefaults(suiteName: "babytabs-pending-\(UUID().uuidString)")!
        let first = UUID()
        let second = UUID()

        SharedStorage.enqueueWidgetPendingSync(eventId: first, defaults: defaults)
        SharedStorage.enqueueWidgetPendingSync(eventId: second, defaults: defaults)
        SharedStorage.enqueueWidgetPendingSync(eventId: first, defaults: defaults)

        #expect(SharedStorage.drainWidgetPendingSync(defaults: defaults) == [first, second])
        #expect(SharedStorage.drainWidgetPendingSync(defaults: defaults).isEmpty)
    }

    @Test func rollbackMakesCrossProcessStyleWriteVisibleToMainSession() async throws {
        let groupDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: groupDir) }

        let appSupport = SharedStorage.applicationSupport(in: groupDir)
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        let storeURL = appSupport.appending(path: SharedStorage.storeName)

        let fixedNow = APIDate.parse("2026-12-11T10:00:00Z")!
        let defaults = UserDefaults(suiteName: "babytabs-xproc-\(UUID().uuidString)")!
        let profile = LocalProfileStore(defaults: defaults)
        profile.setName("Alex")

        // Main app opens container and caches baby/today state in its ModelContext.
        let mainContainer = try LocalModelContainer.make(url: storeURL)
        let mainStore = LocalStore(container: mainContainer, profile: profile, now: { fixedNow })
        let mainSession = AppSession(store: mainStore, profile: profile)
        _ = try mainStore.createHousehold()
        let baby = try mainStore.addBaby(name: "Freja", birthDate: "2026-06-01", avatarColor: .sage)
        #expect(try mainStore.today(babyId: baby.id).lastSleep == nil)

        // Separate ModelContainer simulates BabyTabsWidgets writing directly to the SQLite file.
        let widgetContainer = try LocalModelContainer.make(url: storeURL)
        let widgetStore = LocalStore(container: widgetContainer, profile: profile, now: { fixedNow })
        let result = await SleepWidgetActions.toggle(
            babyId: baby.id.uuidString,
            stopEventId: nil,
            store: widgetStore,
            defaults: defaults,
            endLiveActivity: { _ in },
            postNotification: {},
            reload: {}
        )
        guard case .started(let eventId) = result else {
            Issue.record("Expected started sleep, got \(result)")
            return
        }

        let drained = await mainSession.reconcileWidgetWrites()
        #expect(drained == [eventId])
        let lastSleep = try mainStore.today(babyId: baby.id).lastSleep
        #expect(lastSleep?.isActive == true)
        #expect(lastSleep?.eventId == eventId.uuidString.lowercased())
    }
}
