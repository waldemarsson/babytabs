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

    @Test("the card's bar starts where the card says the stretch does, and keeps the engine's best time")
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
    @Test("before the window: done, wait and window, each where its times fall")
    func beforeWindow() {
        let t = track(now: "02:00")
        #expect(t.phase == .beforeWindow)
        #expect(abs(t.nowFraction - 0.2) < 1e-9)
        #expect(abs(t.windowStartFraction - 0.8) < 1e-9)
        #expect(t.activeSections == [.done, .wait, .window])
        #expect(t.outline(.done) == 0...t.nowFraction)
        #expect(t.outline(.wait) == t.nowFraction...t.windowStartFraction)
        #expect(t.outline(.window) == t.windowStartFraction...1)
    }

    @Test("inside the window: no wait section")
    func windowOpen() {
        let t = track(now: "09:00")
        #expect(t.phase == .windowOpen)
        #expect(t.activeSections == [.done, .window])
        #expect(t.outline(.window) == t.windowStartFraction...1)
    }

    @Test("past the window: full, never beyond")
    func pastWindow() {
        let t = track(now: "11:00")
        #expect(t.phase == .pastWindow)
        #expect(t.nowFraction == 1)
        #expect(t.activeSections == [.done, .window])
        #expect(t.outline(.done) == 0...1)
    }

    @Test("outline frame: a window narrower than 12 pt at the right edge stays inside the track")
    func outlineNarrowRightEdge() throws {
        // 2 min of a 10 h track on 300 pt: a 1 pt window ending at the right edge.
        let t = track(now: "09:58", windowStart: "09:58")
        let f = try #require(t.outlineFrame(.window, width: 300))
        #expect(f.width == 18)
        #expect(f.x == 285)
        #expect(f.x + f.width == 303)
    }

    @Test("outline frame: a narrow section at the left edge starts at the halo")
    func outlineNarrowLeftEdge() throws {
        let f = try #require(track(now: "00:01").outlineFrame(.done, width: 300))
        #expect(f.x == -3)
        #expect(f.width == 18)
    }

    @Test("outline frame: a mid-track section keeps its 3 pt halo")
    func outlineMiddle() throws {
        let f = try #require(track(now: "02:00").outlineFrame(.wait, width: 300))
        #expect(abs(f.x - 57) < 1e-9)
        #expect(abs(f.width - 186) < 1e-9)
    }

    @Test("outline frame: a full-span section wraps the whole track")
    func outlineFullSpan() throws {
        let f = try #require(track(now: "11:00").outlineFrame(.done, width: 300))
        #expect(f.x == -3)
        #expect(f.width == 306)
    }

    @Test("outline frame: a track narrower than 12 pt is wrapped, a zero-width track has none")
    func outlineNarrowTrack() throws {
        let t = track(now: "09:58", windowStart: "09:58")
        let f = try #require(t.outlineFrame(.window, width: 8))
        #expect(f.x == -3)
        #expect(f.width == 14)
        #expect(t.outlineFrame(.window, width: 0) == nil)
    }

    @Test("a window starting before the stretch clamps to the left edge")
    func windowBeforeStart() {
        let t = track(now: "02:00", start: "01:00", windowStart: "00:30", windowEnd: "05:00")
        #expect(t.windowStartFraction == 0)
        #expect(t.phase == .windowOpen)
    }

    @Test("zero-width window: no window section; degenerate span: full bar, no NaN")
    func degenerate() {
        let zero = track(now: "02:00", windowStart: "10:00", windowEnd: "10:00")
        #expect(zero.activeSections == [.done, .wait])
        #expect(zero.windowStartFraction == 1)
        let backwards = track(now: "02:00", start: "03:00", windowStart: "01:00", windowEnd: "02:30")
        #expect(backwards.nowFraction == 1)
        #expect(backwards.windowStartFraction == 1)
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

@Suite struct SleepTrackHitTests {
    @Test("before the window: each section where it lies")
    func sections() {
        let t = track(now: "04:00")  // done 0–40 %, wait 40–80 %, window 80–100 % of 300 pt
        #expect(t.section(atX: 50, width: 300) == .done)
        #expect(t.section(atX: 180, width: 300) == .wait)
        #expect(t.section(atX: 280, width: 300) == .window)
        #expect(t.section(atX: -20, width: 300) == .done)
        #expect(t.section(atX: 400, width: 300) == .window)
    }

    @Test("a few minutes into a long night: the left end still picks done")
    func tinyDone() {
        let t = track(now: "00:03")  // 0.5 % of 300 pt
        #expect(t.section(atX: 0, width: 300) == .done)
        #expect(t.section(atX: 30, width: 300) == .done)
        #expect(t.section(atX: 45, width: 300) == .wait)
        #expect(t.section(atX: 299, width: 300) == .window)
    }

    @Test("inside the window: left of now is done, right of now is the window")
    func inside() {
        let t = track(now: "09:00")  // now at 90 %
        #expect(t.section(atX: 200, width: 300) == .done)
        #expect(t.section(atX: 260, width: 300) == .done)
        #expect(t.section(atX: 290, width: 300) == .window)
    }

    @Test("past the window: left of the window start is done, from it on the window")
    func past() {
        let t = track(now: "11:00")  // window from 80 %
        #expect(t.section(atX: 200, width: 300) == .done)
        #expect(t.section(atX: 250, width: 300) == .window)
    }

    @Test("a narrow track still leaves every section reachable")
    func narrow() {
        let t = track(now: "00:03", windowStart: "09:57")  // done and window both tiny
        let picks = stride(from: 0.0, through: 90, by: 1).compactMap { t.section(atX: $0, width: 90) }
        #expect(Set(picks) == [.done, .wait, .window])
        #expect(t.section(atX: 0, width: 0) == .done)
    }
}
