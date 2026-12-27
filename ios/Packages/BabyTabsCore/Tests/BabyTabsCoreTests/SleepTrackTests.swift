import Foundation
import Testing

@testable import BabyTabsCore

private let today = "2026-11-20"
private let birth = "2026-06-01"
private typealias F = SleepFixture
private let zone = AppTimeZone.defaultZone
private let history = F.regularDays(before: today, count: 21)

private func predict(_ sleeps: [SleepInterval], at now: Date, _ overrides: SleepPlanOverrides = .auto)
    -> SleepPrediction
{
    SleepPredictionEngine.predict(
        birthDate: birth, dueDate: nil, sleeps: sleeps, now: now, zone: zone, overrides: overrides)
}

private func window(_ from: Date, _ to: Date) -> PredictedTimeWindow {
    PredictedTimeWindow(windowStart: from, pointEstimate: from, windowEnd: to)
}

private func nap(_ from: Date, _ to: Date) -> PredictedNap {
    PredictedNap(
        windowStart: from, pointEstimate: from, windowEnd: to, durationMinMinutes: 30, durationMedianMinutes: 40,
        durationMaxMinutes: 50)
}

private func prediction(
    _ state: SleepPredictionState, nap: PredictedNap? = nil, wake: PredictedTimeWindow? = nil,
    bedtime: PredictedTimeWindow? = nil, stretchStart: Date? = nil
) -> SleepPrediction {
    var p = SleepPrediction(
        state: state, confidence: .medium, sampleDays: 10, adjustmentReasons: [], nextNap: nap, expectedWake: wake,
        remainingNaps: [], projectedBedtime: bedtime, generatedAt: F.at(today, "12:00"))
    p.stretchStart = stretchStart
    return p
}

/// A track from 00:00 to 10:00 with the window 08:00–10:00, at `now`.
private func track(now: String, start: String = "00:00", windowStart: String = "08:00", windowEnd: String = "10:00")
    -> SleepTrack
{
    SleepTrack(
        start: F.at(today, start), now: F.at(today, now), windowStart: F.at(today, windowStart),
        windowEnd: F.at(today, windowEnd), target: .wake, asleep: true)
}

@Suite struct SleepTrackMakeTests {
    @Test("a running nap aims at its expected wake")
    func asleepNap() throws {
        let sleeps = history + [F.sleep(today, "09:00", nil)]
        let now = F.at(today, "09:40")
        let p = predict(sleeps, at: now)
        let t = try #require(SleepTrack.make(p, runningSince: F.at(today, "09:00"), awakeSince: nil, now: now))
        let wake = try #require(p.expectedWake)
        #expect(t.target == .wake)
        #expect(t.asleep)
        #expect(t.start == F.at(today, "09:00"))
        #expect(t.windowStart == wake.windowStart && t.windowEnd == wake.windowEnd)
    }

    @Test("night sleep aims at the morning wake")
    func night() throws {
        let night = predict(history + [F.sleep(today, "19:30", nil)], at: F.at(today, "21:00"))
        #expect(night.state == .nightSleep)
        let t = try #require(
            SleepTrack.make(night, runningSince: F.at(today, "19:30"), awakeSince: nil, now: F.at(today, "21:00")))
        #expect(t.target == .wake)
        #expect(t.windowEnd == night.expectedWake?.windowEnd)
    }

    @Test("awake aims at the next nap, then bedtime once no nap is left")
    func awake() throws {
        let sleeps = history + [F.sleep(today, "09:00", "10:15")]
        let now = F.at(today, "11:00")
        let p = predict(sleeps, at: now)
        let t = try #require(SleepTrack.make(p, runningSince: nil, awakeSince: F.at(today, "10:15"), now: now))
        #expect(t.target == .nap)
        #expect(!t.asleep)
        #expect(t.start == F.at(today, "10:15"))
        #expect(t.windowStart == p.nextNap?.windowStart)

        let later = history + [F.sleep(today, "09:00", "10:15"), F.sleep(today, "12:45", "14:00")]
        let bed = predict(later, at: F.at(today, "15:00"), .init(napCount: 2))
        let b = try #require(
            SleepTrack.make(bed, runningSince: nil, awakeSince: F.at(today, "14:00"), now: F.at(today, "15:00")))
        #expect(b.target == .bedtime)
        #expect(b.windowEnd == bed.projectedBedtime?.windowEnd)
    }

    @Test("a night waking with only the morning wake aims at it")
    func nightWaking() throws {
        let p = prediction(.awake, wake: window(F.at(today, "06:30"), F.at(today, "07:30")))
        let t = try #require(
            SleepTrack.make(p, runningSince: nil, awakeSince: F.at(today, "03:00"), now: F.at(today, "03:10")))
        #expect(t.target == .wake)
        #expect(!t.asleep)
    }

    @Test("the engine's stretch start wins over the running sleep's")
    func stretchStartWins() throws {
        let p = prediction(
            .asleep, wake: window(F.at(today, "11:00"), F.at(today, "11:30")), stretchStart: F.at(today, "09:50"))
        let t = try #require(
            SleepTrack.make(p, runningSince: F.at(today, "10:00"), awakeSince: nil, now: F.at(today, "10:20")))
        #expect(t.start == F.at(today, "09:50"))
    }

    @Test("the card's track starts where the card says the stretch does, and keeps the engine's best time")
    func cardStartsWithItsStretch() throws {
        let sleeps = history + [F.sleep(today, "19:30", "24:30"), F.sleep("2026-11-21", "00:50", nil)]
        let now = F.at("2026-11-21", "03:00")
        let p = predict(sleeps, at: now)
        #expect(p.stretchStart == F.at(today, "19:30"))
        let since = F.at("2026-11-21", "00:50")
        let t = try #require(SleepTrack.forCard(p, runningSince: since, awakeSince: nil, now: now))
        #expect(t.start == since)
        #expect(t.point == p.expectedWake?.pointEstimate)
        #expect(t.windowEnd == p.expectedWake?.windowEnd)
    }

    @Test("a nap or bedtime stays on the card for an hour after its window; a wake stays")
    func cardDropsAPassedWindow() {
        let w = window(F.at(today, "12:35"), F.at(today, "12:55"))
        let since = F.at(today, "10:15")
        for p in [prediction(.awake, nap: nap(w.windowStart, w.windowEnd)), prediction(.awake, bedtime: w)] {
            func card(_ now: Date) -> SleepTrack? {
                SleepTrack.forCard(p, runningSince: nil, awakeSince: since, now: now)
            }
            #expect(card(F.at(today, "13:55")) != nil)
            #expect(card(F.at(today, "13:55").addingTimeInterval(1)) == nil)
        }
        #expect(
            SleepTrack.forCard(
                prediction(.asleep, wake: w), runningSince: since, awakeSince: nil, now: F.at(today, "15:00")) != nil)
    }

    @Test("hidden without a prediction, with insufficient data, noSleepSince or no target")
    func hidden() {
        let now = F.at(today, "10:00")
        let since = F.at(today, "08:00")
        #expect(SleepTrack.make(nil, runningSince: nil, awakeSince: since, now: now) == nil)
        let w = window(F.at(today, "11:00"), F.at(today, "11:30"))
        #expect(
            SleepTrack.make(prediction(.insufficientData, wake: w), runningSince: since, awakeSince: nil, now: now)
                == nil)
        var stale = prediction(.awake, bedtime: w)
        stale.noSleepSince = since
        #expect(SleepTrack.make(stale, runningSince: nil, awakeSince: since, now: now) == nil)
        #expect(SleepTrack.make(prediction(.asleep), runningSince: since, awakeSince: nil, now: now) == nil)
        #expect(SleepTrack.make(prediction(.awake), runningSince: nil, awakeSince: since, now: now) == nil)
        #expect(SleepTrack.make(prediction(.awake, bedtime: w), runningSince: nil, awakeSince: nil, now: now) == nil)
        let real = predict(history + [F.sleep(today, "09:00", "10:15")], at: F.at(today, "17:45"))
        #expect(real.noSleepSince != nil)
        #expect(
            SleepTrack.make(real, runningSince: nil, awakeSince: F.at(today, "10:15"), now: F.at(today, "17:45"))
                == nil)
    }
}

@Suite struct SleepTrackGeometryTests {
    @Test("before the window")
    func beforeWindow() {
        let t = track(now: "02:00")
        #expect(t.phase == .beforeWindow)
        #expect(abs(t.nowFraction - 0.2) < 1e-9)
    }

    @Test("inside the window")
    func windowOpen() {
        let t = track(now: "09:00")
        #expect(t.phase == .windowOpen)
        #expect(abs(t.nowFraction - 0.9) < 1e-9)
    }

    @Test("past the window: full, never beyond")
    func pastWindow() {
        let t = track(now: "11:00")
        #expect(t.phase == .pastWindow)
        #expect(t.nowFraction == 1)
    }

    @Test("a window that opened before the stretch is open")
    func windowBeforeStart() {
        let t = track(now: "02:00", start: "01:00", windowStart: "00:30", windowEnd: "05:00")
        #expect(t.phase == .windowOpen)
    }

    @Test("degenerate span: full, no NaN")
    func degenerate() {
        let backwards = track(now: "02:00", start: "03:00", windowStart: "01:00", windowEnd: "02:30")
        #expect(backwards.nowFraction == 1)
        #expect(!backwards.nowFraction.isNaN)
    }

    @Test("clock skew: now before the start clamps to 0")
    func skew() {
        let t = track(now: "00:00", start: "01:00")
        #expect(t.nowFraction == 0)
    }

    @Test("across midnight and DST, fractions follow real elapsed time")
    func midnightAndDST() {
        let yesterday = try! AppTimeZone.addDays(-1, to: today)
        let t = SleepTrack(
            start: F.at(yesterday, "21:00"), now: F.at(today, "01:00"), windowStart: F.at(today, "07:00"),
            windowEnd: F.at(today, "09:00"), target: .wake, asleep: true)
        #expect(abs(t.nowFraction - 4.0 / 12.0) < 1e-9)
        // Spring forward 2026-03-29 in Stockholm: 21:00 → 09:00 is 11 real hours.
        let dst = SleepTrack(
            start: F.at("2026-03-28", "21:00"), now: F.at("2026-03-29", "04:00"),
            windowStart: F.at("2026-03-29", "07:00"), windowEnd: F.at("2026-03-29", "09:00"), target: .wake,
            asleep: true)
        #expect(abs(dst.nowFraction - 6.0 / 11.0) < 1e-9)
    }
}
