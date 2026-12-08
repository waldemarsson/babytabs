import CloudKit
import Foundation
import SwiftData
import Testing
@testable import BabyTabs

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

/// AC4: accepting, leaving and losing a shared household.
@MainActor
struct CloudSharingTests {
    private let now = instant("2026-07-15T08:00:00Z")

    /// Owner "Alex" with a baby and a logged bottle, shared with "Sam" (not yet accepted).
    private func ownerWithShare(_ cloud: InMemoryCloud) async throws -> (owner: SyncPeer, zoneID: CKRecordZone.ID) {
        let owner = try await SyncPeer("Alex", cloud: cloud, now: now)
        let baby = try owner.env.seedBaby(name: "Shared Baby")
        _ = try owner.store.logBottle(babyId: baby.id, amountMl: 80)
        await owner.sync()
        let household = try owner.activeHousehold()
        cloud.share(zone: household.zoneName, with: "Sam")
        return (owner, CloudRecordMapper.zoneID(for: household))
    }

    @Test func acceptingWithAnEmptyOwnHouseholdSwitchesAtOnce() async throws {
        let cloud = InMemoryCloud()
        let (owner, zoneID) = try await ownerWithShare(cloud)
        let sam = try await SyncPeer("Sam", cloud: cloud, now: now)
        let empty = try sam.store.createHousehold()
        await sam.sync()

        await sam.manager.handleAcceptedShare(zoneID: zoneID)

        #expect(sam.manager.pendingShareSwitch == nil)
        #expect(try sam.store.household()?.id == owner.store.household()?.id)
        #expect(try sam.store.household()?.babies.map(\.name) == ["Shared Baby"])
        // The empty household is gone from the device and from iCloud.
        #expect(try sam.store.context.fetch(FetchDescriptor<StoredHousehold>()).map(\.id) == [owner.activeHousehold().id])
        await sam.sync()
        #expect(!cloud.hasZone("household-\(empty.id.uuidString.lowercased())"))
    }

    @Test func acceptingWithOwnBabiesAsksFirstAndKeepsThem() async throws {
        let cloud = InMemoryCloud()
        let (owner, zoneID) = try await ownerWithShare(cloud)
        let sam = try await SyncPeer("Sam", cloud: cloud, now: now)
        let ownBaby = try sam.env.seedBaby(name: "Own Baby")
        let ownHousehold = try sam.activeHousehold().id

        await sam.manager.handleAcceptedShare(zoneID: zoneID)

        // Nothing switches until the user confirms.
        let sharedId = try owner.activeHousehold().id
        #expect(sam.manager.pendingShareSwitch == sharedId)
        #expect(try sam.store.household()?.id == ownHousehold)

        sam.manager.confirmShareSwitch()
        #expect(sam.manager.pendingShareSwitch == nil)
        #expect(try sam.store.household()?.id == sharedId)
        // The own household and its baby are still on the device.
        #expect(try sam.store.context.fetch(FetchDescriptor<StoredBaby>()).contains { $0.id == ownBaby.id && $0.deletedAt == nil })
    }

    @Test func decliningTheSwitchStaysOnTheOwnHousehold() async throws {
        let cloud = InMemoryCloud()
        let (_, zoneID) = try await ownerWithShare(cloud)
        let sam = try await SyncPeer("Sam", cloud: cloud, now: now)
        _ = try sam.env.seedBaby(name: "Own Baby")
        let ownHousehold = try sam.activeHousehold().id

        await sam.manager.handleAcceptedShare(zoneID: zoneID)
        sam.manager.declineShareSwitch()

        #expect(sam.manager.pendingShareSwitch == nil)
        #expect(try sam.store.household()?.id == ownHousehold)
    }

    @Test func participantLeavingKeepsTheOwnersData() async throws {
        let cloud = InMemoryCloud()
        let (owner, zoneID) = try await ownerWithShare(cloud)
        let sam = try await SyncPeer("Sam", cloud: cloud, now: now)
        await sam.manager.handleAcceptedShare(zoneID: zoneID)
        let recordsBefore = cloud.recordCount(zone: zoneID.zoneName)

        sam.manager.leaveSharedHousehold()
        await sam.sync()

        #expect(try sam.store.household() == nil)
        #expect(try sam.store.context.fetch(FetchDescriptor<StoredEvent>()).isEmpty)
        #expect(!cloud.participants(zone: zoneID.zoneName).contains("Sam"))
        #expect(cloud.recordCount(zone: zoneID.zoneName) == recordsBefore)
        await owner.sync()
        #expect(try owner.store.household()?.babies.map(\.name) == ["Shared Baby"])
        #expect(try owner.store.context.fetch(FetchDescriptor<StoredEvent>()).count == 1)
    }

    @Test func sessionRoutesToOnboardingAfterLeaving() async throws {
        let cloud = InMemoryCloud()
        let (_, zoneID) = try await ownerWithShare(cloud)
        let env = try LocalTestEnv(caregiverName: "Sam", now: { instant("2026-07-15T08:00:00Z") })
        let manager = CloudSyncManager(
            store: env.store,
            transports: [
                .private: InMemoryCloudTransport(cloud: cloud, peer: "Sam", scope: .private),
                .shared: InMemoryCloudTransport(cloud: cloud, peer: "Sam", scope: .shared),
            ],
            accountStatus: { .available }
        )
        let session = AppSession(store: env.store, profile: env.profile, sync: manager)
        await session.start()

        await manager.handleAcceptedShare(zoneID: zoneID)
        #expect(session.screen == .home)
        #expect(session.isSharedHousehold)
        #expect(session.syncGeneration > 0)

        session.leaveSharedHousehold()
        #expect(session.screen == .addBaby)
        #expect(!session.isSharedHousehold)
    }

    @Test func ownerRemovingTheCaregiverClearsTheirCopy() async throws {
        let cloud = InMemoryCloud()
        let (_, zoneID) = try await ownerWithShare(cloud)
        let sam = try await SyncPeer("Sam", cloud: cloud, now: now)
        await sam.manager.handleAcceptedShare(zoneID: zoneID)
        #expect(try sam.store.household() != nil)

        cloud.removeParticipant("Sam", zone: zoneID.zoneName)
        await sam.sync()

        #expect(sam.manager.sharedHouseholdRemoved)
        #expect(try sam.store.household() == nil)
        #expect(try sam.store.context.fetch(FetchDescriptor<StoredBaby>()).isEmpty)
    }

    @Test func ownerDeletingTheHouseholdRemovesItForCaregivers() async throws {
        let cloud = InMemoryCloud()
        let (owner, zoneID) = try await ownerWithShare(cloud)
        let sam = try await SyncPeer("Sam", cloud: cloud, now: now)
        await sam.manager.handleAcceptedShare(zoneID: zoneID)

        try owner.store.deleteHousehold()
        await owner.sync()
        await sam.sync()

        #expect(!cloud.hasZone(zoneID.zoneName))
        #expect(sam.manager.sharedHouseholdRemoved)
        #expect(try sam.store.household() == nil)
    }

    @Test func ownerDeleteWarningSaysCaregiversLoseAccess() {
        let warning = String(localized: SettingsStore.ownerDeleteWarning)
        #expect(warning.contains("everyone you shared it with loses access immediately"))
        #expect(warning.contains("can’t pass the household to another caregiver"))
    }
}
