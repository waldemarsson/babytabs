import BabyTabsCore
import CloudKit
import Foundation
import Testing

@testable import BabyTabs

/// SWF-183 AC13–AC17: who Settings › Caregivers lists, and whether iCloud has everything.
@MainActor
struct CaregiversTests {
    private let now = try! Date("2026-07-15T08:00:00Z", strategy: .iso8601)

    @Test func ownerSeesYouThenTheRest() {
        let sharing = SharingSummary(others: [
            .init(name: "Mika", role: .member), .init(name: "sam@example.com", role: .invited),
        ])
        #expect(
            Caregiver.list(you: "Alex", sharing: sharing) == [
                Caregiver(name: "Alex", role: .you), Caregiver(name: "Mika", role: .member),
                Caregiver(name: "sam@example.com", role: .invited),
            ])
    }

    @Test func someoneWhoJoinedSeesTheOwnerNext() {
        let sharing = SharingSummary(others: [.init(name: "Sam", role: .member), .init(name: "Alex", role: .owner)])
        #expect(
            Caregiver.list(you: "Mika", sharing: sharing) == [
                Caregiver(name: "Mika", role: .you), Caregiver(name: "Alex", role: .owner),
                Caregiver(name: "Sam", role: .member),
            ])
    }

    @Test func withoutICloudOnlyYou() async throws {
        #expect(Caregiver.list(you: "Alex", sharing: nil) == [Caregiver(name: "Alex", role: .you)])
        let env = try LocalTestEnv(caregiverName: "Alex", now: { now })
        _ = try env.seedBaby()
        let store = SettingsStore(session: env.session)
        await store.load()
        await store.loadSharing()
        #expect(store.caregivers == [Caregiver(name: "Alex", role: .you)])
        #expect(!store.hasInvited)
    }

    @Test func aShareSaysWhoOwnsItAndWhoHasAccepted() {
        #expect(SharingSummary.role(.owner, .accepted) == .owner)
        #expect(SharingSummary.role(.privateUser, .accepted) == .member)
        #expect(SharingSummary.role(.privateUser, .pending) == .invited)
        #expect(SharingSummary.role(.privateUser, .unknown) == .invited)
        #expect(SharingSummary.role(.privateUser, .removed) == nil)
    }

    /// `CKShare` lists its owner, who is already the page's "You".
    @Test func theOwnerIsNotListedTwice() {
        let share = CKShare(recordZoneID: CKRecordZone.ID(zoneName: "household-test"))
        #expect(SharingSummary(share: share, isOwner: true).others.isEmpty)
    }

    /// An invitation by link has no name until someone opens it: not a row, but the household is shared.
    @Test func aNamelessInvitationIsNoRow() {
        let sharing = SharingSummary(others: [.init(name: nil, role: .invited)])
        #expect(Caregiver.list(you: "Alex", sharing: sharing).map(\.name) == ["Alex"])
    }

    @Test func unsentChangesFollowTheQueue() async throws {
        let peer = try await SyncPeer("Alex", cloud: InMemoryCloud(), now: now)
        let baby = try peer.env.seedBaby()
        await peer.sync()
        #expect(!peer.manager.hasUnsentChanges)

        peer.offline = true
        _ = try peer.store.logBottle(babyId: baby.id, amountMl: 80)
        await peer.sync()
        #expect(peer.manager.hasUnsentChanges)

        peer.offline = false
        await peer.sync()
        #expect(!peer.manager.hasUnsentChanges)
    }

    @Test func aFailedConnectionIsNotUpToDateUntilTheNextSync() async throws {
        let peer = try await SyncPeer("Alex", cloud: InMemoryCloud(), now: now)
        _ = try peer.env.seedBaby()
        await peer.sync()
        #expect(!peer.manager.isUnreachable)
        peer.privateTransport.fetchError = CKError(.networkUnavailable)
        await peer.sync()
        #expect(peer.manager.status == .available)
        #expect(peer.manager.isUnreachable)
        // One record's problem isn't the connection's.
        peer.privateTransport.fetchError = CKError(.serverRejectedRequest)
        await peer.sync()
        #expect(!peer.manager.isUnreachable)
    }
}
