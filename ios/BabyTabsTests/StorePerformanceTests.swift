import BabyTabsCore
import CloudKit
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

/// A made-up household the size of a real imported backup: 140 days, ~1,900 live events and some
/// soft-deleted ones. Generated in code, so no real family data is involved.
@MainActor
private struct ImportedHousehold {
    nonisolated static let firstDay = APIDate.parse("2026-01-15T00:00:00Z")!
    nonisolated static let days = 140
    nonisolated static let now = firstDay.addingTimeInterval(Double(days - 1) * 86_400 + 20 * 3_600)

    let peer: SyncPeer
    let baby: Baby
    let liveEvents: Int

    init() async throws {
        peer = try await SyncPeer("Alex", cloud: InMemoryCloud(), now: Self.now)
        baby = try peer.env.seedBaby(name: "Test Baby", birthDate: "2026-01-15")
        let context = peer.store.context
        let span = Double(Self.days - 1) * 86_400 + 19 * 3_600
        var live = 0
        let babyId = baby.id

        func add(
            _ type: LocalEventType, _ count: Int, every offset: (Int) -> TimeInterval, duration: TimeInterval?,
            data: (Date) -> String, eventDate: (Int, Date) -> String? = { _, _ in nil }
        ) {
            for i in 0..<count {
                let start = Self.firstDay.addingTimeInterval(offset(i))
                context.insert(
                    StoredEvent(
                        babyId: babyId, type: type.rawValue, startTime: start,
                        endTime: duration.map { start.addingTimeInterval($0) },
                        createdAt: start, updatedAt: start, loggedByName: "Alex",
                        eventDate: eventDate(i, start), dataJSON: data(start)
                    ))
                live += 1
            }
        }
        func breast(_ start: Date) -> String {
            LocalEventJSON.encode(
                BreastFeedPayload(segments: [
                    BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(600)),
                    BreastSegment(
                        side: .right, startedAt: start.addingTimeInterval(600), endedAt: start.addingTimeInterval(1_200)
                    ),
                ]))
        }
        add(.breast, 1_400, every: { span * Double($0) / 1_400 }, duration: 1_200, data: breast)
        add(.sleep, 360, every: { span * Double($0) / 360 + 1_800 }, duration: 5_400, data: { _ in "{}" })
        // Vitamin D on the last 120 days; half carry `eventDate`, half rely on `startTime`.
        add(
            .vitamind, 120, every: { Double(20 + $0) * 86_400 + 8 * 3_600 }, duration: 0,
            data: { _ in LocalEventJSON.encode(VitaminDPayload(drops: 5)) },
            eventDate: { i, start in i.isMultiple(of: 2) ? AppTimeZone.appDateString(at: start) : nil })
        add(
            .diaper, 20, every: { Double($0 * 7) * 86_400 + 12 * 3_600 }, duration: 0,
            data: { _ in LocalEventJSON.encode(DiaperPayload(pee: true, poop: false, size: .small)) })
        add(
            .weight, 15, every: { Double($0 * 9) * 86_400 + 10 * 3_600 }, duration: nil,
            data: { _ in LocalEventJSON.encode(WeightPayload(grams: 3_500)) })
        // Soft-deleted rows, including a deleted vitamin D dose on a day that also has a live one.
        for i in 0..<90 {
            let start = Self.firstDay.addingTimeInterval(Double(20 + i) * 86_400 + 8 * 3_600 + 60)
            let type: LocalEventType = i < 10 ? .vitamind : (i.isMultiple(of: 2) ? .breast : .sleep)
            context.insert(
                StoredEvent(
                    babyId: babyId, type: type.rawValue, startTime: start, endTime: start.addingTimeInterval(600),
                    createdAt: start, updatedAt: start.addingTimeInterval(-60), deletedAt: start.addingTimeInterval(60),
                    dataJSON: type == .breast ? breast(start) : "{}"
                ))
        }
        context.insert(StoredLeapMark(babyId: babyId, leapNumber: 1, mark: LeapMark.completed.rawValue))
        try context.save()
        liveEvents = live
    }

    /// Every record an import hands to CloudKit: household, baby, leap mark and live events.
    func recordIDs() throws -> [CKRecord.ID] {
        let household = try peer.activeHousehold()
        let zone = CloudRecordMapper.zoneID(for: household)
        let events = try peer.store.context.fetch(FetchDescriptor<StoredEvent>()).filter { $0.deletedAt == nil }
        return [
            CKRecord.ID(recordName: CloudRecordMapper.recordName(household: household.id), zoneID: zone),
            CKRecord.ID(recordName: CloudRecordMapper.recordName(baby: baby.id), zoneID: zone),
            CKRecord.ID(recordName: CloudRecordMapper.recordName(leapMarkBaby: baby.id, leapNumber: 1), zoneID: zone),
        ] + events.map { CKRecord.ID(recordName: CloudRecordMapper.recordName(for: $0), zoneID: zone) }
    }
}

/// Median of 3 runs, like `SleepPredictionEngineTests.performance()`.
@MainActor
private func median(_ label: String, _ body: () async throws -> Void) async rethrows -> Duration {
    let clock = ContinuousClock()
    var runs: [Duration] = []
    for _ in 0..<3 {
        let start = clock.now
        try await body()
        runs.append(clock.now - start)
    }
    runs.sort()
    print("\(label): \(runs[1]) (median of \(runs))")
    return runs[1]
}

// Regression guards, not benchmarks: limits are loose because CI runs Debug builds ~5x slower,
// but they catch the O(n) full-table fetch per lookup (O(n^2) per sync pass) coming back.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(10)))
struct StorePerformanceTests {
    @Test("uploading and confirming an imported history takes under 3 s each")
    func syncUpload() async throws {
        let household = try await ImportedHousehold()
        #expect(household.liveEvents >= 1_900)
        let ids = try household.recordIDs()
        let manager = household.peer.manager
        let clock = ContinuousClock()

        var records: [CKRecord] = []
        let upload = clock.measure {
            records = ids.compactMap { manager.recordToSave($0, scope: .private) }
        }
        print("recordToSave: \(ids.count) records in \(upload)")
        #expect(records.count == ids.count)
        #expect(upload < .seconds(3), "took \(upload)")

        let confirm = clock.measure {
            manager.didSend(saved: records, failed: [], scope: .private)
        }
        print("didSend: \(records.count) records in \(confirm)")
        let unsynced = try household.peer.store.context.fetch(FetchDescriptor<StoredEvent>())
            .filter { $0.deletedAt == nil && $0.ckSystemFields == nil }
        #expect(unsynced.isEmpty)
        #expect(confirm < .seconds(3), "took \(confirm)")

        // The other caregiver's device receives the whole history in one fetch batch.
        let receiver = try await SyncPeer("Sam", cloud: InMemoryCloud(), now: ImportedHousehold.now)
        let receive = clock.measure {
            receiver.manager.didFetch(records: records, deletions: [], scope: .shared)
        }
        print("didFetch: \(records.count) records in \(receive)")
        let received = try receiver.store.context.fetch(FetchDescriptor<StoredEvent>()).count
        #expect(received == household.liveEvents)
        #expect(receive < .seconds(3), "took \(receive)")
    }

    @Test("Today refreshes, and logs a diaper, in under 100 ms")
    func todayRefresh() async throws {
        let household = try await ImportedHousehold()
        let env = household.peer.env
        let today = TodayStore(session: env.session, defaults: env.defaults, clock: { ImportedHousehold.now })
        await today.start()
        guard case .loaded = today.content else {
            Issue.record("Today did not load: \(today.content)")
            return
        }

        let refresh = await median("TodayStore.refresh") { await today.refresh() }
        #expect(refresh < .milliseconds(100), "took \(refresh)")

        let diaper = try await median("logDiaper + refresh") {
            _ = try env.store.logDiaper(babyId: household.baby.id, pee: true, poop: false, size: .small)
            await today.refresh()
        }
        #expect(diaper < .milliseconds(100), "took \(diaper)")
    }

    @Test("Feed recommendation under 30 ms, 90-day charts under 500 ms")
    func feedAndCharts() async throws {
        let household = try await ImportedHousehold()
        let store = household.peer.store
        let babyId = household.baby.id
        let endDate = AppTimeZone.appDateString(at: ImportedHousehold.now)

        let recommend = try await median("breastRecommendation") { _ = try store.breastRecommendation(babyId: babyId) }
        #expect(try store.breastRecommendation(babyId: babyId)?.side == .right)
        #expect(recommend < .milliseconds(30), "took \(recommend)")

        // Breastfeeding history is mostly decoding each feed's JSON payload, so these only catch a
        // blowup; the timings are printed to compare runs.
        // Trends reads twice its range, for the comparison.
        let since = try AppTimeZone.addDays(-180, to: endDate)
        func rule() throws -> BabyDays {
            try store.babyDays(babyId: babyId, date: since, throughNow: true, now: ImportedHousehold.now)
        }
        let sleep = try await median("sleepHistory 90 d") {
            _ = try store.sleepHistory(babyId: babyId, endDate: endDate, days: .ninety, rule: rule())
        }
        #expect(sleep < .milliseconds(500), "took \(sleep)")
        let pattern = try await median("Sleep page 90 d") {
            _ = SleepPatternStats(rule: try rule(), days: 90, ageDays: 200)
        }
        #expect(pattern < .milliseconds(500), "took \(pattern)")
        let breast = try await median("Breastfeeding page 90 d") {
            _ = BreastfeedingStats(
                feeds: try store.finishedBreastfeeds(babyId: babyId, since: since), rule: try rule(), days: 90)
        }
        #expect(breast < .milliseconds(500), "took \(breast)")
    }
}
