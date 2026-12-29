import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

@MainActor
struct LocalDomainQueryTests {
    private func makeFixture(now: Date) throws -> (store: LocalStore, babyId: UUID) {
        let container = try LocalModelContainer.make(inMemory: true)
        let store = LocalStore(container: container, caregiverName: { "Martin" }, now: { now })
        let household = StoredHousehold(createdAt: now, updatedAt: now)
        let baby = StoredBaby(
            householdId: household.id,
            name: "Astrid",
            birthDate: "2026-01-01",
            avatarColor: AvatarColor.sage.rawValue,
            createdAt: now,
            updatedAt: now
        )
        store.context.insert(household)
        store.context.insert(baby)
        try store.context.save()
        return (store, baby.id)
    }

    @Test func todaySnapshotAssemblesLatestEverSummariesDateScopedCountsAndYesterdayVitaminD() throws {
        // 2026-07-15 12:00 CEST (10:00Z)
        let now = instant("2026-07-15T10:00:00Z")
        let (store, babyId) = try makeFixture(now: now)

        // Completed sleep from 2 days ago (latest ever)
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "sleep",
                startTime: instant("2026-07-13T10:00:00Z"),
                endTime: instant("2026-07-13T11:30:00Z"),
                dataJSON: "{}"
            ))

        // Completed breastfeed yesterday (latest feed; lastFeed.at must be endTime, not startTime)
        let bfStart = instant("2026-07-14T15:00:00Z")
        let bfEnd = instant("2026-07-14T15:25:00Z")
        let bfPayload = BreastFeedPayload(segments: [
            BreastSegment(side: .left, startedAt: bfStart, endedAt: bfStart.addingTimeInterval(15 * 60)),
            BreastSegment(side: .right, startedAt: bfStart.addingTimeInterval(15 * 60), endedAt: bfEnd),
        ])
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "breast",
                startTime: bfStart,
                endTime: bfEnd,
                dataJSON: LocalEventJSON.encode(bfPayload)
            ))

        // Legacy non-empty diaper today missing `size` -> defaults to `.small`
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "diaper",
                startTime: instant("2026-07-15T06:00:00Z"),
                endTime: instant("2026-07-15T06:00:00Z"),
                dataJSON: #"{"pee":true,"poop":true}"#
            ))
        // Empty diaper today
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "diaper",
                startTime: instant("2026-07-15T05:00:00Z"),
                endTime: instant("2026-07-15T05:00:00Z"),
                dataJSON: #"{"pee":false,"poop":false}"#
            ))
        // Soft-deleted diaper today (excluded)
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "diaper",
                startTime: instant("2026-07-15T08:00:00Z"),
                endTime: instant("2026-07-15T08:00:00Z"),
                deletedAt: now,
                dataJSON: #"{"pee":true,"poop":false,"size":"large"}"#
            ))
        // Yesterday diaper (excluded from today's counts)
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "diaper",
                startTime: instant("2026-07-14T10:00:00Z"),
                endTime: instant("2026-07-14T10:00:00Z"),
                dataJSON: #"{"pee":true,"poop":false,"size":"large"}"#
            ))

        // Vitamin D today with loggedByName
        let vitDAt = instant("2026-07-15T07:00:00Z")
        let vitD = StoredEvent(
            babyId: babyId,
            type: "vitamind",
            startTime: vitDAt,
            endTime: vitDAt,
            loggedByName: "Anna",
            eventDate: "2026-07-15",
            dataJSON: #"{"drops":5}"#
        )
        store.context.insert(vitD)
        try store.context.save()

        let today = try store.today(babyId: babyId, date: "2026-07-15")
        #expect(today.lastSleep?.isActive == false)
        #expect(today.lastSleep?.durationMinutes == 90)
        if case .breastfeed(let bf) = today.lastFeed {
            #expect(bf.at == bfEnd)
            #expect(bf.leftMinutes == 15)
            #expect(bf.rightMinutes == 10)
            #expect(bf.isActive == false)
        } else {
            Issue.record("Expected breastfeed as lastFeed")
        }
        #expect(today.lastDiaper?.diaperType == .both)
        #expect(today.lastDiaper?.size == .small)
        #expect(today.diaperCounts == DiaperCounts(total: 2, pee: 1, poop: 1, empty: 1))
        #expect(
            today.vitaminD
                == VitaminDSummary(eventId: vitD.id.uuidString.lowercased(), at: vitDAt, loggedByName: "Anna"))
        #expect(try store.hadVitaminDYesterday(babyId: babyId, date: "2026-07-15") == false)

        // Add yesterday vitamin D -> hadVitaminDYesterday becomes true
        let yesterdayVitD = StoredEvent(
            babyId: babyId,
            type: "vitamind",
            startTime: instant("2026-07-14T08:00:00Z"),
            endTime: instant("2026-07-14T08:00:00Z"),
            eventDate: "2026-07-14",
            dataJSON: #"{"drops":5}"#
        )
        store.context.insert(yesterdayVitD)
        try store.context.save()
        #expect(try store.hadVitaminDYesterday(babyId: babyId, date: "2026-07-15") == true)

        // Soft-delete yesterday vitamin D -> hadVitaminDYesterday becomes false again
        yesterdayVitD.deletedAt = now
        try store.context.save()
        #expect(try store.hadVitaminDYesterday(babyId: babyId, date: "2026-07-15") == false)
    }

    @Test func breastRecommendationSkipsCorruptAndEmptyRows() throws {
        let now = instant("2026-07-15T10:00:00Z")
        let (store, babyId) = try makeFixture(now: now)

        // Older valid completed breastfeed (left 12m, right 4m -> recommend right)
        let validStart = instant("2026-07-15T06:00:00Z")
        let validPayload = BreastFeedPayload(segments: [
            BreastSegment(side: .left, startedAt: validStart, endedAt: validStart.addingTimeInterval(12 * 60)),
            BreastSegment(
                side: .right, startedAt: validStart.addingTimeInterval(12 * 60),
                endedAt: validStart.addingTimeInterval(16 * 60)),
        ])
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "breast",
                startTime: validStart,
                endTime: validStart.addingTimeInterval(16 * 60),
                dataJSON: LocalEventJSON.encode(validPayload)
            ))
        // Newer corrupt completed row
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "breast",
                startTime: instant("2026-07-15T08:00:00Z"),
                endTime: instant("2026-07-15T08:10:00Z"),
                dataJSON: "not-json"
            ))
        // Newer empty-segments completed row
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "breast",
                startTime: instant("2026-07-15T09:00:00Z"),
                endTime: instant("2026-07-15T09:05:00Z"),
                dataJSON: #"{"segments":[]}"#
            ))
        // Active (unfinished) breastfeed -> ignored
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "breast",
                startTime: instant("2026-07-15T09:30:00Z"),
                endTime: nil,
                dataJSON: LocalEventJSON.encode(
                    BreastFeedPayload(segments: [
                        BreastSegment(side: .right, startedAt: instant("2026-07-15T09:30:00Z"), endedAt: nil)
                    ]))
            ))
        try store.context.save()

        #expect(try store.breastRecommendation(babyId: babyId)?.side == .right)
    }

    @Test func aDaysEventsStartWithItsBedtimeAreWholeAndExcludeWeights() throws {
        let now = instant("2026-07-15T04:00:00Z")  // 06:00 CEST
        let (store, babyId) = try makeFixture(now: now)

        // 1. Overnight sleep started 2026-07-14 23:00 CEST (21:00Z), ended 2026-07-15 02:00 CEST (00:00Z): the 15th's bedtime
        let overnightSleep = StoredEvent(
            babyId: babyId,
            type: "sleep",
            startTime: instant("2026-07-14T21:00:00Z"),
            endTime: instant("2026-07-15T00:00:00Z"),
            dataJSON: "{}"
        )
        // 2. Orphaned running sleep from 2026-07-13 23:59 CEST -> on every day since
        let staleSleep = StoredEvent(
            babyId: babyId,
            type: "sleep",
            startTime: instant("2026-07-13T21:59:00Z"),
            endTime: nil,
            dataJSON: "{}"
        )
        // 3. Overnight breastfeed with pause across midnight:
        //    left 23:50-23:55 CEST, pause 23:55-00:05, right 00:05-00:15 CEST: all on the 14th, where it starts
        let bf = StoredEvent(
            babyId: babyId,
            type: "breast",
            startTime: instant("2026-07-14T21:50:00Z"),
            endTime: instant("2026-07-14T22:15:00Z"),
            dataJSON: LocalEventJSON.encode(
                BreastFeedPayload(segments: [
                    BreastSegment(
                        side: .left, startedAt: instant("2026-07-14T21:50:00Z"),
                        endedAt: instant("2026-07-14T21:55:00Z")),
                    BreastSegment(
                        side: .right, startedAt: instant("2026-07-14T22:05:00Z"),
                        endedAt: instant("2026-07-14T22:15:00Z")),
                ]))
        )
        // A bottle in the evening.
        let eveningBottle = StoredEvent(
            babyId: babyId,
            type: "bottle",
            startTime: instant("2026-07-14T20:55:00Z"),
            endTime: instant("2026-07-14T20:55:00Z"),
            dataJSON: #"{"amountMl":90}"#
        )
        // 4. Bottle on 07-15: no fed time
        let bottle = StoredEvent(
            babyId: babyId,
            type: "bottle",
            startTime: instant("2026-07-15T03:00:00Z"),
            endTime: instant("2026-07-15T03:00:00Z"),
            dataJSON: #"{"amountMl":120}"#
        )
        // 5. Weight on 07-15 -> excluded from timeline
        let weight = StoredEvent(
            babyId: babyId,
            type: "weight",
            startTime: instant("2026-07-15T00:00:00Z"),
            dataJSON: #"{"grams":6200}"#
        )
        for ev in [overnightSleep, staleSleep, bf, eveningBottle, bottle, weight] {
            store.context.insert(ev)
        }
        try store.context.save()

        func ids(_ date: String) throws -> [String] { try store.events(babyId: babyId, date: date).map(\.id) }
        func lower(_ events: [StoredEvent]) -> [String] { events.map { $0.id.uuidString.lowercased() } }
        #expect(try ids("2026-07-13") == lower([staleSleep]))
        #expect(try ids("2026-07-14") == lower([bf, overnightSleep, eveningBottle, staleSleep]))
        let list = try store.events(babyId: babyId, date: "2026-07-15")
        try #require(list.map(\.id) == lower([bottle, overnightSleep, staleSleep]))
        // A sleep comes with its whole length on either day.
        #expect(list[1].detail == .sleep(durationMinutes: 180, isActive: false))
        #expect(try store.events(babyId: babyId, date: "2026-07-14")[0].fedSeconds == 15 * 60)
    }

    @Test func sleepHistorySplitsAtMidnightAcrossDSTAndBreastfeedsStayWholeAndExcludeRunningOrDeleted() throws {
        // Window ending 2026-03-30 (7 days: 2026-03-24 .. 2026-03-30, spans spring-forward 2026-03-29)
        let now = instant("2026-03-30T12:00:00Z")
        let (store, babyId) = try makeFixture(now: now)

        // Sleep starting before window's first day (2026-03-23 23:00 CET = 22:00Z) -> 2026-03-24 01:00 CET (00:00Z)
        // 60m before midnight, which is before the window, and 60m on the 24th
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "sleep",
                startTime: instant("2026-03-23T22:00:00Z"),
                endTime: instant("2026-03-24T00:00:00Z"),
                dataJSON: "{}"
            ))
        // Sleep across spring-forward DST night: 2026-03-28 23:00 CET (22:00Z) .. 2026-03-29 04:00 CEST (02:00Z)
        // 60m on 2026-03-28 and 180m on 2026-03-29
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "sleep",
                startTime: instant("2026-03-28T22:00:00Z"),
                endTime: instant("2026-03-29T02:00:00Z"),
                dataJSON: "{}"
            ))
        // Running sleep -> excluded
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "sleep",
                startTime: instant("2026-03-30T08:00:00Z"),
                endTime: nil,
                dataJSON: "{}"
            ))
        // Deleted sleep -> excluded
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "sleep",
                startTime: instant("2026-03-25T10:00:00Z"),
                endTime: instant("2026-03-25T11:00:00Z"),
                deletedAt: now,
                dataJSON: "{}"
            ))

        // Breastfeed with pause across midnight + two fractional sessions summed raw before rounding once:
        // Session 1: 2026-03-28 23:50 CET (22:50Z) .. 23:55 CET , pause, 00:05 CET (23:05Z) .. 00:15 CET: 15m on the 28th
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "breast",
                startTime: instant("2026-03-28T22:50:00Z"),
                endTime: instant("2026-03-28T23:15:00Z"),
                dataJSON: LocalEventJSON.encode(
                    BreastFeedPayload(segments: [
                        BreastSegment(
                            side: .left, startedAt: instant("2026-03-28T22:50:00Z"),
                            endedAt: instant("2026-03-28T22:55:00Z")),
                        BreastSegment(
                            side: .right, startedAt: instant("2026-03-28T23:05:00Z"),
                            endedAt: instant("2026-03-28T23:15:00Z")),
                    ]))
            ))
        // Two 24-second (0.4 min) breastfeeds on 2026-03-26 -> sum raw = 0.8 min -> rounds once to 1 (not 0+0)
        for offset in [0.0, 3600.0] {
            let s = instant("2026-03-26T10:00:00Z").addingTimeInterval(offset)
            let e = s.addingTimeInterval(24)
            store.context.insert(
                StoredEvent(
                    babyId: babyId,
                    type: "breast",
                    startTime: s,
                    endTime: e,
                    dataJSON: LocalEventJSON.encode(
                        BreastFeedPayload(segments: [
                            BreastSegment(side: .left, startedAt: s, endedAt: e)
                        ]))
                ))
        }
        try store.context.save()

        let sleep7 = try store.sleepHistory(babyId: babyId, endDate: "2026-03-30", days: .seven)
        #expect(sleep7.count == 7)
        #expect(sleep7.first?.date == "2026-03-24")
        #expect(sleep7.last?.date == "2026-03-30")
        let sleepMap = Dictionary(uniqueKeysWithValues: sleep7.map { ($0.date, $0.totalMinutes) })
        #expect(sleepMap["2026-03-24"] == 60)
        #expect(sleepMap["2026-03-25"] == 0)
        #expect(sleepMap["2026-03-28"] == 60)
        #expect(sleepMap["2026-03-29"] == 180)
        #expect(sleepMap["2026-03-30"] == 0)

        let feeds = try store.finishedBreastfeeds(babyId: babyId, since: "2026-03-17")
        let breast7 = BreastfeedingStats(feeds: feeds, now: now, days: 7).days
        #expect(breast7.count == 7)
        let breastMap = Dictionary(uniqueKeysWithValues: breast7.map { ($0.date, $0.totalMinutes) })
        #expect(breastMap["2026-03-26"] == 1)
        #expect(breastMap["2026-03-28"] == 15)
        #expect(breastMap["2026-03-29"] == 0)

        let sleep30 = try store.sleepHistory(babyId: babyId, endDate: "2026-03-30", days: .thirty)
        let sleep90 = try store.sleepHistory(babyId: babyId, endDate: "2026-03-30", days: .ninety)
        #expect(sleep30.count == 30)
        #expect(sleep90.count == 90)
    }

    // MARK: - Last feed (SWF-218)

    /// A breastfeed on Left from `start`, with a 60 ml bottle 10 min in.
    private func feedWithABottleDuringIt() throws -> (env: LocalTestEnv, clock: FeedClock, babyId: UUID, feed: UUID) {
        let clock = FeedClock(instant("2026-07-15T10:00:00Z"))
        let env = try LocalTestEnv(now: { clock.now })
        let baby = try env.seedBaby()
        let feed = try #require(UUID(uuidString: try env.store.startBreast(babyId: baby.id, side: .left).eventId))
        clock.advance(minutes: 10)
        try env.store.logBottle(babyId: baby.id, amountMl: 60)
        return (env, clock, baby.id, feed)
    }

    private func breastfeed(_ feed: FeedSummary?) -> FeedSummary.BreastfeedSummary? {
        if case .breastfeed(let summary) = feed { summary } else { nil }
    }

    @Test func aFinishedBreastfeedIsTheLastFeedDespiteABottleDuringIt() throws {
        let (env, clock, babyId, feed) = try feedWithABottleDuringIt()
        let bottleAt = clock.now
        clock.advance(minutes: 10)
        try env.store.finishBreast(eventId: feed)

        let finished = breastfeed(try env.store.today(babyId: babyId).lastFeed)
        #expect(finished?.at == clock.now)
        #expect(finished?.isActive == false)
        #expect(finished?.leftMinutes == 20)

        try env.store.deleteEvent(eventId: feed)
        #expect(try env.store.today(babyId: babyId).lastFeed == .bottle(at: bottleAt, amountMl: 60))
    }

    @Test func aBottleAfterTheBreastfeedEndedIsTheLastFeed() throws {
        let (env, clock, babyId, feed) = try feedWithABottleDuringIt()
        clock.advance(minutes: 10)
        try env.store.finishBreast(eventId: feed)
        clock.advance(minutes: 5)
        try env.store.logBottle(babyId: babyId, amountMl: 90)
        #expect(try env.store.today(babyId: babyId).lastFeed == .bottle(at: clock.now, amountMl: 90))
    }

    @Test func aRunningOrPausedBreastfeedStaysTheFeedDuringABottle() throws {
        let (env, clock, babyId, feed) = try feedWithABottleDuringIt()
        #expect(breastfeed(try env.store.today(babyId: babyId).lastFeed)?.isActive == true)

        try env.store.pauseBreast(eventId: feed)
        clock.advance(minutes: 5)
        try env.store.logBottle(babyId: babyId, amountMl: 90)
        #expect(breastfeed(try env.store.today(babyId: babyId).lastFeed)?.isPaused == true)
    }

    @Test func finishingWhilePausedLeavesABottleGivenAfterThePauseAsTheLastFeed() throws {
        let (env, clock, babyId, feed) = try feedWithABottleDuringIt()
        clock.advance(minutes: 5)
        try env.store.pauseBreast(eventId: feed)
        clock.advance(minutes: 5)
        try env.store.logBottle(babyId: babyId, amountMl: 90)
        let bottleAt = clock.now
        clock.advance(minutes: 5)
        try env.store.finishBreast(eventId: feed)
        #expect(try env.store.today(babyId: babyId).lastFeed == .bottle(at: bottleAt, amountMl: 90))
    }

    @Test func theLastFeedFollowsPickedAndEditedTimes() throws {
        let (env, clock, babyId, feed) = try feedWithABottleDuringIt()
        let start = instant("2026-07-15T10:00:00Z")
        clock.advance(minutes: 10)
        try env.store.finishBreast(eventId: feed)
        let end = clock.now
        clock.advance(minutes: 30)

        // A bottle dated within the feed.
        try env.store.logBottle(babyId: babyId, amountMl: 90, fedAt: start.addingTimeInterval(15 * 60))
        #expect(breastfeed(try env.store.today(babyId: babyId).lastFeed)?.at == end)

        // The feed's end moves before that bottle, then after it again.
        func endFeed(at time: Date) throws {
            let segments = [BreastSegment(side: .left, startedAt: start, endedAt: time)]
            try env.store.editEvent(eventId: feed, patch: EventEditPatch(segments: segments))
        }
        try endFeed(at: start.addingTimeInterval(12 * 60))
        #expect(
            try env.store.today(babyId: babyId).lastFeed
                == .bottle(at: start.addingTimeInterval(15 * 60), amountMl: 90))
        let later = start.addingTimeInterval(25 * 60)
        try endFeed(at: later)
        #expect(breastfeed(try env.store.today(babyId: babyId).lastFeed)?.at == later)
    }
}

/// A clock the test moves.
@MainActor
private final class FeedClock {
    private(set) var now: Date
    init(_ now: Date) { self.now = now }
    func advance(minutes: Double) { now += minutes * 60 }
}
