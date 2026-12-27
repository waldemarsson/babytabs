import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// SWF-198: joining from a tapped or pasted link, what is shown meanwhile and when it fails, and moving
/// between the households on one iPhone.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HouseholdJoiningTests {
    private let now = try! Date("2026-07-15T08:00:00Z", strategy: .iso8601)
    private let link = "https://www.icloud.com/share/0abc#BabyTabs_household"
    private let cloud = InMemoryCloud()

    /// "Sam"'s iPhone as the app builds it. `launch` again is a restart.
    @MainActor
    private final class Phone {
        let cloud: InMemoryCloud
        let env: LocalTestEnv
        var status = CKAccountStatus.available
        var invite: Result<HouseholdInvite, any Error> = .failure(CKError(.internalError))
        var opensLinks = true
        var opened: [URL] = []
        private(set) var sync: CloudSyncManager!
        private(set) var session: AppSession!
        private(set) var shared: InMemoryCloudTransport!
        /// Every screen the session showed, without repeats.
        private(set) var screens: [Screen] = []

        init(_ cloud: InMemoryCloud, name: String? = "Sam", now: Date) throws {
            self.cloud = cloud
            env = try LocalTestEnv(caregiverName: name, now: { now })
            build()
        }

        func build(iCloudCheckLimit: Duration = .seconds(10), isOnline: Bool = true) {
            shared = InMemoryCloudTransport(cloud: cloud, peer: "Sam", scope: .shared)
            let store = LocalStore(container: env.container, profile: env.profile, now: env.store.now)
            sync = CloudSyncManager(
                store: store,
                transports: [
                    .private: InMemoryCloudTransport(cloud: cloud, peer: "Sam", scope: .private), .shared: shared,
                ],
                fetchInvite: { [unowned self] _ in try invite.get() },
                openLink: { [unowned self] url in
                    opened.append(url)
                    return opensLinks
                },
                accountStatus: { [unowned self] in status })
            session = AppSession(
                store: store, profile: env.profile, sync: sync, iCloudCheckLimit: iCloudCheckLimit,
                isOnline: { isOnline })
            let refresh = sync.onJoinChange
            sync.onJoinChange = { [unowned self] in
                refresh()
                if screens.last != session.screen { screens.append(session.screen) }
            }
        }

        func start() async {
            await session.start()
            screens = [session.screen]
        }

        var babies: [String] { session.household?.babies.map(\.name) ?? [] }
        var households: Int { (try? sync.store.context.fetchCount(FetchDescriptor<StoredHousehold>())) ?? -1 }
    }

    private func phone(name: String? = "Sam") throws -> Phone { try Phone(cloud, name: name, now: now) }

    /// Alex's household with a baby, in iCloud.
    private func ownersZone() async throws -> String {
        let owner = try await SyncPeer("Alex", cloud: cloud, now: now)
        try owner.env.seedBaby(name: "Shared Baby")
        await owner.sync()
        return try owner.activeHousehold().zoneName
    }

    /// Accepting is what gives Sam the zone, as in iCloud.
    private func invite(_ zone: String) -> HouseholdInvite {
        HouseholdInvite(zoneName: zone, accept: { [cloud] in cloud.share(zone: zone, with: "Sam") })
    }

    // MARK: Joining

    /// AC9: neither the choice nor Add your baby shows on the way.
    @Test func aTappedLinkGoesFromJoiningToToday() async throws {
        let sam = try phone()
        await sam.start()
        #expect(sam.session.screen == .start)

        await sam.sync.join(invite(try await ownersZone()))

        #expect(sam.screens == [.start, .joining, .home])
        #expect(sam.babies == ["Shared Baby"])
        #expect(sam.sync.join == nil)
    }

    /// AC7, AC9.
    @Test func aPastedLinkJoinsTheSameWay() async throws {
        let sam = try phone()
        await sam.start()
        sam.invite = .success(invite(try await ownersZone()))

        await sam.sync.join(pasted: "Join us: \(link)")

        #expect(sam.screens == [.start, .joining, .home])
        #expect(sam.babies == ["Shared Baby"])
    }

    /// AC10: done before the name is saved, Continue leads straight to Today.
    @Test func aLinkBeforeTheNameWaitsForIt() async throws {
        let sam = try phone(name: nil)
        await sam.start()
        await sam.sync.join(invite(try await ownersZone()))
        #expect(sam.session.screen == .name)
        #expect(sam.session.isSharedHousehold)

        sam.session.saveProfile(name: "Sam", language: "en")
        #expect(sam.session.screen == .home)
    }

    /// AC10: still joining when the name is saved.
    @Test func theNameSavedWhileJoiningLeadsToJoining() async throws {
        let sam = try phone(name: nil)
        await sam.start()
        let zone = try await ownersZone()
        let share = invite(zone)
        await sam.sync.join(
            HouseholdInvite(zoneName: zone) {
                sam.session.saveProfile(name: "Sam", language: "en")
                #expect(sam.session.screen == .joining)
                try await share.accept()
            })
        #expect(sam.session.screen == .home)
    }

    /// A link that launched the app can come before the account check.
    @Test func aLinkBeforeTheAccountCheckJoins() async throws {
        let sam = try phone()
        await sam.sync.join(invite(try await ownersZone()))
        #expect(sam.session.screen == .home)
    }

    // MARK: Failures

    /// AC12, the table's rows by what iCloud answers.
    @Test(arguments: [
        (CKError.Code.networkUnavailable, JoinFailure.connection), (.networkFailure, .connection),
        (.serviceUnavailable, .connection), (.requestRateLimited, .connection), (.zoneBusy, .connection),
        (.accountTemporarilyUnavailable, .connection), (.notAuthenticated, .noAccount),
        (.managedAccountRestricted, .restricted), (.unknownItem, .inviteUnusable),
        (.permissionFailure, .inviteUnusable), (.zoneNotFound, .inviteUnusable), (.internalError, .other),
        (.quotaExceeded, .other), (.participantMayNeedVerification, .other),
    ])
    func everyICloudErrorHasAReason(code: CKError.Code, expected: JoinFailure) async throws {
        let sam = try phone()
        sam.opensLinks = false
        await sam.start()
        for error in [
            CKError(code), CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: ["share": CKError(code)]]),
        ] {
            sam.invite = .failure(error)
            await sam.sync.join(pasted: link)
            #expect(sam.sync.join == .failed(expected), "pasted")
            await sam.sync.join(HouseholdInvite(zoneName: "household-x", url: URL(string: link)) { throw error })
            #expect(sam.sync.join == .failed(expected), "tapped")
        }
        #expect(sam.session.screen == .start)
    }

    @Test func otherErrorsHaveAReasonToo() async throws {
        #expect(JoinFailure(URLError(.notConnectedToInternet), status: .available) == .connection)
        #expect(JoinFailure(CocoaError(.fileNoSuchFile), status: .available) == .other)
    }

    @Test(arguments: [
        (CKAccountStatus.noAccount, JoinFailure.noAccount), (.restricted, .restricted),
        (.temporarilyUnavailable, .connection), (.couldNotDetermine, .connection),
    ])
    func withoutICloudItSaysWhy(status: CKAccountStatus, expected: JoinFailure) async throws {
        let sam = try phone()
        sam.status = status
        await sam.start()
        await sam.sync.join(invite(try await ownersZone()))
        #expect(sam.sync.join == .failed(expected))

        // Signed in from Settings: joining goes on by itself.
        sam.status = .available
        await sam.sync.resume()
        #expect(sam.session.screen == .home)
    }

    @Test func invitesThatAreNotForThisAppOrPerson() async throws {
        let sam = try phone()
        await sam.start()
        var own = invite("household-x")
        own.isOwn = true
        await sam.sync.join(own)
        #expect(sam.sync.join == .failed(.ownInvite))

        var other = invite("household-x")
        other.containerIdentifier = "iCloud.com.example.other"
        sam.invite = .success(other)
        await sam.sync.join(pasted: link)
        #expect(sam.sync.join == .failed(.notAnInvite))

        await sam.sync.join(pasted: "just text")
        #expect(sam.sync.join == .failed(.notAnInvite))
        #expect(sam.sync.store.pendingJoinZone == nil)

        sam.sync.dismissJoinFailure()
        #expect(sam.sync.join == nil)
    }

    @Test func onlyWhatCanHelpOffersTryAgain() {
        #expect(JoinFailure.allCases.filter(\.canRetry) == [.connection, .noAccount, .restricted, .other])
    }

    /// AC12: Try again does the whole thing over.
    @Test func tryAgainJoins() async throws {
        let sam = try phone()
        await sam.start()
        sam.invite = .failure(CKError(.networkUnavailable))
        await sam.sync.join(pasted: link)
        #expect(sam.sync.join == .failed(.connection))

        sam.invite = .success(invite(try await ownersZone()))
        await sam.sync.retryJoin()
        #expect(sam.session.screen == .home)
    }

    /// iOS verifies the person and then opens the app with the invite: nothing failed.
    @Test func verificationIsLeftToTheSystem() async throws {
        let sam = try phone()
        await sam.start()
        let needed = CKError(.participantMayNeedVerification)
        sam.invite = .failure(needed)
        await sam.sync.join(pasted: link)
        #expect(sam.sync.join == nil)
        await sam.sync.join(HouseholdInvite(zoneName: "household-x", url: URL(string: link)) { throw needed })
        #expect(sam.sync.join == nil)
        #expect(sam.opened == [URL(string: link)!, URL(string: link)!])
        #expect(sam.sync.store.pendingJoinZone == nil)
    }

    // MARK: Late arrival

    /// AC13: accepted, but iCloud doesn't have the zone in the shared database yet.
    @Test func tryAgainFetchesALateHousehold() async throws {
        let sam = try phone()
        await sam.start()
        let zone = try await ownersZone()
        await sam.sync.join(HouseholdInvite(zoneName: zone, accept: {}))
        #expect(sam.sync.join == .failed(.other))

        cloud.share(zone: zone, with: "Sam")
        await sam.sync.retryJoin()
        #expect(sam.session.screen == .home)
    }

    /// AC13: with an empty own household in front of it, which goes away as when joining works at once.
    @Test(arguments: [false, true])
    func aLateHouseholdOpensByItself(emptyOwn: Bool) async throws {
        let sam = try phone()
        if emptyOwn { try sam.sync.store.createHousehold() }
        await sam.start()
        let zone = try await ownersZone()
        await sam.sync.join(HouseholdInvite(zoneName: zone, accept: {}))
        sam.sync.dismissJoinFailure()

        cloud.share(zone: zone, with: "Sam")
        // What the engine does on a push: no attempt of ours.
        try await sam.shared.fetchChanges()
        #expect(sam.session.screen == .home)
        #expect(sam.babies == ["Shared Baby"])
        #expect(sam.households == 1)
        #expect(sam.sync.store.pendingJoinZone == nil)
    }

    /// AC13: the app was closed in between.
    @Test(arguments: [false, true])
    func aLateHouseholdOpensAfterARestart(emptyOwn: Bool) async throws {
        let sam = try phone()
        if emptyOwn { try sam.sync.store.createHousehold() }
        await sam.start()
        let zone = try await ownersZone()
        await sam.sync.join(HouseholdInvite(zoneName: zone, accept: {}))

        // Not there yet at the first restart: it says so, and Try again is offered.
        sam.build()
        #expect(sam.sync.join == .joining, "setup would flash before joining")
        await sam.start()
        #expect(sam.sync.join == .failed(.other))

        cloud.share(zone: zone, with: "Sam")
        sam.build()
        await sam.start()
        #expect(sam.session.screen == .home)
        #expect(sam.babies == ["Shared Baby"])
        #expect(sam.sync.join == nil)
    }

    /// A baby of one's own was added meanwhile: no strip at every launch, and the question when it arrives.
    @Test func aLateHouseholdAsksWhenThereAreOwnBabies() async throws {
        let sam = try phone()
        await sam.start()
        let zone = try await ownersZone()
        await sam.sync.join(HouseholdInvite(zoneName: zone, accept: {}))
        try await sam.session.addBaby(
            NewBaby(name: "Own Baby", birthDate: "2026-07-01", dueDate: nil, avatarColor: .sage))

        sam.build()
        await sam.start()
        #expect(sam.sync.join == nil)
        cloud.share(zone: zone, with: "Sam")
        await sam.sync.syncNow()
        #expect(sam.sync.pendingShareSwitch != nil)
        #expect(sam.babies == ["Own Baby"])
    }

    /// The connection drops between the household and its babies: joining isn't done, and Add your baby
    /// never shows for a household that has some.
    @Test func halfAHouseholdIsNotJoined() async throws {
        let sam = try phone()
        await sam.start()
        let zone = try await ownersZone()
        sam.shared.fetchBatchSize = 1
        sam.shared.failFetchAfterBatches = 1
        await sam.sync.join(invite(zone))
        #expect(sam.sync.join == .failed(.connection))
        #expect(sam.sync.store.pendingJoinZone == zone)
    }

    // MARK: Known and own households

    /// AC14.
    @Test func anInviteOpenedTwiceShowsTheHouseholdOnce() async throws {
        let sam = try phone()
        try sam.env.seedBaby(name: "Own Baby")
        await sam.start()
        let zone = try await ownersZone()
        await sam.sync.join(invite(zone))
        sam.sync.declineShareSwitch()
        #expect(sam.babies == ["Own Baby"])

        for isAccepted in [true, false] {
            var again = invite(zone)
            again.isAccepted = isAccepted
            await sam.sync.join(again)
            #expect(sam.babies == ["Shared Baby"])
            #expect(sam.sync.join == nil && sam.sync.pendingShareSwitch == nil)
            #expect(sam.households == 2)
        }
    }

    /// AC17, AC18.
    @Test func switchingBothWaysAndDeletingTheOwnHousehold() async throws {
        let sam = try phone()
        try sam.env.seedBaby(name: "Own Baby")
        await sam.start()
        await sam.sync.join(invite(try await ownersZone()))
        sam.sync.confirmShareSwitch()
        #expect(sam.babies == ["Shared Baby"])
        #expect(sam.session.otherHouseholds.map(\.babyNames) == [["Own Baby"]])
        #expect(sam.session.otherHouseholds.map(\.isOwn) == [true])

        let generation = sam.session.syncGeneration
        sam.session.switchHousehold(to: try #require(sam.session.otherHouseholds.first).id)
        #expect(sam.babies == ["Own Baby"])
        #expect(sam.session.syncGeneration > generation, "Today doesn't reload")
        #expect(sam.session.otherHouseholds.map(\.isOwn) == [false])

        // The switch survives a restart.
        sam.build()
        await sam.start()
        #expect(sam.babies == ["Own Baby"])

        try await sam.session.deleteHousehold()
        #expect(sam.session.screen == .home)
        #expect(sam.babies == ["Shared Baby"])
        #expect(sam.session.otherHouseholds.isEmpty)
    }

    /// Its babies may not have arrived yet, so nothing may delete it from iCloud.
    @Test func anOwnHouseholdStillArrivingIsKept() async throws {
        let sam = try phone()
        try sam.sync.store.createHousehold()
        await sam.start()
        let own = try #require(try sam.sync.store.activeHousehold())
        let ownZone = own.zoneName
        #expect(own.ckSystemFields != nil)

        // Restarted, with the private database out of reach.
        sam.build()
        let privateDatabase = InMemoryCloudTransport(cloud: cloud, peer: "Sam", scope: .private)
        privateDatabase.fetchError = CKError(.networkFailure)
        let manager = CloudSyncManager(
            store: sam.sync.store, transports: [.private: privateDatabase, .shared: sam.shared],
            accountStatus: { .available })
        await manager.start()
        await manager.join(invite(try await ownersZone()))
        #expect(manager.join == nil)
        #expect(try sam.sync.store.household()?.babies.map(\.name) == ["Shared Baby"])
        privateDatabase.fetchError = nil
        await manager.syncNow()
        #expect(cloud.hasZone(ownZone))
        #expect(sam.households == 2)
    }

    // MARK: The iCloud check

    /// AC4: a household in iCloud opens without an invite.
    @Test func aHouseholdInICloudOpensByItself() async throws {
        let first = try await SyncPeer("Sam", cloud: cloud, now: now)
        try first.env.seedBaby(name: "Own Baby")
        await first.sync()

        let sam = try phone()
        await sam.start()
        #expect(sam.session.screen == .home)
        #expect(sam.babies == ["Own Baby"])
        #expect(!sam.session.isCheckingICloud)
    }

    /// AC4: nothing found ends the wait.
    @Test func anEmptyICloudEndsTheCheck() async throws {
        let sam = try phone()
        await sam.start()
        #expect(sam.session.screen == .start)
        #expect(!sam.session.isCheckingICloud)
    }

    /// A phone whose iCloud never answers, once its start-up has begun.
    private func unanswered(limit: Duration, isOnline: Bool = true) async throws -> AppSession {
        let env = try LocalTestEnv()
        let sync = CloudSyncManager(
            store: env.store, transports: [:],
            accountStatus: {
                try await Task.sleep(for: .seconds(3600))
                return .available
            })
        let session = AppSession(
            store: env.store, profile: env.profile, sync: sync, iCloudCheckLimit: limit, isOnline: { isOnline })
        Task { await session.start() }
        while session.screen == .launching { await Task.yield() }
        return session
    }

    /// AC4: at most the limit, 10 seconds in the app.
    @Test func aSlowICloudIsWaitedForOnlySoLong() async throws {
        let waiting = try await unanswered(limit: .seconds(3600))
        try await Task.sleep(for: .milliseconds(100))
        #expect(waiting.screen == .start)
        #expect(waiting.isCheckingICloud)

        let limited = try await unanswered(limit: .milliseconds(20))
        while limited.isCheckingICloud { try await Task.sleep(for: .milliseconds(5)) }
        #expect(limited.screen == .start)
    }

    /// AC4: no wait without a connection, whatever the limit.
    @Test func offlineThereIsNoWait() async throws {
        let session = try await unanswered(limit: .seconds(3600), isOnline: false)
        while session.isCheckingICloud { await Task.yield() }
        #expect(session.screen == .start)
    }

    @Test func withoutICloudThereIsNoWait() async throws {
        let sam = try phone()
        sam.status = .noAccount
        await sam.start()
        #expect(!sam.session.isCheckingICloud)
        #expect(sam.session.screen == .start)
    }

    /// AC2: nothing reaches iCloud before the first baby.
    @Test func theHouseholdReachesICloudWithTheFirstBaby() async throws {
        let sam = try phone(name: nil)
        await sam.start()
        sam.session.saveProfile(name: "Sam", language: "en")
        await sam.sync.syncNow()
        #expect(sam.households == 0)

        try await sam.session.addBaby(
            NewBaby(name: "Own Baby", birthDate: "2026-07-01", dueDate: nil, avatarColor: .sage))
        await sam.sync.syncNow()
        #expect(cloud.hasZone(try #require(try sam.sync.store.activeHousehold()).zoneName))
    }

    /// AC5: the last baby removed, beside a shared household with babies.
    @Test func removingTheLastBabyShowsTheOtherHousehold() async throws {
        let sam = try phone()
        let own = try sam.env.seedBaby(name: "Own Baby")
        await sam.start()
        await sam.sync.join(invite(try await ownersZone()))
        sam.sync.declineShareSwitch()
        try await sam.session.removeBaby(id: own.id)
        #expect(sam.session.screen == .home)
        #expect(sam.babies == ["Shared Baby"])
    }
}
