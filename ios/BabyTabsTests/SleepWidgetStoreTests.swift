import BabyTabsCore
import Foundation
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

    @Test func pendingSyncQueueDeduplicatesAndReadsOlderVersionsEventIds() {
        let defaults = UserDefaults(suiteName: "babytabs-pending-\(UUID().uuidString)")!
        let older = UUID().uuidString.lowercased()
        defaults.set([older], forKey: SharedStorage.pendingSyncKey)

        SharedStorage.enqueuePendingSync(["baby-1", "event-\(older)", "baby-1"], defaults: defaults)
        SharedStorage.enqueuePendingSync(["household-1", "baby-1"], defaults: defaults)
        #expect(SharedStorage.pendingSync(defaults: defaults) == ["event-\(older)", "baby-1", "household-1"])

        SharedStorage.setPendingSync([], defaults: defaults)
        #expect(defaults.object(forKey: SharedStorage.pendingSyncKey) == nil)
    }
}
