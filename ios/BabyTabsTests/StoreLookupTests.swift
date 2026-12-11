import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// Pins the lookups that moved from Swift filters to SwiftData predicates: per-baby scoping,
/// soft-deleted rows, and the Vitamin D record-name tie-break.
@MainActor
struct StoreLookupTests {
    private let now = APIDate.parse("2026-08-10T10:00:00Z")!

    @Test func readsOneBabyOnlyWhenTwoShareAHousehold() throws {
        let env = try LocalTestEnv(now: { now })
        let first = try env.seedBaby(name: "Ada", birthDate: "2026-06-01")
        let second = try env.seedBaby(name: "Bo", birthDate: "2026-06-01")
        let earlier = now.addingTimeInterval(-3_600)
        _ = try env.store.logDiaper(babyId: first.id, pee: true, poop: false, size: .small, changedAt: earlier)
        _ = try env.store.logBottle(babyId: first.id, amountMl: 90, fedAt: earlier)
        _ = try env.store.logWeight(babyId: first.id, measuredOn: "2026-08-09", grams: 4_000)
        _ = try env.store.startSleep(babyId: second.id)
        _ = try env.store.logDiaper(babyId: second.id, pee: false, poop: true, size: .large)

        let today = try env.store.today(babyId: first.id, date: "2026-08-10")
        #expect(today.lastSleep == nil)
        #expect(today.diaperCounts.total == 1)
        #expect(today.lastDiaper?.diaperType == .pee)
        #expect(try env.store.events(babyId: first.id, date: "2026-08-10").count == 2)
        #expect(try env.store.weights(babyId: second.id).isEmpty)
        #expect(try env.store.sleepIntervalsForPrediction(babyId: first.id, asOf: now).isEmpty)
        #expect(try env.store.sleepIntervalsForPrediction(babyId: second.id, asOf: now).count == 1)
    }

    @Test func vitaminDRecordPrefersTheLiveDoseOfThatBaby() throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(name: "Ada", birthDate: "2026-06-01")
        let other = try env.seedBaby(name: "Bo", birthDate: "2026-06-01")
        let context = env.store.context
        let morning = APIDate.parse("2026-08-10T06:00:00Z")!
        // No `eventDate`: the record name's day comes from `startTime` in Stockholm time.
        let deleted = StoredEvent(
            babyId: baby.id, type: "vitamind", startTime: morning, updatedAt: morning.addingTimeInterval(600),
            deletedAt: morning)
        let live = StoredEvent(
            babyId: baby.id, type: "vitamind", startTime: morning.addingTimeInterval(60), updatedAt: morning)
        let otherBaby = StoredEvent(
            babyId: other.id, type: "vitamind", startTime: morning, updatedAt: morning.addingTimeInterval(900))
        [deleted, live, otherBaby].forEach(context.insert)
        try context.save()

        let name = CloudRecordMapper.recordName(for: live)
        #expect(name == "vitamind-\(baby.id.uuidString.lowercased())-2026-08-10")
        #expect(try CloudRecordMapper.existingEvent(recordName: name, context: context)?.id == live.id)
    }

    @Test func fetchBatchNamingAnEventTwiceUpdatesOneRowAndHonoursItsDeletion() async throws {
        let peer = try await SyncPeer("Sam", cloud: InMemoryCloud(), now: now)
        let zone = CKRecordZone.ID(zoneName: "household-test", ownerName: "owner")
        let sleep = StoredEvent(babyId: UUID(), type: "sleep", startTime: now)
        let started = CloudRecordMapper.record(for: sleep, zoneID: zone)
        sleep.endTime = now.addingTimeInterval(3_600)
        let stopped = CloudRecordMapper.record(for: sleep, zoneID: zone)
        let context = peer.store.context

        peer.manager.didFetch(records: [started, stopped], deletions: [], scope: .shared)
        let rows = try context.fetch(FetchDescriptor<StoredEvent>())
        #expect(rows.count == 1)
        #expect(rows.first?.endTime == sleep.endTime)

        let other = StoredEvent(babyId: sleep.babyId, type: "diaper", startTime: now)
        let otherRecord = CloudRecordMapper.record(for: other, zoneID: zone)
        peer.manager.didFetch(
            records: [otherRecord], deletions: [otherRecord.recordID, started.recordID], scope: .shared)
        #expect(try context.fetch(FetchDescriptor<StoredEvent>()).isEmpty)
    }

    @Test func eventRecordFindsSavedRowsButNotOnesDeletedSince() throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(name: "Ada", birthDate: "2026-06-01")
        let response = try env.store.logBottle(babyId: baby.id, amountMl: 90, fedAt: now)
        let context = env.store.context
        let name = "event-\(response.id)"

        let stored = try #require(try CloudRecordMapper.existingEvent(recordName: name, context: context))
        stored.deletedAt = now
        // A soft-deleted row is still the record's row; only a hard delete removes it.
        #expect(try CloudRecordMapper.existingEvent(recordName: name, context: context)?.id == stored.id)
        context.delete(stored)
        #expect(try CloudRecordMapper.existingEvent(recordName: name, context: context) == nil)
    }
}
