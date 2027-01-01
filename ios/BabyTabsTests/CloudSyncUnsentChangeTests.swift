import BabyTabsCore
import CloudKit
import Foundation
import Testing

@testable import BabyTabs

// SWF-222: Finish was saved, then sync put the running feed back.

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CloudSyncUnsentChangeTests {
    /// A household's delete removes its zone instead of saving a record (`aDeletedHouseholdDoesNotComeBack`).
    enum Change: CaseIterable {
        case household, baby, babyDelete, event, eventDelete, leapMark, leapMarkDelete
    }

    private func turns() async { for _ in 0..<200 { await Task.yield() } }

    /// The record `change` is about, and the change itself.
    private func prepare(_ change: Change, _ phones: Phones) throws -> (name: String, make: () throws -> Void) {
        let store = phones.mine.store
        let baby = phones.baby.id
        switch change {
        case .household:
            return (
                CloudRecordMapper.recordName(household: try phones.mine.activeHousehold().id),
                {
                    var preferences = try #require(try store.household()?.preferences)
                    preferences.trackDiaper = false
                    _ = try store.updatePreferences(preferences)
                }
            )
        case .baby, .babyDelete:
            return (
                CloudRecordMapper.recordName(baby: baby),
                {
                    if change == .babyDelete { return try store.removeBaby(id: baby) }
                    try rename(phones.mine, baby, "Renamed")
                }
            )
        case .event, .eventDelete:
            let feed = try startFeed(phones)
            return (
                recordName(feed),
                {
                    if change == .eventDelete { return try store.deleteEvent(eventId: feed) }
                    _ = try store.finishBreast(eventId: feed)
                }
            )
        case .leapMark, .leapMarkDelete:
            _ = try store.setLeapMark(babyId: baby, leapNumber: 1, mark: .inProgress)
            return (
                CloudRecordMapper.recordName(leapMarkBaby: baby, leapNumber: 1),
                {
                    if change == .leapMarkDelete {
                        _ = try store.clearLeapMark(babyId: baby, leapNumber: 1)
                    } else {
                        _ = try store.setLeapMark(babyId: baby, leapNumber: 1, mark: .completed)
                    }
                }
            )
        }
    }

    private func startFeed(_ phones: Phones) throws -> UUID {
        try #require(UUID(uuidString: phones.mine.store.startBreast(babyId: phones.baby.id, side: .left).eventId))
    }

    private func recordName(_ feed: UUID) -> String { "event-\(feed.uuidString.lowercased())" }

    private func rename(_ peer: SyncPeer, _ baby: UUID, _ name: String) throws {
        _ = try peer.store.updateBaby(id: baby, name: name, birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage)
    }

    private func babyName(_ peer: SyncPeer) throws -> String? { try peer.store.household()?.babies.first?.name }

    private func today(_ phones: Phones) async -> TodayStore {
        let peer = phones.mine
        let now = phones.start.addingTimeInterval(420)
        let today = TodayStore(
            session: AppSession(store: peer.store, profile: peer.env.profile, sync: peer.manager),
            defaults: peer.env.defaults, clock: { now })
        await today.start()
        return today
    }

    private func isFeeding(_ today: TodayStore) async throws -> Bool {
        await today.refresh()
        guard case .loaded(let view) = today.content else {
            Issue.record("Today didn't load")
            return false
        }
        return view.activeBreastfeed != nil
    }

    private func fetch(_ record: CKRecord, _ phones: Phones) {
        phones.mine.manager.didFetch(records: [record], deletions: [], scope: .private)
    }

    // MARK: Her feed

    /// AC1.
    @Test func aRunningCopyBeforeTheFinishIsConfirmedLeavesTheFeedFinished() async throws {
        let phones = try await Phones()
        let feed = try startFeed(phones)
        await phones.mine.sync()
        let today = await today(phones)
        #expect(try await isFeeding(today))
        let running = try phones.cloudCopy(recordName(feed))
        phones.advance(420)
        phones.mine.privateTransport.beforeSentEvent = { fetch(running, phones) }

        let drawer = BreastfeedModel(store: today)
        await drawer.load()
        await drawer.finish()
        await turns()

        #expect(phones.mine.privateTransport.beforeSentEvent == nil, "the copy arrived")
        #expect(try phones.stored(recordName(feed))[CloudSchema.Field.endTime] != nil)
        #expect(try await !isFeeding(today))
        #expect(try phones.cloudCopy(recordName(feed))[CloudSchema.Field.endTime] != nil)
    }

    /// AC2.
    @Test func aFinishDuringTheSendOfTheStartReachesICloud() async throws {
        let phones = try await Phones()
        let feed = try startFeed(phones)
        let today = await today(phones)
        phones.advance(420)
        phones.mine.privateTransport.whileSending = { _ = try? phones.mine.store.finishBreast(eventId: feed) }

        await phones.mine.sync()
        await turns()

        #expect(try phones.stored(recordName(feed))[CloudSchema.Field.endTime] != nil)
        #expect(try await !isFeeding(today))
        #expect(try phones.cloudCopy(recordName(feed))[CloudSchema.Field.endTime] != nil)
        #expect(!phones.mine.manager.hasUnsentChanges)
    }

    /// Each tap lands in the send of the one before.
    @Test func everySegmentTappedDuringSendsReachesICloud() async throws {
        let phones = try await Phones()
        let feed = try startFeed(phones)
        let store = phones.mine.store
        let taps: [() throws -> Void] = [
            { _ = try store.switchBreast(eventId: feed) },
            { _ = try store.pauseBreast(eventId: feed) },
            { _ = try store.resumeBreast(eventId: feed, side: .left) },
            { _ = try store.finishBreast(eventId: feed) },
        ]
        let id = CKRecord.ID(recordName: recordName(feed), zoneID: phones.zone)
        for tap in taps {
            #expect(phones.mine.privateTransport.isPending(id), "the change before is on its way")
            phones.mine.privateTransport.whileSending = {
                phones.advance(60)
                #expect(throws: Never.self) { try tap() }
            }
            try await phones.mine.privateTransport.sendChanges()
        }
        await turns()

        let sent = try phones.cloudCopy(recordName(feed))
        #expect(CloudConflictResolver.sameValues(sent, try phones.stored(recordName(feed))))
        let payload = LocalEventJSON.decode(
            BreastFeedPayload.self, from: try #require(sent[CloudSchema.Field.data] as? String))
        #expect(payload?.segments.map(\.side) == [.left, .right, .left])
        #expect(payload?.segments.allSatisfy { $0.endedAt != nil } == true)
        #expect(sent[CloudSchema.Field.endTime] as? Date == phones.mine.clock.now)
    }

    /// The other phone switches side while this one's finish is on its way.
    @Test func aSwitchElsewhereDuringTheSendOfTheFinishIsMerged() async throws {
        let phones = try await Phones()
        let feed = try startFeed(phones)
        await phones.mine.sync()
        await phones.other.sync()
        phones.advance(300)
        _ = try phones.other.store.switchBreast(eventId: feed)
        phones.advance(120)
        _ = try phones.mine.store.finishBreast(eventId: feed)
        let other = phones.other.sharedTransport
        let copy = try #require(
            phones.other.manager.recordToSave(
                CKRecord.ID(recordName: recordName(feed), zoneID: phones.zone), scope: .shared)
        )
        phones.mine.privateTransport.whileSending = {
            _ = phones.cloud.save(copy, by: "Sam", device: other.device, scope: .shared)
        }

        await phones.mine.sync()
        await turns()
        await phones.other.sync()

        for peer in [phones.mine, phones.other] {
            let event = try #require(
                try peer.store.events(babyId: phones.baby.id, date: "2026-07-15").first {
                    $0.id == feed.uuidString.lowercased()
                })
            #expect(event.endTime != nil)
        }
        let sent = try phones.cloudCopy(recordName(feed))
        let payload = LocalEventJSON.decode(
            BreastFeedPayload.self, from: try #require(sent[CloudSchema.Field.data] as? String))
        #expect(payload?.segments.map(\.side) == [.left, .right])
    }

    // MARK: Every record type

    /// AC3, as AC1.
    @Test(arguments: Change.allCases)
    func aSameVersionCopyUndoesNothing(change: Change) async throws {
        let phones = try await Phones()
        let (name, make) = try prepare(change, phones)
        await phones.mine.sync()
        let old = try phones.cloudCopy(name)
        phones.advance(60)
        try make()
        let changed = try phones.stored(name)
        #expect(!CloudConflictResolver.sameValues(changed, old))
        phones.mine.privateTransport.beforeSentEvent = { fetch(old, phones) }

        // Only the send: a fetch after it would bring the change back from iCloud.
        try await phones.mine.privateTransport.sendChanges()

        #expect(CloudConflictResolver.sameValues(try phones.stored(name), changed))
        #expect(CloudConflictResolver.sameValues(try phones.cloudCopy(name), changed))
    }

    /// AC3, as AC2: also when iCloud hands back what was just sent before confirming it.
    @Test(arguments: Change.allCases, [true, false])
    func aChangeDuringASendIsSentToo(change: Change, echoed: Bool) async throws {
        let phones = try await Phones()
        let (name, make) = try prepare(change, phones)
        // An earlier change to the same record, so that it is on its way.
        switch change {
        case .household: _ = try phones.mine.store.updatePreferences(.default)
        case .baby, .babyDelete: try rename(phones.mine, phones.baby.id, "First")
        case .event, .eventDelete, .leapMark, .leapMarkDelete: break
        }
        phones.advance(60)
        phones.mine.privateTransport.whileSending = { #expect(throws: Never.self) { try make() } }
        if echoed {
            phones.mine.privateTransport.beforeSentEvent = {
                #expect(throws: Never.self) { fetch(try phones.cloudCopy(name), phones) }
            }
        }

        try await phones.mine.privateTransport.sendChanges()
        let changed = try phones.stored(name)
        #expect(!CloudConflictResolver.sameValues(changed, try phones.cloudCopy(name)))
        await turns()

        #expect(CloudConflictResolver.sameValues(try phones.stored(name), changed))
        #expect(CloudConflictResolver.sameValues(try phones.cloudCopy(name), changed))
        #expect(!phones.mine.manager.hasUnsentChanges)
    }

    /// Nothing new in a version this iPhone had, even when the other phone's clock, ahead, dated it later.
    @Test func aSameVersionCopyFromAFastClockDoesNotUndoAWaitingChange() async throws {
        let phones = try await Phones()
        phones.other.advance(3600)
        try rename(phones.other, phones.baby.id, "Other")
        await phones.syncFromOther()
        let copy = try phones.cloudCopy(CloudRecordMapper.recordName(baby: phones.baby.id))
        phones.mine.offline = true
        try rename(phones.mine, phones.baby.id, "Mine")
        fetch(copy, phones)
        #expect(try babyName(phones.mine) == "Mine")
    }

    /// The other phone built on what this one sent, and its copy overtakes the confirmation.
    @Test func aNewerCopyBeforeTheConfirmationStays() async throws {
        let phones = try await Phones()
        let name = CloudRecordMapper.recordName(baby: phones.baby.id)
        try rename(phones.mine, phones.baby.id, "Mine")
        var newer: CKRecord?
        phones.mine.privateTransport.beforeSentEvent = {
            guard let sent = phones.cloud.record(name, zone: phones.zone.zoneName), let date = sent.modificationDate
            else { return }
            sent[CloudSchema.Field.name] = "Other"
            // Its clock is behind.
            sent[CloudSchema.Field.updatedAt] = phones.start.addingTimeInterval(-600)
            let copy = sent.modified(at: date.addingTimeInterval(0.5))
            newer = copy
            fetch(copy, phones)
        }

        try await phones.mine.privateTransport.sendChanges()

        #expect(try babyName(phones.mine) == "Other")
        #expect(try phones.stored(name).modificationDate == #require(newer).modificationDate)
        #expect(!phones.mine.privateTransport.hasPendingChanges)
    }

    // MARK: No needless sends

    /// AC4: iCloud keeps milliseconds, this iPhone more.
    @Test(arguments: [true, false])
    func whatDidNotChangeIsNotSentAgain(rounded: Bool) async throws {
        let phones = try await Phones()
        await turns()
        phones.advance(0.123456)
        let feed = try startFeed(phones)
        let id = CKRecord.ID(recordName: recordName(feed), zoneID: phones.zone)
        let transport = phones.mine.privateTransport
        await turns()
        let sent = try phones.cloudCopy(recordName(feed))
        if rounded {
            for key in sent.allKeys() {
                guard let date = sent[key] as? Date else { continue }
                sent[key] = Date(
                    timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate * 1000).rounded() / 1000)
            }
            #expect(!CloudConflictResolver.sameValues(sent, try phones.stored(recordName(feed))))
        }
        let sends = transport.sends

        phones.mine.manager.didSend(saved: [sent], failed: [], scope: .private)
        fetch(sent, phones)
        await turns()

        #expect(!transport.isPending(id))
        #expect(transport.sends == sends)
    }

    /// A change that lands in a send which fails for good still gets its own try.
    @Test func aChangeDuringASendThatIsRejectedIsSent() async throws {
        let phones = try await Phones()
        try rename(phones.mine, phones.baby.id, "Rejected")
        phones.cloud.failNextSave = CKError(.invalidArguments)
        phones.advance(60)
        phones.mine.privateTransport.whileSending = { try? rename(phones.mine, phones.baby.id, "Accepted") }
        try await phones.mine.privateTransport.sendChanges()
        await turns()
        let name = CloudRecordMapper.recordName(baby: phones.baby.id)
        #expect(try phones.cloudCopy(name)[CloudSchema.Field.name] as? String == "Accepted")
    }
}
