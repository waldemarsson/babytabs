import BabyTabsCore
import Foundation
import SwiftData
import Testing

@testable import BabyTabs

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ChartsModelTests {
    /// 23:30 UTC on Jul 30 is already Jul 31 in Stockholm.
    private let now = APIDate.parse("2026-07-30T23:30:00Z")!

    @Test func opensOnSleepAndLoadsWeights() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let logged = try env.store.logWeight(babyId: baby.id, measuredOn: "2026-07-01", grams: 3800)

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        #expect(charts.tab == .sleep)
        #expect(ChartsModel.Tab.allCases == [.sleep, .breastfeeding, .weight])
        await charts.load(.weight)
        #expect(charts.weights == .loaded([logged]))
    }

    @Test func missingBabyShowsWeightError() async throws {
        let env = try LocalTestEnv(now: { now })
        let charts = ChartsModel(session: env.session, babyId: UUID(), birthDate: "2026-06-01", clock: { now })
        await charts.load(.weight)
        #expect(charts.weights == .failed(.failed))
    }

    private func insertSleep(_ env: LocalTestEnv, _ babyId: UUID, _ startISO: String, minutes: Double?) throws {
        let start = APIDate.parse(startISO)!
        let end = minutes.map { start.addingTimeInterval($0 * 60) }
        env.store.context.insert(
            StoredEvent(
                babyId: babyId, type: LocalEventType.sleep.rawValue, startTime: start, endTime: end,
                createdAt: start, updatedAt: end ?? start, dataJSON: "{}"))
        try env.store.context.save()
    }

    @Test func theDayRuleReadsTheRangesSleepsWithLookbackAndTheRunningOne() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        // Starts the evening before the range and ends inside it: kept.
        try insertSleep(env, baby.id, "2026-07-24T19:00:00Z", minutes: 600)
        // Ends before the range: still read (lookback), on a day of its own.
        try insertSleep(env, baby.id, "2026-07-24T10:00:00Z", minutes: 60)
        try insertSleep(env, baby.id, "2026-07-30T10:00:00Z", minutes: 65)
        // Older than the lookback: not read.
        try insertSleep(env, baby.id, "2026-07-20T10:00:00Z", minutes: 60)
        // Running: included, since it can be the current day's bedtime.
        try insertSleep(env, baby.id, "2026-07-30T21:00:00Z", minutes: nil)

        let rule = try env.store.babyDays(babyId: baby.id, date: "2026-07-25", throughNow: true, now: now)
        let intervals = rule.sleeps
        #expect(
            intervals.map(\.start)
                == ["2026-07-24T10:00:00Z", "2026-07-24T19:00:00Z", "2026-07-30T10:00:00Z", "2026-07-30T21:00:00Z"]
                .map { APIDate.parse($0)! })
        #expect(intervals.map { $0.end == nil } == [false, false, false, true])
        #expect(rule.date(of: intervals[0].start) == "2026-07-24" && rule.date(of: intervals[1].start) == "2026-07-25")
        #expect(rule.current.date == "2026-07-31" && rule.current.isTonight)
    }

    @Test func theSleepPageStartsAt14DaysEndingOnTheCurrentDay() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        try insertSleep(env, baby.id, "2026-07-30T10:00:00Z", minutes: 65)

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        #expect(charts.sleepRange == .fourteen && charts.breastfeedingRange == .fourteen)
        await charts.load(.sleep)
        let stats = try #require(charts.sleep.stats)
        #expect(stats.days.count == 14)
        // 01:30 on the 31st with no night sleep logged: still the 30th.
        #expect(stats.days.last?.date == "2026-07-30" && stats.currentDay?.date == "2026-07-30")
        #expect(stats.days.last?.napMinutes == 65)
        // Born 2026-06-01: 59 days old on 2026-07-30.
        #expect(stats.typical == SleepPatternStats.TypicalRange(low: 14, high: 17))
    }

    @Test func theAverageUsesTheSixDaysBeforeTheRange() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        try insertSleep(env, baby.id, "2026-07-20T10:00:00Z", minutes: 90)
        try insertSleep(env, baby.id, "2026-07-30T10:00:00Z", minutes: 30)

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.selectSleepRange(.seven)
        let stats = try #require(charts.sleep.stats)
        #expect(stats.days.first?.date == "2026-07-24")
        #expect(stats.days.first?.averageMinutes == 90)
    }

    /// Nights of 10 h in the range and 9 h before it, all the way back: one range moves the sentence, the
    /// rows, the tiles and the bars, and the comparison reads as far back as it needs.
    @Test(arguments: HistoryDays.allCases)
    func oneRangeDrivesTheWholeSleepPage(range: HistoryDays) async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-01-01")
        let days = range.rawValue
        for back in 0..<days * 2 {
            // Into 30 July - `back`, 20:00 in Stockholm.
            let start = APIDate.parse("2026-07-29T18:00:00Z")!.addingTimeInterval(-Double(back) * 86400)
            try insertSleep(env, baby.id, start.ISO8601Format(), minutes: back < days ? 600 : 540)
        }
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.load(.sleep)
        await charts.selectSleepRange(range)
        #expect(charts.sleepRange == range && charts.breastfeedingRange == .fourteen)
        let stats = try #require(charts.sleep.stats)
        #expect(stats.days.count == days)
        // The 30th is going on.
        let nights = try #require(stats.summary?.nights)
        #expect(nights.count == days - 1 && nights.averageMinutes == 600)
        #expect(nights.change == .more(minutes: 60))
        let title = try #require(TodayFormat(language: "en").sleepHeadline(stats)?.title)
        #expect(title.hasPrefix("Nights are 1h longer than the "))
    }

    /// Feeds of 30 minutes a day in the range and 50 before it.
    @Test(arguments: HistoryDays.allCases)
    func oneRangeDrivesTheWholeBreastfeedingPage(range: HistoryDays) async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-01-01")
        let days = range.rawValue
        func insertFeed(_ start: Date, minutes: Double, running: Bool = false) {
            let end = start.addingTimeInterval(minutes * 60)
            env.store.context.insert(
                StoredEvent(
                    babyId: baby.id, type: LocalEventType.breast.rawValue, startTime: start,
                    endTime: running ? nil : end, createdAt: start, updatedAt: end,
                    dataJSON: LocalEventJSON.encode(
                        BreastFeedPayload(segments: [BreastSegment(side: .left, startedAt: start, endedAt: end)]))))
        }
        let latest = APIDate.parse("2026-07-30T10:00:00Z")!
        for back in 0..<days * 2 {
            insertFeed(latest.addingTimeInterval(-Double(back) * 86400), minutes: back < days ? 30 : 50)
        }
        // Still running, yesterday: counted nowhere.
        insertFeed(latest.addingTimeInterval(-80000), minutes: 45, running: true)
        try env.store.context.save()

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.load(.breastfeeding)
        await charts.selectBreastfeedingRange(range)
        #expect(charts.breastfeedingRange == range && charts.sleepRange == .fourteen)
        let stats = try #require(charts.breastfeeding.stats)
        #expect(stats.days.map(\.totalMinutes) == Array(repeating: 30, count: days))
        let summary = try #require(stats.summary)
        #expect(summary.averageMinutes == 30 && summary.feedsPerDay == 1 && summary.leftPercent == 100)
        #expect(summary.change == .less(minutes: 20))
    }

    @Test func aRangeWithNothingLoggedIsEmpty() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        // Before the range, so read for the comparison but not shown.
        try insertSleep(env, baby.id, "2026-07-10T10:00:00Z", minutes: 30)
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.load(.sleep)
        await charts.load(.breastfeeding)
        #expect(charts.sleep == .empty)
        #expect(charts.breastfeeding == .empty)
    }

    @Test func weightEditModelUpdatesAndDeletesWeightInLocalStore() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let weight = try env.store.logWeight(babyId: baby.id, measuredOn: "2026-07-10", grams: 4200, notes: "Morning")

        let edit = WeightEditModel(session: env.session, weight: weight)
        #expect(!edit.canSave)

        edit.gramsText = "4350"
        edit.notes = "After feed"
        #expect(edit.canSave)

        await edit.save()
        #expect(edit.finished)
        #expect(edit.error == nil)
        let updated = try env.store.weights(babyId: baby.id)
        #expect(updated.count == 1)
        #expect(updated.first?.grams == 4350)
        #expect(updated.first?.notes == "After feed")

        let deleteModel = WeightEditModel(session: env.session, weight: try #require(updated.first))
        await deleteModel.delete()
        #expect(deleteModel.finished)
        #expect(try env.store.weights(babyId: baby.id).isEmpty)
    }
}

/// Every value a chart state held before each change, so a reload that flashes `.loading` shows up
/// even though the final state is the same (SWF-112 AC4).
@MainActor
private final class StateLog<Value> {
    private(set) var seen: [Value] = []
    private let read: @MainActor () -> Value

    init(_ read: @escaping @MainActor () -> Value) {
        self.read = read
        track()
    }

    private func track() {
        withObservationTracking {
            seen.append(read())
        } onChange: {
            // Called before the change lands: re-registering reads the value being replaced.
            MainActor.assumeIsolated { self.track() }
        }
    }
}

extension ChartsModelTests {
    @Test func aReloadKeepsTheSleepPageOnScreenUntilTheNewDataArrives() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        try insertSleep(env, baby.id, "2026-07-30T10:00:00Z", minutes: 30)
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        // First load: nothing to show yet.
        #expect(charts.sleep == .loading)
        await charts.load(.sleep)

        let log = StateLog { charts.sleep }
        // A sync adds a nap, then the range changes.
        try insertSleep(env, baby.id, "2026-07-30T13:00:00Z", minutes: 45)
        await charts.load(.sleep)
        await charts.selectSleepRange(.seven)

        #expect(log.seen.count > 1, "the page reloaded")
        #expect(!log.seen.contains(.loading))
        let stats = try #require(charts.sleep.stats)
        #expect(stats.days.count == 7)
        #expect(stats.days.first { $0.date == "2026-07-30" }?.napMinutes == 75)
    }

    @Test func aBreastfeedingReloadKeepsItsEmptyStateAndARangeSwitchNeverShowsLoading() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        // Outside the first range, inside 90 days.
        let start = APIDate.parse("2026-06-10T10:00:00Z")!
        let end = start.addingTimeInterval(1200)
        env.store.context.insert(
            StoredEvent(
                babyId: baby.id, type: LocalEventType.breast.rawValue, startTime: start, endTime: end,
                createdAt: start, updatedAt: end,
                dataJSON: LocalEventJSON.encode(
                    BreastFeedPayload(segments: [BreastSegment(side: .left, startedAt: start, endedAt: end)]))))
        try env.store.context.save()
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        #expect(charts.breastfeeding == .loading)
        await charts.load(.breastfeeding)
        #expect(charts.breastfeeding == .empty)

        let log = StateLog { charts.breastfeeding }
        await charts.load(.breastfeeding)
        #expect(charts.breastfeeding == .empty)
        await charts.selectBreastfeedingRange(.ninety)
        #expect(log.seen.count > 1, "the page reloaded")
        #expect(!log.seen.contains(.loading))
        #expect(charts.breastfeeding.stats?.days.count == 90)
    }

    @Test func aFailedReloadShowsTheErrorLikeWeightsDo() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.load(.breastfeeding)
        await charts.load(.sleep)
        try env.store.removeBaby(id: baby.id)
        await charts.load(.breastfeeding)
        await charts.load(.sleep)
        #expect(charts.breastfeeding == .failed)
        #expect(charts.sleep == .failed)
    }

    @Test func aSelectionSurvivesReloadsWhileItsDateIsStillCharted() {
        let week = ["2026-07-25", "2026-07-26", "2026-07-27", "2026-07-28", "2026-07-29", "2026-07-30", "2026-07-31"]
        #expect(ChartsModel.keptSelection("2026-07-31", in: week) == "2026-07-31")
        // A range switch from 30 to 7 days drops an older selected day.
        #expect(ChartsModel.keptSelection("2026-07-10", in: week) == nil)
        #expect(ChartsModel.keptSelection(nil, in: week) == nil)
    }
}

extension ChartsModel.Page {
    /// What the page shows, or nil when it isn't ready.
    var stats: Stats? {
        if case .ready(let stats) = self { stats } else { nil }
    }
}
