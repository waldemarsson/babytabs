import Foundation
import Testing

@testable import BabyTabsCore

@Suite struct NightSleepRuleTests {
    private typealias F = SleepFixture
    private let day = "2026-11-20"

    private func night(_ from: String, _ to: String, endDay: String? = nil) -> Bool {
        NightSleepRule.isNight(start: F.at(day, from), end: F.at(endDay ?? day, to))
    }

    @Test func aDaytimeNapIsNotNight() { #expect(!night("13:00", "13:40")) }
    @Test func aSleepAcrossMidnightIsNight() { #expect(night("21:30", "06:00", endDay: "2026-11-21")) }
    @Test func endingExactlyAt22IsANap() { #expect(!night("21:00", "22:00")) }
    @Test func endingOneMinutePast22IsNight() { #expect(night("21:00", "22:01")) }
    @Test func endingAt2159IsANap() { #expect(!night("21:00", "21:59")) }
    /// SWF-114: the default window ends at 06:00 (half-open).
    @Test func startingAt0600IsANap() { #expect(!night("06:00", "07:00")) }
    @Test func startingAt0559IsNight() { #expect(night("05:59", "07:00")) }
    @Test func aLongNightFrom1930IsNight() { #expect(night("19:30", "06:30", endDay: "2026-11-21")) }
    @Test func anEarlyMorningWakingIsNight() { #expect(night("02:10", "03:00")) }
    @Test func aLateEveningStartIsNight() { #expect(night("23:00", "23:30")) }

    /// The engine segments nights with this rule; a night spanning DST keeps working.
    @Test func dstNightIsNight() {
        #expect(NightSleepRule.isNight(start: F.at("2026-10-24", "21:00"), end: F.at("2026-10-25", "06:00")))
    }
}

@Suite struct DailyTotalsNightSplitTests {
    private typealias F = SleepFixture

    private func sleep(_ start: Date, _ end: Date?, dayMinutes: Int? = nil) -> TimelineEvent {
        let minutes = Int(((end ?? start).timeIntervalSince(start) / 60).rounded())
        return TimelineEvent(
            id: UUID().uuidString, at: start, endedAt: end, detail: .sleep(durationMinutes: minutes),
            loggedByInitial: "A", dayMinutes: dayMinutes)
    }

    /// AC6: a 22:00–06:10 night crossing into the day plus two 30-min naps.
    @Test func splitsANightAndTwoNaps() {
        let events = [
            sleep(F.at("2026-11-19", "22:00"), F.at("2026-11-20", "06:10"), dayMinutes: 370),
            sleep(F.at("2026-11-20", "10:00"), F.at("2026-11-20", "10:30")),
            sleep(F.at("2026-11-20", "14:00"), F.at("2026-11-20", "14:30")),
        ]
        let now = F.at("2026-11-20", "18:00")
        let t = TodayRules.buildDailyTotals(events, now: now, fetchedAt: now)
        #expect(t.sleepMinutes == 430 && t.sleepCount == 3)
        #expect(t.nightMinutes == 370 && t.napMinutes == 60 && t.napCount == 2)
    }

    /// A running sleep is classified on start…now: an evening sleep turns night at 22:00.
    @Test func classifiesARunningSleepOnStartToNow() {
        let fetched = F.at("2026-11-20", "21:30")
        let events = [sleep(F.at("2026-11-20", "21:00"), nil, dayMinutes: 30)]
        let before = TodayRules.buildDailyTotals(events, now: F.at("2026-11-20", "21:50"), fetchedAt: fetched)
        #expect(before.napMinutes == 50 && before.napCount == 1 && before.nightMinutes == 0)
        let after = TodayRules.buildDailyTotals(events, now: F.at("2026-11-20", "22:10"), fetchedAt: fetched)
        #expect(after.nightMinutes == 70 && after.napCount == 0 && after.napMinutes == 0)
    }

    /// SWF-85 F2: a running sleep without a kind counts where the Night switch and the Live Activity
    /// put it, the prediction's call; a parent's kind still wins, and completed sleeps ignore it.
    @Test func aRunningSleepFollowsThePrediction() {
        let now = F.at("2026-11-20", "21:47")
        let nap = sleep(F.at("2026-11-20", "14:00"), F.at("2026-11-20", "14:30"))
        let evening = sleep(F.at("2026-11-20", "19:40"), nil, dayMinutes: 127)
        let t = TodayRules.buildDailyTotals([nap, evening], now: now, fetchedAt: now, predicted: .nightSleep)
        #expect(t.nightMinutes == 127 && t.napMinutes == 30 && t.napCount == 1)
        var marked = evening
        marked.sleepKind = .nap
        let m = TodayRules.buildDailyTotals([nap, marked], now: now, fetchedAt: now, predicted: .nightSleep)
        #expect(m.nightMinutes == 0 && m.napCount == 2)
        let unpredicted = TodayRules.buildDailyTotals([nap, evening], now: now, fetchedAt: now)
        #expect(unpredicted.nightMinutes == 0 && unpredicted.napCount == 2)
    }
}

/// SWF-71: a parent's explicit night/nap call on a sleep.
@Suite struct SleepKindOverrideTests {
    private typealias F = SleepFixture
    private let day = "2026-11-20"

    @Test(arguments: [
        ("{}", nil), ("{\"kind\":\"night\"}", SleepKind.night), ("{\"kind\":\"nap\"}", .nap),
        ("{\"kind\":\"siesta\"}", nil), ("not json", nil), ("", nil), ("{\"kind\":null}", nil),
    ])
    func payloadDecodes(json: String, expected: SleepKind?) {
        #expect(SleepPayload.kind(fromJSON: json) == expected)
    }

    @Test func payloadRoundTrips() {
        for kind in [SleepKind.nap, .night] {
            #expect(SleepPayload.kind(fromJSON: LocalEventJSON.encode(SleepPayload(kind: kind))) == kind)
        }
    }

    @Test func anEveningSleepMarkedNightIsNight() {
        #expect(!NightSleepRule.isNight(start: F.at(day, "20:00"), end: F.at(day, "21:30")))
        #expect(NightSleepRule.isNight(start: F.at(day, "20:00"), end: F.at(day, "21:30"), kind: .night))
    }

    @Test func aLateCatnapMarkedNapIsANap() {
        #expect(NightSleepRule.isNight(start: F.at(day, "22:30"), end: F.at(day, "23:00")))
        #expect(!NightSleepRule.isNight(start: F.at(day, "22:30"), end: F.at(day, "23:00"), kind: .nap))
    }

    @Test func unmarkedOrMatchingKindClassifiesAsBefore() {
        #expect(NightSleepRule.isNight(start: F.at(day, "23:00"), end: F.at(day, "23:30"), kind: .night))
        #expect(!NightSleepRule.isNight(start: F.at(day, "13:00"), end: F.at(day, "13:40"), kind: .nap))
    }

    /// A marked night outside 22:00–05:00 joins the night that opens on its evening.
    @Test func aMarkedNightJoinsItsEveningsNight() {
        let h = SleepPredictionEngine.hours
        let z = AppTimeZone.defaultZone
        let ten = h(F.at(day, "22:00"))
        #expect(
            NightSleepRule.nightOnset(start: h(F.at(day, "20:00")), end: h(F.at(day, "21:30")), kind: .night, zone: z)
                == ten)
        // Parent knows best: a 14:00 nap marked night joins that evening's night.
        #expect(
            NightSleepRule.nightOnset(start: h(F.at(day, "14:00")), end: h(F.at(day, "15:00")), kind: .night, zone: z)
                == ten)
        // Started before noon: the previous evening's night.
        let previousTen = h(F.at(try! AppTimeZone.addDays(-1, to: day), "22:00"))
        #expect(
            NightSleepRule.nightOnset(start: h(F.at(day, "06:00")), end: h(F.at(day, "07:00")), kind: .night, zone: z)
                == previousTen)
    }
}

@Suite struct SleepKindTotalsTests {
    private typealias F = SleepFixture

    @Test("Today totals honour a marked night (AC5)")
    func totalsHonourKind() {
        let marked = TimelineEvent(
            id: "n", at: F.at("2026-11-20", "20:00"), endedAt: F.at("2026-11-20", "21:30"),
            detail: .sleep(durationMinutes: 90), loggedByInitial: "A", sleepKind: .night)
        let now = F.at("2026-11-20", "21:45")
        let t = TodayRules.buildDailyTotals([marked], now: now, fetchedAt: now)
        #expect(t.nightMinutes == 90 && t.napMinutes == 0 && t.napCount == 0)
        var unmarked = marked
        unmarked.sleepKind = nil
        let u = TodayRules.buildDailyTotals([unmarked], now: now, fetchedAt: now)
        #expect(u.nightMinutes == 0 && u.napMinutes == 90 && u.napCount == 1)
    }

    @Test func timelineEventKeepsTheKind() {
        let response = EventResponse(
            id: "s", startTime: F.at("2026-11-20", "20:00"), endTime: F.at("2026-11-20", "21:30"),
            detail: .sleep(durationMinutes: 90, isActive: false), sleepKind: .night)
        #expect(TodayRules.timelineEvent(response).sleepKind == .night)
    }
}

/// SWF-71 AC4: what the Night sleep switch shows.
@Suite struct EffectiveSleepKindTests {
    private typealias F = SleepFixture
    private let day = "2026-11-20"

    @Test func theParentsCallWins() {
        #expect(
            NightSleepRule.effectiveKind(
                start: F.at(day, "13:00"), end: F.at(day, "14:00"), kind: .night, predicted: .asleep) == .night)
        #expect(
            NightSleepRule.effectiveKind(
                start: F.at(day, "22:30"), end: F.at(day, "23:00"), kind: .nap, predicted: .nightSleep) == .nap)
    }

    @Test func aRunningSleepFollowsThePrediction() {
        #expect(
            NightSleepRule.effectiveKind(
                start: F.at(day, "19:30"), end: F.at(day, "19:45"), kind: nil, predicted: .nightSleep) == .night)
        #expect(
            NightSleepRule.effectiveKind(
                start: F.at(day, "22:30"), end: F.at(day, "22:45"), kind: nil, predicted: .asleep) == .nap)
    }

    @Test func otherwiseTheRuleDecides() {
        #expect(NightSleepRule.effectiveKind(start: F.at(day, "21:00"), end: F.at(day, "23:00"), kind: nil) == .night)
        #expect(NightSleepRule.effectiveKind(start: F.at(day, "13:00"), end: F.at(day, "14:00"), kind: nil) == .nap)
        #expect(
            NightSleepRule.effectiveKind(
                start: F.at(day, "21:00"), end: F.at(day, "23:00"), kind: nil, predicted: .insufficientData) == .night)
    }
}
