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

    @Test func opensOnTheWeightTabAndLoadsWeights() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let logged = try env.store.logWeight(babyId: baby.id, measuredOn: "2026-07-01", grams: 3800)

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        #expect(charts.tab == .weight)
        await charts.loadWeights()
        #expect(charts.weights == .loaded([logged]))
    }

    @Test func missingBabyShowsWeightError() async throws {
        let env = try LocalTestEnv(now: { now })
        let charts = ChartsModel(session: env.session, babyId: UUID(), birthDate: "2026-06-01", clock: { now })
        await charts.loadWeights()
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

    @Test func sleepTabLoadsPatternFor14AndTotalsFor30DaysEndingOnTheCurrentDay() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        try insertSleep(env, baby.id, "2026-07-30T10:00:00Z", minutes: 65)

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        #expect(charts.patternRange == .fourteen)
        #expect(charts.range(.sleep) == .thirty)
        await charts.loadHistory(.sleep)
        guard case .ready(let pattern) = charts.sleepStats(.pattern),
            case .ready(let totals) = charts.sleepStats(.totals)
        else {
            Issue.record("Expected both sleep charts ready")
            return
        }
        #expect(pattern.days.count == 14)
        #expect(totals.days.count == 30)
        // 01:30 on the 31st with no night sleep logged: still the 30th.
        #expect(pattern.days.last?.date == "2026-07-30" && pattern.currentDay?.date == "2026-07-30")
        #expect(totals.days.first(where: { $0.date == "2026-07-30" })?.napMinutes == 65)
        // Born 2026-06-01: 59 days old on 2026-07-30.
        #expect(totals.typical == SleepPatternStats.TypicalRange(low: 14, high: 17))
    }

    @Test func totalsAverageUsesTheSixDaysBeforeTheRange() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        try insertSleep(env, baby.id, "2026-07-20T10:00:00Z", minutes: 90)
        try insertSleep(env, baby.id, "2026-07-30T10:00:00Z", minutes: 30)

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.selectRange(.seven, for: .sleep)
        guard case .ready(let totals) = charts.sleepStats(.totals) else {
            Issue.record("Expected ready totals")
            return
        }
        #expect(totals.days.first?.date == "2026-07-24")
        #expect(totals.days.first?.averageMinutes == 90)
    }

    @Test func selectingPatternRangeReloadsOnlyThePattern() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        try insertSleep(env, baby.id, "2026-07-30T10:00:00Z", minutes: 30)

        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.loadHistory(.sleep)
        await charts.selectPatternRange(.seven)
        #expect(charts.patternRange == .seven)
        guard case .ready(let pattern) = charts.sleepStats(.pattern),
            case .ready(let totals) = charts.sleepStats(.totals)
        else {
            Issue.record("Expected both sleep charts ready")
            return
        }
        #expect(pattern.days.count == 7)
        #expect(totals.days.count == 30)
    }

    @Test func aSleepRangeWithNothingLoggedIsEmpty() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.loadHistory(.sleep)
        #expect(charts.sleepStats(.pattern) == .empty)
        #expect(charts.sleepStats(.totals) == .empty)
    }

    @Test func anAllZeroRangeIsEmpty() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.loadHistory(.breastfeeding)
        #expect(charts.history(.breastfeeding) == .empty)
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
    @Test func aReloadKeepsTheSleepChartsOnScreenUntilTheNewDataArrives() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        try insertSleep(env, baby.id, "2026-07-30T10:00:00Z", minutes: 30)
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        // First load: nothing to show yet.
        #expect(charts.sleepStats(.pattern) == .loading)
        #expect(charts.sleepStats(.totals) == .loading)
        await charts.loadHistory(.sleep)

        let pattern = StateLog { charts.sleepStats(.pattern) }
        let totals = StateLog { charts.sleepStats(.totals) }
        // A sync adds a nap, the night window is re-read, then both ranges change.
        try insertSleep(env, baby.id, "2026-07-30T13:00:00Z", minutes: 45)
        await charts.loadHistory(.sleep)
        await charts.selectPatternRange(.seven)
        await charts.selectRange(.seven, for: .sleep)

        #expect(pattern.seen.count > 1, "the pattern reloaded")
        #expect(totals.seen.count > 1, "the totals reloaded")
        #expect(!pattern.seen.contains(.loading), "\(pattern.seen.map(\.label))")
        #expect(!totals.seen.contains(.loading), "\(totals.seen.map(\.label))")
        guard case .ready(let patternNow) = charts.sleepStats(.pattern),
            case .ready(let totalsNow) = charts.sleepStats(.totals)
        else {
            Issue.record("Expected both sleep charts ready")
            return
        }
        #expect(patternNow.days.count == 7)
        #expect(totalsNow.days.count == 7)
        #expect(totalsNow.days.first { $0.date == "2026-07-30" }?.napMinutes == 75)
    }

    @Test func aBreastfeedingReloadKeepsItsEmptyStateAndARangeSwitchNeverShowsLoading() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        #expect(charts.history(.breastfeeding) == .loading)
        await charts.loadHistory(.breastfeeding)
        #expect(charts.history(.breastfeeding) == .empty)

        let log = StateLog { charts.history(.breastfeeding) }
        await charts.loadHistory(.breastfeeding)
        await charts.selectRange(.ninety, for: .breastfeeding)
        #expect(log.seen.count > 1, "the history reloaded")
        #expect(!log.seen.contains(.loading))
        #expect(charts.history(.breastfeeding) == .empty)
    }

    @Test func aFailedReloadShowsTheErrorLikeWeightsDo() async throws {
        let env = try LocalTestEnv(now: { now })
        let baby = try env.seedBaby(birthDate: "2026-06-01")
        let charts = ChartsModel(session: env.session, babyId: baby.id, birthDate: baby.birthDate, clock: { now })
        await charts.loadHistory(.breastfeeding)
        await charts.loadHistory(.sleep)
        try env.store.removeBaby(id: baby.id)
        await charts.loadHistory(.breastfeeding)
        await charts.loadHistory(.sleep)
        #expect(charts.history(.breastfeeding) == .failed)
        #expect(charts.sleepStats(.pattern) == .failed)
        #expect(charts.sleepStats(.totals) == .failed)
    }

    @Test func aSelectionSurvivesReloadsWhileItsDateIsStillCharted() {
        let week = ["2026-07-25", "2026-07-26", "2026-07-27", "2026-07-28", "2026-07-29", "2026-07-30", "2026-07-31"]
        #expect(ChartsModel.keptSelection("2026-07-31", in: week) == "2026-07-31")
        // A range switch from 30 to 7 days drops an older selected day.
        #expect(ChartsModel.keptSelection("2026-07-10", in: week) == nil)
        #expect(ChartsModel.keptSelection(nil, in: week) == nil)
    }
}

extension ChartsModel.SleepStats {
    fileprivate var label: String {
        switch self {
        case .loading: "loading"
        case .ready: "ready"
        case .empty: "empty"
        case .failed: "failed"
        }
    }
}
