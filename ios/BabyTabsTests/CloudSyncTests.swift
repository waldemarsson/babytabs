import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

/// Owner "Alex" with one baby, shared with caregiver "Sam", both synced.
@MainActor
private func sharedPair(now: Date = instant("2026-07-15T08:00:00Z")) async throws -> (
    cloud: InMemoryCloud, a: SyncPeer, b: SyncPeer, baby: Baby
) {
    let cloud = InMemoryCloud()
    let a = try await SyncPeer("Alex", cloud: cloud, now: now)
    let baby = try a.env.seedBaby(name: "Test Baby", birthDate: "2026-06-01")
    await a.sync()
    let household = try a.activeHousehold()
    let b = try await SyncPeer("Sam", cloud: cloud, now: now)
    // Accepting the invite: CloudKit adds Sam to the share, then the app fetches it.
    cloud.share(zone: household.zoneName, with: "Sam")
    await b.manager.handleAcceptedShare(zoneID: CloudRecordMapper.zoneID(for: household))
    return (cloud, a, b, baby)
}

@MainActor
private func liveEvents(_ peer: SyncPeer, type: LocalEventType) throws -> [StoredEvent] {
    try peer.store.context.fetch(FetchDescriptor<StoredEvent>()).filter {
        $0.type == type.rawValue && $0.deletedAt == nil
    }
}

/// AC2: two caregivers sync both ways through the transport.
@MainActor
struct CloudSyncTwoPeerTests {
    @Test func caregiverChangesSyncBothWays() async throws {
        let (_, a, b, baby) = try await sharedPair()
        let date = "2026-07-15"

        // Caregiver B joined the owner's household.
        #expect(try b.store.household()?.id == a.store.household()?.id)
        #expect(try b.store.household()?.babies.map(\.name) == ["Test Baby"])

        // A logs one of everything.
        let sleep = try a.store.startSleep(babyId: baby.id)
        a.advance(60)
        let feed = try a.store.startBreast(babyId: baby.id, side: .left)
        a.advance(300)
        _ = try a.store.switchBreast(eventId: UUID(uuidString: feed.eventId)!)
        let diaper = try a.store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small)
        _ = try a.store.logVitaminD(babyId: baby.id)
        _ = try a.store.logWeight(babyId: baby.id, measuredOn: "2026-07-14", grams: 4100)
        _ = try a.store.setLeapMark(babyId: baby.id, leapNumber: 1, mark: .completed)
        await a.sync()
        let bChangesBefore = b.remoteChanges
        await b.sync()

        #expect(b.remoteChanges > bChangesBefore)
        let bToday = try b.store.today(babyId: baby.id, date: date)
        #expect(bToday.lastSleep?.eventId == sleep.id)
        #expect(bToday.lastSleep?.isActive == true)
        if case .breastfeed(let summary) = bToday.lastFeed {
            #expect(summary.eventId == feed.eventId)
            #expect(summary.currentSide == .right)
        } else {
            Issue.record("B has no breastfeed: \(String(describing: bToday.lastFeed))")
        }
        #expect(bToday.diaperCounts.pee == 1)
        #expect(bToday.vitaminD != nil)
        #expect(try b.store.weights(babyId: baby.id).map(\.grams) == [4100])
        #expect(try b.store.leapMarks(babyId: baby.id).map(\.mark) == [.completed])
        #expect(try b.store.events(babyId: baby.id, date: date).count == 4)

        // B stops the sleep, edits the diaper and a preference.
        b.advance(1800)
        _ = try b.store.stopSleep(eventId: UUID(uuidString: sleep.id)!)
        _ = try b.store.editEvent(eventId: UUID(uuidString: diaper.id)!, patch: EventEditPatch(notes: "Changed by Sam"))
        var prefs = HouseholdPreferences.default
        prefs.trackDevelopment = false
        _ = try b.store.updatePreferences(prefs)
        await b.sync()
        let aChangesBefore = a.remoteChanges
        await a.sync()

        #expect(a.remoteChanges > aChangesBefore)
        let aToday = try a.store.today(babyId: baby.id, date: date)
        #expect(aToday.lastSleep?.isActive == false)
        #expect(aToday.lastSleep?.durationMinutes == 30)
        #expect(try a.store.events(babyId: baby.id, date: date).first { $0.id == diaper.id }?.notes == "Changed by Sam")
        #expect(try a.store.household()?.preferences?.trackDevelopment == false)
    }

    /// SWF-114 AC4: a night window set on one phone reaches the other; concurrent edits keep the later one.
    @Test func nightWindowSyncsAndTheLaterEditWins() async throws {
        let (_, a, b, baby) = try await sharedPair()
        let early = try #require(NightWindow(startMinute: 19 * 60, endMinute: 8 * 60))
        let late = try #require(NightWindow(startMinute: 21 * 60, endMinute: 7 * 60))
        _ = try a.store.updateBaby(
            id: baby.id, name: baby.name, birthDate: baby.birthDate, dueDate: nil, avatarColor: baby.avatarColor,
            nightWindow: early)
        await a.sync()
        await b.sync()
        #expect(try b.store.baby(id: baby.id).nightWindow == early)

        a.offline = true
        b.offline = true
        _ = try a.store.updateBaby(
            id: baby.id, name: baby.name, birthDate: baby.birthDate, dueDate: nil, avatarColor: baby.avatarColor,
            nightWindow: .default)
        b.advance(60)
        _ = try b.store.updateBaby(
            id: baby.id, name: baby.name, birthDate: baby.birthDate, dueDate: nil, avatarColor: baby.avatarColor,
            nightWindow: late)
        b.offline = false
        await b.sync()
        a.offline = false
        await a.sync()
        await b.sync()
        #expect(try a.store.baby(id: baby.id).nightWindow == late)
        #expect(try b.store.baby(id: baby.id).nightWindow == late)
    }

    @Test func deletionsPropagate() async throws {
        let (_, a, b, baby) = try await sharedPair()
        let bottle = try a.store.logBottle(babyId: baby.id, amountMl: 90)
        await a.sync()
        await b.sync()
        #expect(try liveEvents(b, type: .bottle).count == 1)

        b.advance(60)
        try b.store.deleteEvent(eventId: UUID(uuidString: bottle.id)!)
        await b.sync()
        await a.sync()
        #expect(try liveEvents(a, type: .bottle).isEmpty)
    }

    @Test func dataFromBeforeSyncIsUploadedOnStart() async throws {
        let cloud = InMemoryCloud()
        // A device that already has data when it first gets an account.
        let a = try await SyncPeer("Alex", cloud: cloud, now: instant("2026-07-15T08:00:00Z"), account: .noAccount)
        let baby = try a.env.seedBaby()
        _ = try a.store.logBottle(babyId: baby.id, amountMl: 60)
        #expect(a.manager.status == .noAccount)

        let relaunched = CloudSyncManager(
            store: a.store,
            transports: [.private: a.privateTransport, .shared: a.sharedTransport],
            accountStatus: { .available }
        )
        await relaunched.start()
        await relaunched.syncNow()

        let zone = try a.activeHousehold().zoneName
        #expect(cloud.recordCount(zone: zone) == 3)
    }
}

/// Starting sync and coming back to the app.
@MainActor
struct CloudSyncLifecycleTests {
    @Test func aNewDeviceFetchesExistingDataOnStart() async throws {
        let cloud = InMemoryCloud()
        let first = try await SyncPeer("Alex", cloud: cloud, now: instant("2026-07-15T08:00:00Z"))
        _ = try first.env.seedBaby(name: "Test Baby")
        await first.sync()

        // A second iPhone on the same Apple ID, nothing local yet: starting sync alone pulls it in.
        let second = try await SyncPeer("Alex", cloud: cloud, now: instant("2026-07-15T08:00:00Z"))
        #expect(try second.store.household()?.babies.map(\.name) == ["Test Baby"])
    }

    @Test func signingInWhileAwayStartsSyncOnReturn() async throws {
        let cloud = InMemoryCloud()
        let peer = try await SyncPeer("Alex", cloud: cloud, now: instant("2026-07-15T08:00:00Z"), account: .noAccount)
        _ = try peer.env.seedBaby()
        #expect(peer.manager.status == .noAccount)

        // Signs in to iCloud in iOS Settings, then returns to the app.
        peer.account = .available
        await peer.manager.resume()

        #expect(peer.manager.status == .available)
        #expect(cloud.recordCount(zone: try peer.activeHousehold().zoneName) == 2)
    }

    @Test func permanentSaveErrorsAreNotRetriedForever() async throws {
        let (cloud, a, _, baby) = try await sharedPair()
        cloud.failNextSave = CKError(.invalidArguments)
        let bottle = try a.store.logBottle(babyId: baby.id, amountMl: 50)
        await a.manager.syncNow()

        let zoneID = CloudRecordMapper.zoneID(for: try a.activeHousehold())
        #expect(!a.privateTransport.isPending(CKRecord.ID(recordName: "event-\(bottle.id)", zoneID: zoneID)))
    }

    @Test func transientSaveErrorsAreRetried() async throws {
        let (cloud, a, b, baby) = try await sharedPair()
        cloud.failNextSave = CKError(.networkFailure)
        _ = try a.store.logBottle(babyId: baby.id, amountMl: 50)
        await a.sync()
        await b.sync()
        #expect(try liveEvents(b, type: .bottle).count == 1)
    }

    @Test func aResolvedConflictRefreshesTheScreen() async throws {
        let (_, a, b, baby) = try await sharedPair()
        a.offline = true
        b.offline = true
        _ = try a.store.setLeapMark(babyId: baby.id, leapNumber: 3, mark: .inProgress)
        b.advance(60)
        _ = try b.store.setLeapMark(babyId: baby.id, leapNumber: 3, mark: .completed)
        b.offline = false
        await b.sync()
        a.offline = false
        // Only send: the conflict's merge alone must refresh the visible screen.
        let before = a.remoteChanges
        try await a.privateTransport.sendChanges()
        #expect(a.remoteChanges > before)
        #expect(try a.store.leapMarks(babyId: baby.id).map(\.mark) == [.completed])
    }
}

/// AC3: concurrent offline edits converge to the same state on both devices.
@MainActor
struct CloudSyncConflictTests {
    @Test func offlineDuplicateVitaminDKeepsTheEarliestDose() async throws {
        let (_, a, b, baby) = try await sharedPair()
        a.offline = true
        b.offline = true
        _ = try a.store.logVitaminD(babyId: baby.id)
        b.advance(3600)
        _ = try b.store.logVitaminD(babyId: baby.id)

        a.offline = false
        b.offline = false
        await a.sync()
        await b.sync()
        await a.sync()

        for peer in [a, b] {
            let doses = try liveEvents(peer, type: .vitamind)
            #expect(doses.count == 1)
            #expect(doses.first?.startTime == instant("2026-07-15T08:00:00Z"))
            #expect(doses.first?.loggedByName == "Alex")
        }
        #expect(try liveEvents(a, type: .vitamind).first?.id == liveEvents(b, type: .vitamind).first?.id)
    }

    @Test func vitaminDReloggedAfterADeleteComesBack() async throws {
        let (_, a, b, baby) = try await sharedPair()
        let dose = try a.store.logVitaminD(babyId: baby.id)
        await a.sync()
        await b.sync()

        b.advance(60)
        try b.store.deleteEvent(eventId: UUID(uuidString: dose.id)!)
        await b.sync()
        a.offline = true
        a.advance(120)
        // A re-logs the dose after B's delete, before seeing it.
        try a.store.deleteEvent(eventId: UUID(uuidString: dose.id)!)
        _ = try a.store.logVitaminD(babyId: baby.id)
        a.offline = false
        await a.sync()
        await b.sync()

        #expect(try liveEvents(a, type: .vitamind).count == 1)
        #expect(try liveEvents(b, type: .vitamind).count == 1)
        #expect(try b.store.today(babyId: baby.id, date: "2026-07-15").vitaminD != nil)
    }

    @Test func concurrentLeapMarksKeepTheLatest() async throws {
        let (_, a, b, baby) = try await sharedPair()
        a.offline = true
        b.offline = true
        _ = try a.store.setLeapMark(babyId: baby.id, leapNumber: 2, mark: .inProgress)
        b.advance(60)
        _ = try b.store.setLeapMark(babyId: baby.id, leapNumber: 2, mark: .completed)

        a.offline = false
        b.offline = false
        // The older mark reaches the server last: it must still lose.
        await b.sync()
        await a.sync()
        await b.sync()

        for peer in [a, b] {
            let marks = try peer.store.leapMarks(babyId: baby.id)
            #expect(marks.map(\.mark) == [.completed])
            #expect(marks.first?.markedByName == "Sam")
        }
    }

    @Test func concurrentBreastfeedSwitchAndPauseAreBothKept() async throws {
        let start = instant("2026-07-15T08:00:00Z")
        let (_, a, b, baby) = try await sharedPair(now: start)
        let feed = try a.store.startBreast(babyId: baby.id, side: .left)
        let feedId = UUID(uuidString: feed.eventId)!
        await a.sync()
        await b.sync()

        a.offline = true
        b.offline = true
        a.advance(300)
        _ = try a.store.switchBreast(eventId: feedId)
        b.advance(600)
        _ = try b.store.pauseBreast(eventId: feedId)

        a.offline = false
        b.offline = false
        await a.sync()
        await b.sync()
        await a.sync()

        let expected = [
            BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(300)),
            BreastSegment(
                side: .right, startedAt: start.addingTimeInterval(300), endedAt: start.addingTimeInterval(600)),
        ]
        for peer in [a, b] {
            let event = try #require(try liveEvents(peer, type: .breast).first)
            #expect(LocalEventJSON.decode(BreastFeedPayload.self, from: event.dataJSON)?.segments == expected)
            #expect(event.endTime == nil)
            if case .breastfeed(let summary) = try peer.store.today(babyId: baby.id, date: "2026-07-15").lastFeed {
                #expect(summary.isPaused)
                #expect(summary.leftMinutes == 5)
                #expect(summary.rightMinutes == 5)
            } else {
                Issue.record("\(peer.name) lost the feed")
            }
        }
    }

    @Test func switchAfterAConcurrentFinishKeepsTheFeedRunning() async throws {
        let start = instant("2026-07-15T08:00:00Z")
        let (_, a, b, baby) = try await sharedPair(now: start)
        let feed = try a.store.startBreast(babyId: baby.id, side: .left)
        let feedId = UUID(uuidString: feed.eventId)!
        await a.sync()
        await b.sync()

        a.offline = true
        b.offline = true
        a.advance(300)
        _ = try a.store.finishBreast(eventId: feedId)
        b.advance(400)
        _ = try b.store.switchBreast(eventId: feedId)

        a.offline = false
        b.offline = false
        await a.sync()
        await b.sync()
        await a.sync()

        for peer in [a, b] {
            let event = try #require(try liveEvents(peer, type: .breast).first)
            let segments = try #require(LocalEventJSON.decode(BreastFeedPayload.self, from: event.dataJSON)?.segments)
            // Never "finished" with an open segment: the later switch keeps it running.
            #expect(event.endTime == nil)
            #expect(
                segments == [
                    BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(300)),
                    BreastSegment(side: .right, startedAt: start.addingTimeInterval(400), endedAt: nil),
                ])
        }
    }

    @Test func finishAfterAConcurrentSwitchClosesEverything() async throws {
        let start = instant("2026-07-15T08:00:00Z")
        let (_, a, b, baby) = try await sharedPair(now: start)
        let feed = try a.store.startBreast(babyId: baby.id, side: .left)
        let feedId = UUID(uuidString: feed.eventId)!
        await a.sync()
        await b.sync()

        a.offline = true
        b.offline = true
        b.advance(200)
        _ = try b.store.switchBreast(eventId: feedId)
        a.advance(300)
        _ = try a.store.finishBreast(eventId: feedId)

        a.offline = false
        b.offline = false
        await b.sync()
        await a.sync()
        await b.sync()

        for peer in [a, b] {
            let event = try #require(try liveEvents(peer, type: .breast).first)
            let segments = try #require(LocalEventJSON.decode(BreastFeedPayload.self, from: event.dataJSON)?.segments)
            #expect(event.endTime == start.addingTimeInterval(300))
            #expect(segments.allSatisfy { $0.endedAt != nil })
            #expect(
                segments.last
                    == BreastSegment(
                        side: .right, startedAt: start.addingTimeInterval(200), endedAt: start.addingTimeInterval(300)))
        }
    }

    @Test func concurrentOfflineSleepsBothSurvive() async throws {
        let (_, a, b, baby) = try await sharedPair()
        a.offline = true
        b.offline = true
        let first = try a.store.startSleep(babyId: baby.id)
        b.advance(120)
        let second = try b.store.startSleep(babyId: baby.id)

        a.offline = false
        b.offline = false
        await a.sync()
        await b.sync()
        await a.sync()

        for peer in [a, b] {
            let today = try peer.store.today(babyId: baby.id, date: "2026-07-15")
            #expect(today.lastSleep?.eventId == second.id)
            #expect(today.lastSleep?.isActive == true)
            // The earlier one stays in the timeline so a caregiver can stop or delete it.
            let sleeps = try peer.store.events(babyId: baby.id, date: "2026-07-15").map(\.id)
            #expect(Set(sleeps) == [first.id, second.id])
        }
    }

    @Test func quotaExceededKeepsLocalWritesAndRetries() async throws {
        let (cloud, a, b, baby) = try await sharedPair()
        cloud.quotaExceeded = true
        _ = try a.store.logDiaper(babyId: baby.id, pee: false, poop: true, size: .large)
        await a.sync()

        #expect(a.manager.status == .quotaExceeded)
        #expect(try a.store.today(babyId: baby.id, date: "2026-07-15").diaperCounts.poop == 1)

        cloud.quotaExceeded = false
        await a.sync()
        await b.sync()
        #expect(a.manager.status == .available)
        #expect(try b.store.today(babyId: baby.id, date: "2026-07-15").diaperCounts.poop == 1)
    }

    @Test func noAccountLeavesTheAppFullyLocal() async throws {
        let cloud = InMemoryCloud()
        let peer = try await SyncPeer("Alex", cloud: cloud, now: instant("2026-07-15T08:00:00Z"), account: .noAccount)
        let baby = try peer.env.seedBaby()
        let sleep = try peer.store.startSleep(babyId: baby.id)
        await peer.sync()

        #expect(peer.manager.status == .noAccount)
        #expect(try peer.store.today(babyId: baby.id, date: "2026-07-15").lastSleep?.eventId == sleep.id)
        #expect(!cloud.hasZone(try peer.activeHousehold().zoneName))
    }
}

/// SWF-113 AC4: a fetch that arrives in many batches refreshes the screen once.
@MainActor
struct CloudSyncCoalescingTests {
    /// Sam is synced; Alex then logs `count` diapers and uploads them.
    private func pairWithNewDiapers(_ count: Int) async throws -> (a: SyncPeer, b: SyncPeer, baby: Baby) {
        let (_, a, b, baby) = try await sharedPair()
        await b.sync()
        for _ in 0..<count {
            a.advance(60)
            _ = try a.store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small)
        }
        await a.sync()
        return (a, b, baby)
    }

    private func diapers(_ peer: SyncPeer, _ baby: Baby) throws -> Int {
        try peer.store.today(babyId: baby.id, date: "2026-07-15").diaperCounts.pee
    }

    @Test func aMultiBatchSyncAnnouncesOnce() async throws {
        let (_, b, baby) = try await pairWithNewDiapers(5)
        b.sharedTransport.fetchBatchSize = 1
        let before = b.remoteChanges
        let batchesBefore = b.sharedTransport.fetchedBatches

        await b.manager.syncNow()

        #expect(b.sharedTransport.fetchedBatches - batchesBefore == 5, "the fetch really came in batches")
        #expect(try diapers(b, baby) == 5, "every batch was applied")
        #expect(b.remoteChanges - before == 1)
    }

    @Test func anEngineFetchCycleOutsideSyncNowAnnouncesOnce() async throws {
        // A push-triggered fetch: CKSyncEngine runs it on its own, bracketed by will/didFetchChanges.
        let (_, b, baby) = try await pairWithNewDiapers(4)
        b.sharedTransport.fetchBatchSize = 2
        let before = b.remoteChanges
        let batchesBefore = b.sharedTransport.fetchedBatches

        try await b.sharedTransport.fetchChanges()

        #expect(b.sharedTransport.fetchedBatches - batchesBefore == 2)
        #expect(try diapers(b, baby) == 4)
        #expect(b.remoteChanges - before == 1)
    }

    @Test func aMultiBatchSyncBumpsSyncGenerationOnce() async throws {
        let (_, b, baby) = try await pairWithNewDiapers(5)
        let session = AppSession(store: b.env.store, profile: b.env.profile, sync: b.manager)
        b.sharedTransport.fetchBatchSize = 1
        let before = session.syncGeneration

        await b.manager.syncNow()

        #expect(try diapers(b, baby) == 5)
        // Today reloads once per `syncGeneration` change.
        #expect(session.syncGeneration - before == 1)
    }

    @Test func anEmptyFetchAnnouncesNothing() async throws {
        let (_, _, b, _) = try await sharedPair()
        await b.sync()
        let before = b.remoteChanges

        await b.manager.syncNow()
        try await b.sharedTransport.fetchChanges()

        #expect(b.remoteChanges == before)
    }

    @Test func aFetchFailingMidwayStillAnnouncesWhatLanded() async throws {
        let (_, b, baby) = try await pairWithNewDiapers(4)
        b.sharedTransport.fetchBatchSize = 1
        b.sharedTransport.failFetchAfterBatches = 2
        let before = b.remoteChanges

        await #expect(throws: CKError.self) { try await b.sharedTransport.fetchChanges() }

        #expect(try diapers(b, baby) == 2, "the batches before the failure were saved")
        #expect(b.remoteChanges - before == 1)
    }

    @Test func acceptingAShareAnnouncesOnce() async throws {
        let cloud = InMemoryCloud()
        let now = instant("2026-07-15T08:00:00Z")
        let a = try await SyncPeer("Alex", cloud: cloud, now: now)
        let baby = try a.env.seedBaby(name: "Test Baby", birthDate: "2026-06-01")
        for _ in 0..<3 { _ = try a.store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small) }
        await a.sync()
        let household = try a.activeHousehold()
        let b = try await SyncPeer("Sam", cloud: cloud, now: now)
        b.sharedTransport.fetchBatchSize = 1
        cloud.share(zone: household.zoneName, with: "Sam")
        let before = b.remoteChanges

        await b.manager.handleAcceptedShare(zoneID: CloudRecordMapper.zoneID(for: household))

        #expect(b.sharedTransport.fetchedBatches > 1)
        #expect(try b.store.household()?.id == a.store.household()?.id)
        #expect(b.remoteChanges - before == 1, "the fetch and the household switch reload together")
    }

    @Test func aChangeOutsideAnyCycleAnnouncesAtOnce() async throws {
        let (_, _, b, _) = try await sharedPair()
        let before = b.remoteChanges

        b.manager.leaveSharedHousehold()

        #expect(b.remoteChanges - before == 1)
    }

    @Test func overlappingScopesAnnounceOnceTheLastOneEnds() async throws {
        let (_, _, b, _) = try await sharedPair()
        let before = b.remoteChanges

        b.manager.willFetchChanges(scope: .private)
        b.manager.willFetchChanges(scope: .shared)
        b.manager.leaveSharedHousehold()
        #expect(b.remoteChanges == before)
        await b.manager.didFinishFetchChanges(scope: .shared)
        #expect(b.remoteChanges == before, "the private fetch is still running")
        await b.manager.didFinishFetchChanges(scope: .private)
        #expect(b.remoteChanges - before == 1)
    }
}

/// SWF-169 AC8/AC9: a local change goes out at once, and an incoming one is on the Lock Screen before
/// the sync that brought it is over.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CloudSyncPromptnessTests {
    private func turns() async { for _ in 0..<200 { await Task.yield() } }

    @Test func aLocalChangeIsSentWithoutASyncBeingAskedFor() async throws {
        let (cloud, a, _, baby) = try await sharedPair()
        let zone = try a.activeHousehold().zoneName
        let sleep = try a.store.startSleep(babyId: baby.id)
        await turns()
        #expect(cloud.value("startTime", record: "event-\(sleep.id)", zone: zone) != nil, "start")

        a.advance(600)
        _ = try a.store.stopSleep(eventId: #require(UUID(uuidString: sleep.id)))
        await turns()
        #expect(cloud.value("endTime", record: "event-\(sleep.id)", zone: zone) as? Date == a.clock.now, "stop")

        try a.store.deleteEvent(eventId: #require(UUID(uuidString: sleep.id)))
        await turns()
        #expect(cloud.value("deletedAt", record: "event-\(sleep.id)", zone: zone) != nil, "delete")
    }

    @Test func changesInARowShareASend() async throws {
        let (cloud, a, _, baby) = try await sharedPair()
        await turns()
        let before = a.privateTransport.sends
        for amount in [60, 90, 120] { _ = try a.store.logBottle(babyId: baby.id, amountMl: amount) }
        await turns()
        #expect(a.privateTransport.sends == before + 1)
        let zone = try a.activeHousehold().zoneName
        #expect(cloud.recordCount(zone: zone) == 5, "household, baby and three bottles")
    }

    @Test func aSendHoldsBackgroundTimeUntilItIsOver() async throws {
        let cloud = InMemoryCloud()
        let env = try LocalTestEnv()
        let baby = try env.seedBaby()
        var held = 0
        var taken = 0
        let manager = CloudSyncManager(
            store: env.store,
            transports: [.private: InMemoryCloudTransport(cloud: cloud, peer: "Alex", scope: .private)],
            backgroundTime: {
                held += 1
                taken += 1
                return { held -= 1 }
            }, accountStatus: { .available })
        await manager.start()
        #expect(taken > 0 && held == 0, "start-up")
        taken = 0
        _ = try env.store.logVitaminD(babyId: baby.id)
        #expect(taken == 1 && held == 1, "asked for as the dose is logged, not once iOS runs the send")
        await turns()
        #expect(held == 0)
    }

    /// The other caregiver edited the same sleep and their push hasn't arrived: the first send conflicts.
    @Test func aStopThatConflictsIsMergedAndSentAgain() async throws {
        let (cloud, a, b, baby) = try await sharedPair()
        let zone = try a.activeHousehold().zoneName
        let sleep = try a.store.startSleep(babyId: baby.id)
        let id = try #require(UUID(uuidString: sleep.id))
        await a.sync()
        await b.sync()
        b.advance(60)
        _ = try b.store.editEvent(eventId: id, patch: EventEditPatch(notes: "Changed by Sam"))
        await turns()
        a.advance(600)
        _ = try a.store.stopSleep(eventId: id)
        await turns()
        #expect(cloud.value("endTime", record: "event-\(sleep.id)", zone: zone) as? Date == a.clock.now)
    }

    @Test func aRecordThatKeepsConflictingIsNotSentInALoop() async throws {
        let (cloud, a, _, baby) = try await sharedPair()
        let sleep = try a.store.startSleep(babyId: baby.id)
        await a.sync()
        let before = a.privateTransport.sends
        cloud.alwaysConflicts = true
        a.advance(600)
        _ = try a.store.stopSleep(eventId: #require(UUID(uuidString: sleep.id)))
        await turns()
        #expect(a.privateTransport.sends == before + 2, "the stop, then its merge once")
    }

    @Test func bothParentsStoppingLeavesNeitherPhoneAsleep() async throws {
        let (_, a, b, baby) = try await sharedPair()
        let sleep = try a.store.startSleep(babyId: baby.id)
        let id = try #require(UUID(uuidString: sleep.id))
        await a.sync()
        await b.sync()
        a.offline = true
        a.advance(600)
        b.advance(660)
        _ = try a.store.stopSleep(eventId: id)
        _ = try b.store.stopSleep(eventId: id)
        await turns()
        a.offline = false
        await a.sync()
        await b.sync()
        let ends = try [a, b].map { try $0.store.today(babyId: baby.id, date: "2026-07-15").lastSleep?.endedAt }
        #expect(ends[0] != nil && ends[0] == ends[1])
    }

    /// Uploaded once, then changed with iCloud out of reach, and the app terminated before it came back.
    @Test func aStopWithoutAnAccountIsSentByALaterLaunch() async throws {
        let cloud = InMemoryCloud()
        let env = try LocalTestEnv()
        let baby = try env.seedBaby()
        let transports: [CloudScope: any CloudSyncTransport] = [
            .private: InMemoryCloudTransport(cloud: cloud, peer: "Alex", scope: .private)
        ]
        func launch(_ status: CKAccountStatus) async -> CloudSyncManager {
            let manager = CloudSyncManager(store: env.store, transports: transports, accountStatus: { status })
            await manager.start()
            return manager
        }
        let sleep: EventResponse
        do {
            // Gone after this block, like the terminated app: only a live manager sends.
            let online = await launch(.available)
            sleep = try env.store.startSleep(babyId: baby.id)
            await turns()
            #expect(online.status == .available)
        }
        let zone = try #require(try env.store.activeHousehold()).zoneName
        let sentEnd = { cloud.value("endTime", record: "event-\(sleep.id)", zone: zone) as? Date }

        let signedOut = await launch(.temporarilyUnavailable)
        let stopped = try env.store.stopSleep(eventId: #require(UUID(uuidString: sleep.id)))
        await turns()
        #expect(signedOut.status == .temporarilyUnavailable)
        #expect(sentEnd() == nil)

        _ = await launch(.available)
        #expect(sentEnd() == stopped.endTime)
    }

    @Test func aWidgetTapUploadsDuringTheTapEvenOnAColdLaunch() async throws {
        let cloud = InMemoryCloud()
        let env = try LocalTestEnv()
        let baby = try env.seedBaby()
        let sync = CloudSyncManager(
            store: env.store,
            transports: [.private: InMemoryCloudTransport(cloud: cloud, peer: "Alex", scope: .private)],
            accountStatus: { .available })
        let session = AppSession(store: env.store, profile: env.profile, sync: sync)
        // iOS launched the app for this tap: `didFinishLaunching` starts the session alongside it.
        let launch = Task { await session.start() }
        await session.toggleSleepFromWidget(babyId: baby.id.uuidString, stopEventId: nil)
        await launch.value
        let zone = try #require(try env.store.activeHousehold()).zoneName
        let sleepId = try #require(try env.store.today(babyId: baby.id).lastSleep?.eventId)
        #expect(cloud.value("startTime", record: "event-\(sleepId)", zone: zone) != nil)

        await session.toggleSleepFromWidget(babyId: baby.id.uuidString, stopEventId: sleepId)
        await turns()
        #expect(cloud.value("endTime", record: "event-\(sleepId)", zone: zone) != nil)
    }

    /// The previous version's widget wrote to the store itself and queued the sleep for the app.
    @Test func whatThePreviousVersionsWidgetQueuedIsSentAfterTheUpdate() async throws {
        let cloud = InMemoryCloud()
        let env = try LocalTestEnv()
        let baby = try env.seedBaby()
        let transport = InMemoryCloudTransport(cloud: cloud, peer: "Alex", scope: .private)
        let before = CloudSyncManager(
            store: env.store, transports: [.private: transport], accountStatus: { .available })
        await before.start()
        let sleep = try env.store.startSleep(babyId: baby.id)
        await turns()
        let id = try #require(UUID(uuidString: sleep.id))
        let event = try #require(
            try env.store.context.fetch(FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == id })).first)
        event.endTime = event.startTime.addingTimeInterval(600)
        try env.store.context.save()
        env.defaults.set([sleep.id], forKey: "babytabs-widget-pending-sync-events")

        let sync = CloudSyncManager(
            store: env.store, transports: [.private: transport], accountStatus: { .available })
        await AppSession(store: env.store, profile: env.profile, sync: sync).start()
        let zone = try #require(try env.store.activeHousehold()).zoneName
        #expect(cloud.value("endTime", record: "event-\(sleep.id)", zone: zone) as? Date == event.endTime)
        #expect(env.defaults.stringArray(forKey: "babytabs-widget-pending-sync-events") == nil)
    }

    @Test func aRemindersStartSleepAndVitaminDAreSent() async throws {
        let (cloud, a, _, baby) = try await sharedPair()
        let session = AppSession(store: a.store, profile: a.env.profile, sync: a.manager)
        let zone = try a.activeHousehold().zoneName
        let before = cloud.recordCount(zone: zone)
        await session.handleReminder(.startSleep(babyId: baby.id))
        await session.handleReminder(.logVitaminD(babyId: baby.id))
        await turns()
        #expect(cloud.recordCount(zone: zone) == before + 2)
    }

    @Test func aRemoteStopHasRemovedTheCardWhenTheFetchEnds() async throws {
        let (_, a, b, baby) = try await sharedPair()
        let client = FakeSleepLiveActivityClient()
        let reloader = FakeWidgetReloader()
        let session = AppSession(
            store: a.store, profile: a.env.profile, sync: a.manager, liveActivity: client, widgetReloader: reloader)
        let sleep = try await session.startSleep(babyId: baby.id)
        await session.liveActivities?.settle()
        #expect(client.cards.count == 1)
        await a.sync()
        await b.sync()
        b.advance(600)
        _ = try b.store.stopSleep(eventId: #require(UUID(uuidString: sleep.id)))
        await b.sync()

        client.endDelay = 20
        reloader.reset()
        // What a silent push runs: the engine's own fetch, not `syncNow`.
        try await a.privateTransport.fetchChanges()
        #expect(client.cards.isEmpty)
        #expect(reloader.reloads > 0)
    }
}

/// Changes to what had already been uploaded, made while sync isn't active (SWF-186).
@MainActor
struct CloudSyncWaitingChangesTests {
    /// `change` while `status` keeps `peer` out of iCloud, then iCloud is back.
    private func away(
        _ peer: SyncPeer, _ status: CKAccountStatus = .noAccount, _ change: () throws -> Void
    ) async throws {
        try await signedOut(peer, status, change)
        peer.account = .available
        await peer.manager.resume()
        #expect(peer.manager.isActive)
    }

    private func signedOut(
        _ peer: SyncPeer, _ status: CKAccountStatus = .noAccount, _ change: () throws -> Void
    ) async throws {
        peer.account = status
        await peer.manager.resume()
        #expect(!peer.manager.isActive)
        try change()
    }

    private func rename(_ baby: Baby, to name: String, on store: LocalStore) throws {
        _ = try store.updateBaby(
            id: baby.id, name: name, birthDate: baby.birthDate, dueDate: nil, avatarColor: .peach)
    }

    private func babyName(_ peer: SyncPeer) throws -> String? { try peer.store.household()?.babies.first?.name }

    private func liveMarks(_ peer: SyncPeer) throws -> [Int: String] {
        let marks = try peer.store.context.fetch(FetchDescriptor<StoredLeapMark>()).filter { $0.deletedAt == nil }
        return Dictionary(uniqueKeysWithValues: marks.map { ($0.leapNumber, $0.mark) })
    }

    private func queue(_ peer: SyncPeer) -> [String]? {
        peer.env.defaults.stringArray(forKey: SharedStorage.pendingSyncKey)
    }

    @Test(arguments: [CKAccountStatus.noAccount, .restricted, .temporarilyUnavailable])
    func aChangedBabyArrives(_ status: CKAccountStatus) async throws {
        let (_, a, b, baby) = try await sharedPair()
        a.advance(60)
        try await away(a, status) { try rename(baby, to: "Renamed", on: a.store) }
        await b.sync()
        #expect(try babyName(b) == "Renamed")
        #expect(!a.manager.hasUnsentChanges)
        #expect(queue(a) == nil)

        // And survives the other parent's next edit of the same baby.
        b.advance(120)
        _ = try b.store.updateBaby(
            id: baby.id, name: "Renamed", birthDate: baby.birthDate, dueDate: "2026-06-10", avatarColor: .sage)
        await b.sync()
        await a.sync()
        #expect(try babyName(a) == "Renamed")
    }

    @Test func changedTrackingArrives() async throws {
        let (_, a, b, _) = try await sharedPair()
        a.advance(60)
        try await away(a) {
            var preferences = try #require(try a.store.household()?.preferences)
            preferences.trackDiaper = false
            _ = try a.store.updatePreferences(preferences)
        }
        await b.sync()
        #expect(try b.store.household()?.preferences?.trackDiaper == false)
    }

    @Test func changedAndClearedLeapMarksArrive() async throws {
        let (_, a, b, baby) = try await sharedPair()
        for leap in 1...2 { _ = try a.store.setLeapMark(babyId: baby.id, leapNumber: leap, mark: .inProgress) }
        await a.sync()
        await b.sync()
        a.advance(60)
        try await away(a) {
            _ = try a.store.setLeapMark(babyId: baby.id, leapNumber: 1, mark: .completed)
            _ = try a.store.clearLeapMark(babyId: baby.id, leapNumber: 2)
        }
        await b.sync()
        #expect(try liveMarks(b) == [1: LeapMark.completed.rawValue])
    }

    @Test func aRemovedBabyGoesWithItsLogs() async throws {
        let (_, a, b, baby) = try await sharedPair()
        for peer in [a, b] {
            _ = try peer.store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small)
            await peer.sync()
        }
        await a.sync()
        #expect(try liveEvents(b, type: .diaper).count == 2)
        a.advance(60)
        try await away(a) { try a.store.removeBaby(id: baby.id) }
        await b.sync()
        #expect(try b.store.household()?.babies.isEmpty == true)
        #expect(try liveEvents(b, type: .diaper).isEmpty)
    }

    @Test func aDeletedHouseholdIsDeletedForEveryone() async throws {
        let (cloud, a, b, baby) = try await sharedPair()
        let zone = try a.activeHousehold().zoneName
        _ = try a.store.logDiaper(babyId: baby.id, pee: true, poop: false, size: .small)
        await a.sync()
        a.advance(60)
        try await away(a) { try a.store.deleteHousehold() }
        await b.sync()
        #expect(!cloud.hasZone(zone))
        #expect(try b.store.household() == nil)
        #expect(!a.manager.hasUnsentChanges)
        #expect(queue(a) == nil)
    }

    /// The other parent's change is fetched while the delete still waits.
    @Test func aDeletedHouseholdDoesNotComeBack() async throws {
        let (cloud, a, b, _) = try await sharedPair()
        let zone = try a.activeHousehold().zoneName
        try await signedOut(a) { try a.store.deleteHousehold() }
        b.advance(60)
        var preferences = try #require(try b.store.household()?.preferences)
        preferences.trackDiaper = false
        _ = try b.store.updatePreferences(preferences)
        await b.sync()
        try await a.privateTransport.fetchChanges()
        #expect(try a.store.household() == nil)
        a.account = .available
        await a.manager.resume()
        #expect(!cloud.hasZone(zone))
        #expect(try a.store.household() == nil)
    }

    /// Terminated between the change and signing in.
    @Test func changesSurviveARelaunch() async throws {
        let cloud = InMemoryCloud()
        let env = try LocalTestEnv()
        let baby = try env.seedBaby()
        let transports: [CloudScope: any CloudSyncTransport] = [
            .private: InMemoryCloudTransport(cloud: cloud, peer: "Alex", scope: .private)
        ]
        func launch(_ status: CKAccountStatus) async -> CloudSyncManager {
            let manager = CloudSyncManager(store: env.store, transports: transports, accountStatus: { status })
            await manager.start()
            return manager
        }
        // Each manager is gone after its block, like the terminated app.
        do { _ = await launch(.available) }
        let zone = try #require(try env.store.activeHousehold()).zoneName
        let record = CloudRecordMapper.recordName(baby: baby.id)
        do {
            let signedOut = await launch(.noAccount)
            try rename(baby, to: "Renamed", on: env.store)
            #expect(!signedOut.isActive)
        }
        #expect(cloud.value("name", record: record, zone: zone) as? String == baby.name)
        _ = await launch(.available)
        #expect(cloud.value("name", record: record, zone: zone) as? String == "Renamed")
    }

    /// Changed while iOS is still answering whether there is an account.
    @Test func aChangeDuringLaunchArrives() async throws {
        let cloud = InMemoryCloud()
        let env = try LocalTestEnv()
        let baby = try env.seedBaby()
        let transports: [CloudScope: any CloudSyncTransport] = [
            .private: InMemoryCloudTransport(cloud: cloud, peer: "Alex", scope: .private)
        ]
        do {
            let first = CloudSyncManager(store: env.store, transports: transports, accountStatus: { .available })
            await first.start()
        }
        let zone = try #require(try env.store.activeHousehold()).zoneName
        let next = CloudSyncManager(
            store: env.store, transports: transports,
            accountStatus: {
                try rename(baby, to: "Renamed", on: env.store)
                return .available
            })
        #expect(next.status == .starting)
        await next.start()
        let record = CloudRecordMapper.recordName(baby: baby.id)
        #expect(cloud.value("name", record: record, zone: zone) as? String == "Renamed")
    }

    @Test(arguments: [true, false])
    func whenBothChangedTheBabyTheLatestEditWins(aIsLatest: Bool) async throws {
        let (_, a, b, baby) = try await sharedPair()
        a.advance(aIsLatest ? 120 : 60)
        b.advance(aIsLatest ? 60 : 120)
        try await signedOut(a) { try rename(baby, to: "From A", on: a.store) }
        try rename(baby, to: "From B", on: b.store)
        await b.sync()
        a.account = .available
        await a.manager.resume()
        await a.sync()
        await b.sync()
        for peer in [a, b] { #expect(try babyName(peer) == (aIsLatest ? "From A" : "From B")) }
        #expect(queue(a) == nil)
    }

    @Test(arguments: [true, false])
    func whenBothChangedALeapTheLatestMarkWins(aIsLatest: Bool) async throws {
        let (_, a, b, baby) = try await sharedPair()
        _ = try a.store.setLeapMark(babyId: baby.id, leapNumber: 1, mark: .inProgress)
        await a.sync()
        await b.sync()
        a.advance(aIsLatest ? 120 : 60)
        b.advance(aIsLatest ? 60 : 120)
        try await signedOut(a) { _ = try a.store.setLeapMark(babyId: baby.id, leapNumber: 1, mark: .completed) }
        _ = try b.store.clearLeapMark(babyId: baby.id, leapNumber: 1)
        await b.sync()
        a.account = .available
        await a.manager.resume()
        await a.sync()
        await b.sync()
        for peer in [a, b] { #expect(try liveMarks(peer) == (aIsLatest ? [1: LeapMark.completed.rawValue] : [:])) }
    }

    /// iCloud is temporarily unavailable, but the engine still delivers a fetch.
    @Test func aFetchWhileAwayDoesNotOverwriteAWaitingChange() async throws {
        let (_, a, b, baby) = try await sharedPair()
        b.advance(60)
        try rename(baby, to: "From B", on: b.store)
        await b.sync()
        a.advance(120)
        try await signedOut(a, .temporarilyUnavailable) { try rename(baby, to: "From A", on: a.store) }
        try await a.privateTransport.fetchChanges()
        #expect(try babyName(a) == "From A")
        a.account = .available
        await a.manager.resume()
        await b.sync()
        #expect(try babyName(b) == "From A")
    }

    @Test func aWaitingChangeIsNotUpToDate() async throws {
        let (_, a, b, baby) = try await sharedPair()
        a.advance(60)
        a.offline = true
        try await away(a) { try rename(baby, to: "Renamed", on: a.store) }
        #expect(a.manager.status == .available)
        #expect(a.manager.hasUnsentChanges)
        a.offline = false
        await a.sync()
        #expect(!a.manager.hasUnsentChanges)
        await b.sync()
        #expect(try babyName(b) == "Renamed")
    }

    /// `CKSyncEngine` clears what it held when the account changes, also after the app already saw the
    /// account and handed the changes over.
    @Test func theEngineForgettingItsQueueLosesNothing() async throws {
        let (_, a, b, baby) = try await sharedPair()
        a.advance(60)
        a.offline = true
        try await away(a) { try rename(baby, to: "Renamed", on: a.store) }
        a.privateTransport.forgetPendingChanges()
        #expect(!a.privateTransport.hasPendingChanges)
        a.manager.pendingChangesChanged()
        #expect(a.manager.hasUnsentChanges, "nothing in the engine, but the change is still waiting")
        await a.manager.accountChanged()
        a.offline = false
        await a.sync()
        await b.sync()
        #expect(try babyName(b) == "Renamed")
        #expect(queue(a) == nil)
    }

    /// A dose keeps its row but takes the other parent's event id when theirs was earlier.
    @Test func aWaitingVitaminDLeavesTheQueue() async throws {
        let (_, a, b, baby) = try await sharedPair()
        let dose = try a.store.logVitaminD(babyId: baby.id)
        await a.sync()
        await b.sync()
        a.advance(60)
        try await away(a) { try a.store.deleteEvent(eventId: #require(UUID(uuidString: dose.id))) }
        await b.sync()
        #expect(try liveEvents(b, type: .vitamind).isEmpty)
        #expect(queue(a) == nil)
        #expect(!a.manager.hasUnsentChanges)
    }
}
