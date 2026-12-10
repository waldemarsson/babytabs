import Foundation
import SwiftData
import Testing

@testable import BabyTabs

private func instant(_ iso: String) -> Date {
    try! Date(iso, strategy: .iso8601)
}

struct BreastRecommendationTests {
    private let start = instant("2026-07-02T14:00:00Z")

    @Test func returnsNilWhenNoPreviousSession() {
        #expect(BreastRecommendation.recommend(segments: nil) == nil)
    }

    @Test func returnsNilWhenSegmentsEmpty() {
        #expect(BreastRecommendation.recommend(segments: []) == nil)
    }

    @Test func returnsRightWhenPreviousSessionUsedLeftOnly() {
        let segments = [BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(12 * 60))]
        #expect(BreastRecommendation.recommend(segments: segments) == .right)
    }

    @Test func returnsLeftWhenPreviousSessionUsedRightOnly() {
        let segments = [BreastSegment(side: .right, startedAt: start, endedAt: start.addingTimeInterval(12 * 60))]
        #expect(BreastRecommendation.recommend(segments: segments) == .left)
    }

    @Test func returnsSideWithLessTimeWhenBothSidesUsed() {
        let segments = [
            BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(12 * 60)),
            BreastSegment(
                side: .right, startedAt: start.addingTimeInterval(12 * 60), endedAt: start.addingTimeInterval(16 * 60)),
        ]
        #expect(BreastRecommendation.recommend(segments: segments) == .right)
    }

    @Test func returnsOppositeOfStartingSideWhenTiedAndStartedLeft() {
        let segments = [
            BreastSegment(side: .left, startedAt: start, endedAt: start.addingTimeInterval(8 * 60)),
            BreastSegment(
                side: .right, startedAt: start.addingTimeInterval(8 * 60), endedAt: start.addingTimeInterval(16 * 60)),
        ]
        #expect(BreastRecommendation.recommend(segments: segments) == .right)
    }

    @Test func returnsOppositeOfStartingSideWhenTiedAndStartedRight() {
        let segments = [
            BreastSegment(side: .right, startedAt: start, endedAt: start.addingTimeInterval(8 * 60)),
            BreastSegment(
                side: .left, startedAt: start.addingTimeInterval(8 * 60), endedAt: start.addingTimeInterval(16 * 60)),
        ]
        #expect(BreastRecommendation.recommend(segments: segments) == .left)
    }
}

struct AppTimeZoneSplitTests {
    @Test func overlapWithDayHandlesSpringForward23HourDay() throws {
        // 2026-03-29 in Stockholm is 23 hours: 2026-03-28T23:00:00Z .. 2026-03-29T22:00:00Z
        let overlap = try AppTimeZone.overlapWithDay(
            "2026-03-29",
            start: instant("2026-03-28T22:00:00Z"),
            end: instant("2026-03-30T00:00:00Z")
        )
        #expect(overlap == 23 * 3600)
    }

    @Test func overlapWithDayHandlesFallBack25HourDay() throws {
        // 2026-10-25 in Stockholm is 25 hours: 2026-10-24T22:00:00Z .. 2026-10-25T23:00:00Z
        let overlap = try AppTimeZone.overlapWithDay(
            "2026-10-25",
            start: instant("2026-10-24T20:00:00Z"),
            end: instant("2026-10-26T00:00:00Z")
        )
        #expect(overlap == 25 * 3600)
    }

    @Test func splitByDaySplitsOvernightAcrossDSTBoundaries() throws {
        // Spring forward: 2026-03-28 23:30 CET (22:30Z) to 2026-03-29 03:30 CEST (01:30Z) = 3 hours total:
        // 30m on 2026-03-28 (22:30Z..23:00Z) and 150m on 2026-03-29 (23:00Z..01:30Z)
        let spring = AppTimeZone.splitByDay(
            start: instant("2026-03-28T22:30:00Z"),
            end: instant("2026-03-29T01:30:00Z")
        )
        try #require(spring.count == 2)
        #expect(spring[0].date == "2026-03-28")
        #expect(spring[0].duration == 30 * 60)
        #expect(spring[1].date == "2026-03-29")
        #expect(spring[1].duration == 150 * 60)

        // Fall back: 2026-10-24 23:30 CEST (21:30Z) to 2026-10-25 03:30 CET (02:30Z) = 5 hours total:
        // 30m on 2026-10-24 (21:30Z..22:00Z) and 270m on 2026-10-25 (22:00Z..02:30Z)
        let fall = AppTimeZone.splitByDay(
            start: instant("2026-10-24T21:30:00Z"),
            end: instant("2026-10-25T02:30:00Z")
        )
        try #require(fall.count == 2)
        #expect(fall[0].date == "2026-10-24")
        #expect(fall[0].duration == 30 * 60)
        #expect(fall[1].date == "2026-10-25")
        #expect(fall[1].duration == 270 * 60)
    }

    @Test func splitByDayReturnsEmptyWhenEndNotAfterStart() {
        let t = instant("2026-07-15T10:00:00Z")
        #expect(AppTimeZone.splitByDay(start: t, end: t).isEmpty)
        #expect(AppTimeZone.splitByDay(start: t, end: t.addingTimeInterval(-60)).isEmpty)
    }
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

        #expect(try store.breastRecommendation(babyId: babyId) == .right)
    }

    @Test func timelineEventsApply24hLookbackMidnightOverlapPerSideRoundingAndExcludeWeights() throws {
        // 2026-07-15 in Stockholm: 2026-07-14T22:00:00Z .. 2026-07-15T22:00:00Z
        let now = instant("2026-07-15T04:00:00Z")  // 06:00 CEST
        let (store, babyId) = try makeFixture(now: now)

        // 1. Overnight sleep started 2026-07-14 23:00 CEST (21:00Z), ended 2026-07-15 02:00 CEST (00:00Z) -> 120m on 07-15
        let overnightSleep = StoredEvent(
            babyId: babyId,
            type: "sleep",
            startTime: instant("2026-07-14T21:00:00Z"),
            endTime: instant("2026-07-15T00:00:00Z"),
            dataJSON: "{}"
        )
        // 2. Orphaned running sleep started >24h before dayStart (2026-07-13T21:59:00Z) -> excluded by 24h lookback
        let staleSleep = StoredEvent(
            babyId: babyId,
            type: "sleep",
            startTime: instant("2026-07-13T21:59:00Z"),
            endTime: nil,
            dataJSON: "{}"
        )
        // 3. Overnight breastfeed with pause across midnight:
        //    left 23:50-23:55 CEST (5m on 07-14), pause 23:55-00:05, right 00:05-00:15 CEST (10m on 07-15)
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
        // 4. Bottle on 07-15 -> dayMinutes must be nil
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
        for ev in [overnightSleep, staleSleep, bf, bottle, weight] {
            store.context.insert(ev)
        }
        try store.context.save()

        let list = try store.events(babyId: babyId, date: "2026-07-15")
        try #require(list.count == 3)
        #expect(
            list.map(\.id) == [
                bottle.id.uuidString.lowercased(),
                bf.id.uuidString.lowercased(),
                overnightSleep.id.uuidString.lowercased(),
            ])
        #expect(list[0].dayMinutes == nil)
        #expect(list[1].dayMinutes == 10)
        #expect(list[2].dayMinutes == 120)
    }

    @Test func sleepAndBreastfeedingHistoriesSplitAcrossMidnightsDSTAndExcludeRunningOrDeleted() throws {
        // Window ending 2026-03-30 (7 days: 2026-03-24 .. 2026-03-30, spans spring-forward 2026-03-29)
        let now = instant("2026-03-30T12:00:00Z")
        let (store, babyId) = try makeFixture(now: now)

        // Sleep starting before window's first day (2026-03-23 23:00 CET = 22:00Z) -> 2026-03-24 01:00 CET (00:00Z)
        // Contributes 60m to 2026-03-24 (via 24h lookback)
        store.context.insert(
            StoredEvent(
                babyId: babyId,
                type: "sleep",
                startTime: instant("2026-03-23T22:00:00Z"),
                endTime: instant("2026-03-24T00:00:00Z"),
                dataJSON: "{}"
            ))
        // Sleep across spring-forward DST night: 2026-03-28 23:00 CET (22:00Z) .. 2026-03-29 04:00 CEST (02:00Z)
        // 60m on 2026-03-28 (22:00Z..23:00Z), 180m on 2026-03-29 (23:00Z..02:00Z)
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
        // Session 1: 2026-03-28 23:50 CET (22:50Z) .. 23:55 CET (5m on 03-28), pause, 00:05 CET (23:05Z) .. 00:15 CET (10m on 03-29)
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

        let breast7 = try store.breastfeedingHistory(babyId: babyId, endDate: "2026-03-30", days: .seven)
        #expect(breast7.count == 7)
        let breastMap = Dictionary(uniqueKeysWithValues: breast7.map { ($0.date, $0.totalMinutes) })
        #expect(breastMap["2026-03-26"] == 1)
        #expect(breastMap["2026-03-28"] == 5)
        #expect(breastMap["2026-03-29"] == 10)

        let sleep30 = try store.sleepHistory(babyId: babyId, endDate: "2026-03-30", days: .thirty)
        let sleep90 = try store.sleepHistory(babyId: babyId, endDate: "2026-03-30", days: .ninety)
        #expect(sleep30.count == 30)
        #expect(sleep90.count == 90)
    }
}
