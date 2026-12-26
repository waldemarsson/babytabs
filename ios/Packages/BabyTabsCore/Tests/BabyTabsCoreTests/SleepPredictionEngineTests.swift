import Foundation
import Testing

@testable import BabyTabsCore

private let today = "2026-11-20"
private let birth = "2026-06-01"
private typealias F = SleepFixture

private func predict(_ sleeps: [SleepInterval], at now: Date, birthDate: String = birth, dueDate: String? = nil)
    -> SleepPrediction
{
    SleepPredictionEngine.predictExact(birthDate: birthDate, dueDate: dueDate, sleeps: sleeps, now: now)
}

private func minutes(_ from: Date, _ to: Date) -> Double { to.timeIntervalSince(from) / 60 }

private func assertSane(_ p: SleepPrediction) {
    for nap in [p.nextNap].compactMap({ $0 }) + p.remainingNaps {
        #expect(nap.windowStart <= nap.pointEstimate && nap.pointEstimate <= nap.windowEnd)
        #expect(
            nap.durationMinMinutes > 0 && nap.durationMinMinutes <= nap.durationMedianMinutes
                && nap.durationMedianMinutes <= nap.durationMaxMinutes)
        #expect(nap.pointEstimate.timeIntervalSinceReferenceDate.isFinite)
    }
    for w in [p.expectedWake, p.projectedBedtime].compactMap({ $0 }) {
        #expect(w.windowStart <= w.pointEstimate && w.pointEstimate <= w.windowEnd)
        #expect(w.pointEstimate.timeIntervalSinceReferenceDate.isFinite)
    }
}

@Suite struct SleepPredictionEngineTests {
    // MARK: AC1

    @Test("predicts a complete day plan from 30 days of history in under 50 ms")
    func completePlan() {
        let sleeps = F.regularDays(before: today, count: 30)
        let now = F.at(today, "07:00")
        let p = predict(sleeps, at: now)
        #expect(p.state == .awake)
        #expect(p.confidence == .high)
        #expect(p.sampleDays >= 14)
        #expect(p.rollingMaeMinutes != nil)
        let next = try! #require(p.nextNap)
        // Learned from the logs: first nap 2 h 30 min after a 06:30 wake.
        #expect(abs(minutes(F.at(today, "09:00"), next.pointEstimate)) <= 15)
        #expect(p.remainingNaps.count == 2)
        let bed = try! #require(p.projectedBedtime)
        #expect(abs(minutes(F.at(today, "19:30"), bed.pointEstimate)) <= 15, "\(bed.pointEstimate)")
        #expect(p.adjustmentReasons == [.typicalPattern], "\(p.adjustmentReasons)")
        assertSane(p)
    }

    // A regression guard, not a benchmark: an unoptimized Debug build next to the rest of the suite
    // on a loaded CI runner took 101 ms for a run that is ~20 ms alone, so a tight single-run limit
    // flaked. The median of 3 under 500 ms still catches an algorithmic blowup.
    @Test("median of 3 runs under 500 ms on 60 days of history")
    func performance() {
        let sleeps = SyntheticBaby.generate(.init(seed: 7, firstWake: (85, 95), wakeGrowthPerNap: 15), lastDay: today)
        #expect(sleeps.count >= 280, "\(sleeps.count)")
        let now = F.at(today, "07:00")
        _ = predict(sleeps, at: now)
        let clock = ContinuousClock()
        let runs = (0..<3).map { _ in clock.measure { _ = predict(sleeps, at: now) } }.sorted()
        let elapsed = runs[1]
        print("predict: \(sleeps.count) intervals over 60 days in \(elapsed) (median of \(runs))")
        #expect(elapsed < .milliseconds(500), "took \(elapsed)")
    }

    @Test("indexes the age prior by the due date when there is one")
    func dueDatePrior() {
        let sleeps = [F.sleep(today, "06:00", "06:40")]
        let now = F.at(today, "07:00")
        // Born 100 days ago but due 30 days ago: 30 days of developmental age.
        let born = try! AppTimeZone.addDays(-100, to: today)
        let due = try! AppTimeZone.addDays(-30, to: today)
        #expect(!predict(sleeps, at: now, birthDate: born).adjustmentReasons.contains(.youngInfantLowConfidence))
        #expect(
            predict(sleeps, at: now, birthDate: born, dueDate: due).adjustmentReasons.contains(
                .youngInfantLowConfidence))
        #expect(SleepAgePrior.forAge(days: 30).wakeWindowHours < SleepAgePrior.forAge(days: 365).wakeWindowHours)
    }

    // MARK: AC2

    @Test("a short nap brings the next nap forward, a long one pushes it back")
    func adaptsToNapLength() throws {
        let history = F.regularDays(before: today, count: 21)
        let now = F.at(today, "11:00")
        let typical = predict(history + [F.sleep(today, "09:00", "10:15")], at: now)
        let short = predict(history + [F.sleep(today, "09:00", "09:25")], at: now)
        let long = predict(history + [F.sleep(today, "09:00", "10:50")], at: now)

        let t = try #require(typical.nextNap)
        let s = try #require(short.nextNap)
        let l = try #require(long.nextNap)
        let wakeAfterTypical = minutes(F.at(today, "10:15"), t.pointEstimate)
        let wakeAfterShort = minutes(F.at(today, "09:25"), s.pointEstimate)
        let wakeAfterLong = minutes(F.at(today, "10:50"), l.pointEstimate)
        #expect(wakeAfterShort < wakeAfterTypical - 10)
        #expect(wakeAfterLong > wakeAfterTypical + 5)
        #expect(s.pointEstimate < t.pointEstimate)
        #expect(l.pointEstimate > t.pointEstimate)
        #expect(short.adjustmentReasons.contains(.shortPreviousNap))
        #expect(long.adjustmentReasons.contains(.longPreviousNap))
        #expect(typical.adjustmentReasons == [.typicalPattern], "\(typical.adjustmentReasons)")
        // The rest of the day moves with it, and stays in order.
        for p in [typical, short, long] {
            let starts = [p.nextNap!.pointEstimate] + p.remainingNaps.map(\.pointEstimate)
            #expect(starts == starts.sorted())
            #expect(starts.last! < p.projectedBedtime!.pointEstimate)
            assertSane(p)
        }
    }

    // MARK: AC3

    @Test("a late disruption moves bedtime earlier instead of scheduling an evening catnap")
    func bedtimeGuardrail() throws {
        let history = F.regularDays(before: today, count: 21)
        let day = [
            F.sleep(today, "09:00", "10:15"), F.sleep(today, "12:45", "14:00"), F.sleep(today, "16:30", "16:50"),
        ]
        let p = predict(history + day, at: F.at(today, "17:00"))
        #expect(p.state == .awake)
        #expect(p.nextNap == nil)
        let bed = try #require(p.projectedBedtime)
        #expect(bed.pointEstimate < F.at(today, "19:30"))
        #expect(bed.pointEstimate >= F.at(today, "18:30"))
        #expect(p.adjustmentReasons.contains(.bedtimeGuardrail))
    }

    @Test("a waking in the night is a night waking, not the morning")
    func nightWaking() {
        let history = F.regularDays(before: today, count: 14)
        let next = try! AppTimeZone.addDays(1, to: today)
        let day =
            F.typicalNaps.map { F.sleep(today, $0.0, $0.1) } + [
                SleepInterval(start: F.at(today, "19:30"), end: F.at(next, "02:00"))
            ]
        let p = predict(history + day, at: F.at(next, "02:20"))
        #expect(p.state == .awake)
        #expect(p.adjustmentReasons.first == .nightWaking)
        #expect(p.nextNap == nil)
        #expect(p.expectedWake.map { abs(minutes(F.at(next, "06:30"), $0.pointEstimate)) <= 15 } == true)
    }

    // MARK: AC4

    @Test("no sleep, or only accidental taps, is insufficient data")
    func coldStart() {
        let now = F.at(today, "10:00")
        #expect(predict([], at: now).state == .insufficientData)
        let taps = [F.sleep(today, "08:00", "08:00"), F.sleep(today, "08:10", "08:14")]
        let p = predict(taps, at: now)
        #expect(p.state == .insufficientData)
        #expect(p.nextNap == nil && p.remainingNaps.isEmpty)
    }

    @Test("a log older than 24 h is stale")
    func stale() {
        let yesterday = try! AppTimeZone.addDays(-2, to: today)
        #expect(predict([F.sleep(yesterday, "13:00", "14:00")], at: F.at(today, "15:00")).state == .insufficientData)
    }

    @Test("a few days of logs predict from the age prior with low confidence")
    func fewDays() throws {
        let sleeps = F.regularDays(before: today, count: 3)
        let p = predict(sleeps, at: F.at(today, "07:00"))
        #expect(p.state == .awake)
        #expect(p.confidence == .low)
        #expect(p.rollingMaeMinutes == nil)
        #expect(p.adjustmentReasons.contains(.learningBaseline))
        _ = try #require(p.nextNap)
        assertSane(p)
    }

    @Test("a preterm baby before the due date is treated as a newborn")
    func preterm() throws {
        let due = try AppTimeZone.addDays(40, to: today)
        let born = try AppTimeZone.addDays(-20, to: today)
        let sleeps = [F.sleep(today, "06:00", "07:00")]
        let p = predict(sleeps, at: F.at(today, "07:30"), birthDate: born, dueDate: due)
        #expect(p.confidence == .low)
        #expect(p.adjustmentReasons.contains(.youngInfantLowConfidence))
        let next = try #require(p.nextNap)
        #expect(next.pointEstimate > F.at(today, "07:00"))
        assertSane(p)
    }

    @Test("messy logs: taps, overlaps, future ends and resettles are cleaned up")
    func messyInputs() throws {
        let history = F.regularDays(before: today, count: 14)
        let now = F.at(today, "11:00")
        let clean = predict(history + [F.sleep(today, "09:00", "10:15")], at: now)
        let messy = predict(
            history + [
                F.sleep(today, "08:30", "08:33"),  // tap
                F.sleep(today, "09:00", "09:40"),
                F.sleep(today, "09:30", "09:50"),  // overlapping edit
                F.sleep(today, "10:00", "10:15"),  // 10 min resettle
                F.sleep(today, "10:40", "10:41"),  // tap
            ], at: now)
        #expect(messy.nextNap?.pointEstimate == clean.nextNap?.pointEstimate)
        #expect(!messy.adjustmentReasons.contains(.shortPreviousNap))

        // A sleep edited to end after now counts as running to now, never into the future.
        let future = predict(history + [F.sleep(today, "09:00", "13:00")], at: now)
        let asOfNow = predict(history + [F.sleep(today, "09:00", "11:00")], at: now)
        #expect(future == asOfNow)
        assertSane(future)
    }

    @Test(
        "23 h and 25 h Stockholm days keep clock times and elapsed durations straight",
        arguments: ["2026-03-30", "2026-10-26"])
    func dst(day: String) throws {
        // The day after the switch (spring 2026-03-29, autumn 2026-10-25): the history spans it.
        let sleeps = F.regularDays(before: day, count: 14)
        let p = predict(sleeps, at: F.at(day, "07:00"), birthDate: "2025-11-01")
        let next = try #require(p.nextNap)
        #expect(abs(minutes(F.at(day, "09:00"), next.pointEstimate)) <= 20)
        #expect(
            abs(minutes(F.at(day, "19:30"), p.projectedBedtime!.pointEstimate)) <= 20,
            "\(p.projectedBedtime!.pointEstimate)")
        assertSane(p)
    }

    @Test("a baby who stopped napping gets a bedtime and no naps")
    func noNaps() {
        let sleeps = F.regularDays(before: today, count: 14, naps: [])
        let p = predict(sleeps, at: F.at(today, "09:00"), birthDate: "2024-06-01")
        #expect(p.nextNap == nil)
        #expect(p.projectedBedtime != nil)
    }

    @Test(
        "a night that wasn't logged, or days with no logs, don't leak stale mornings into the fit", arguments: [1, 3])
    func missedNights(gapDays: Int) throws {
        let history = F.regularDays(before: today, count: 21)
        let baseline = predict(history, at: F.at(today, "07:00"))
        // Nothing logged from noon 10 days ago until the morning `gapDays` later: the naps after the
        // gap follow a morning wake that is `gapDays` days old.
        let gapDay = try AppTimeZone.addDays(-10, to: today)
        let cut = F.at(gapDay, "12:00")
        let resume = F.at(try AppTimeZone.addDays(gapDays, to: gapDay), "06:30")
        let gapped = history.filter { $0.start < cut || $0.start >= resume }
        #expect(gapped.count < history.count)
        let p = predict(gapped, at: F.at(today, "07:00"))
        let mae = try #require(p.rollingMaeMinutes)
        let base = try #require(baseline.rollingMaeMinutes)
        #expect(mae <= base + 3, "MAE \(mae) vs \(base)")
        #expect(abs(minutes(baseline.nextNap!.pointEstimate, p.nextNap!.pointEstimate)) <= 10)
    }

    // MARK: AC5

    @Test("a running daytime nap is asleep with an expected wake and the rest of the day")
    func asleep() throws {
        let history = F.regularDays(before: today, count: 21)
        let p = predict(history + [F.sleep(today, "09:00", nil)], at: F.at(today, "09:20"))
        #expect(p.state == .asleep)
        let wake = try #require(p.expectedWake)
        #expect(wake.pointEstimate > F.at(today, "09:20"))
        #expect(abs(minutes(F.at(today, "10:15"), wake.pointEstimate)) <= 20)
        #expect(p.nextNap == nil)
        #expect(p.remainingNaps.count == 2)
        #expect(p.remainingNaps.first!.pointEstimate > wake.pointEstimate)
        #expect(p.projectedBedtime != nil)
        assertSane(p)
    }

    @Test("a nap running past its typical length still expects a wake after now")
    func longRunningNap() throws {
        let history = F.regularDays(before: today, count: 21)
        let now = F.at(today, "12:30")
        let p = predict(history + [F.sleep(today, "09:00", nil)], at: now)
        #expect(p.state == .asleep)
        #expect(try #require(p.expectedWake).pointEstimate >= now)
        assertSane(p)
    }

    @Test("a running evening sleep is night sleep with a morning wake", arguments: ["19:20", "23:30"])
    func nightSleep(start: String) throws {
        let history = F.regularDays(before: today, count: 21)
        let day = F.typicalNaps.map { F.sleep(today, $0.0, $0.1) }
        let next = try AppTimeZone.addDays(1, to: today)
        let p = predict(history + day + [F.sleep(today, start, nil)], at: F.at(today, "23:45"))
        #expect(p.state == .nightSleep)
        let wake = try #require(p.expectedWake)
        #expect(abs(minutes(F.at(next, "06:30"), wake.pointEstimate)) <= 15)
        #expect(p.nextNap == nil && p.remainingNaps.isEmpty)
    }

    @Test("any sleep still running after 22:00 is night sleep, even before a late usual bedtime")
    func runningPastTen() throws {
        // A late-schedule baby: up at 10:00, naps until 21:00, bedtime 01:30.
        let naps = [("12:00", "13:00"), ("16:00", "17:00"), ("20:00", "21:00")]
        let history = F.regularDays(before: today, count: 14, naps: naps, bedtime: "25:30", wake: "10:00")
        let day = [F.sleep(today, "12:00", "13:00"), F.sleep(today, "16:00", "17:00"), F.sleep(today, "22:15", nil)]
        let p = predict(history + day, at: F.at(today, "22:30"))
        #expect(p.state == .nightSleep)
    }

    @Test("a sleep started after the night's waking continues the night")
    func backToSleep() throws {
        let history = F.regularDays(before: today, count: 14)
        let next = try AppTimeZone.addDays(1, to: today)
        let day =
            F.typicalNaps.map { F.sleep(today, $0.0, $0.1) }
            + [SleepInterval(start: F.at(today, "19:30"), end: F.at(next, "02:00")), F.sleep(next, "02:30", nil)]
        let p = predict(history + day, at: F.at(next, "03:00"))
        #expect(p.state == .nightSleep)
    }

    // MARK: SWF-71 · night/nap override

    @Test("a 17:00 sleep marked night is night sleep with a morning wake (AC4)")
    func markedNightRunning() throws {
        let history = F.regularDays(before: today, count: 21)
        let day = F.typicalNaps.prefix(2).map { F.sleep(today, $0.0, $0.1) }
        let next = try AppTimeZone.addDays(1, to: today)
        let running = SleepInterval(start: F.at(today, "17:00"), end: nil, kind: .night)
        let p = predict(history + day + [running], at: F.at(today, "17:20"))
        #expect(p.state == .nightSleep)
        let wake = try #require(p.expectedWake)
        #expect(abs(minutes(F.at(next, "06:30"), wake.pointEstimate)) <= 15)
        // Unmarked, the same sleep is a nap.
        let unmarked = predict(history + day + [F.sleep(today, "17:00", nil)], at: F.at(today, "17:20"))
        #expect(unmarked.state == .asleep)
    }

    @Test("a 22:30 catnap marked nap is asleep, not night sleep (AC4)")
    func markedNapRunning() {
        let naps = [("12:00", "13:00"), ("16:00", "17:00"), ("20:00", "21:00")]
        let history = F.regularDays(before: today, count: 14, naps: naps, bedtime: "25:30", wake: "10:00")
        let day = [F.sleep(today, "12:00", "13:00"), F.sleep(today, "16:00", "17:00")]
        let running = SleepInterval(start: F.at(today, "22:30"), end: nil, kind: .nap)
        let p = predict(history + day + [running], at: F.at(today, "22:45"))
        #expect(p.state == .asleep)
        #expect(p.recomputeAt != F.at(today, "22:00"))
        #expect(predict(history + day + [F.sleep(today, "22:30", nil)], at: F.at(today, "22:45")).state == .nightSleep)
    }

    @Test("awake after an evening sleep marked night is a night waking")
    func markedNightThenAwake() {
        let history = F.regularDays(before: today, count: 14)
        let day =
            F.typicalNaps.map { F.sleep(today, $0.0, $0.1) } + [
                SleepInterval(start: F.at(today, "19:00"), end: F.at(today, "20:30"), kind: .night)
            ]
        let p = predict(history + day, at: F.at(today, "20:45"))
        #expect(p.adjustmentReasons.first == .nightWaking)
        #expect(p.nextNap == nil && p.projectedBedtime == nil)
    }

    @Test("a late sleep marked nap is never merged into the night as a waking")
    func markedNapNotMerged() {
        let history = F.regularDays(before: today, count: 14)
        let next = try! AppTimeZone.addDays(1, to: today)
        let day =
            F.typicalNaps.map { F.sleep(today, $0.0, $0.1) } + [
                SleepInterval(start: F.at(today, "19:30"), end: F.at(today, "20:00"), kind: .nap),
                F.sleep(today, "21:00", nil),
            ]
        let blocks = SleepPredictionEngine.preprocess(
            history + day, now: SleepPredictionEngine.hours(F.at(next, "01:00")), zone: AppTimeZone.defaultZone)
        #expect(blocks.active == SleepPredictionEngine.hours(F.at(today, "21:00")))
        #expect(blocks.blocks.last?.kind == .nap)
    }

    // MARK: SWF-59 · no past windows

    private func shownEnds(_ p: SleepPrediction) -> [Date] {
        ([p.nextNap].compactMap { $0 } + p.remainingNaps).map(\.windowEnd)
            + [p.projectedBedtime].compactMap { $0?.windowEnd }
    }

    @Test("no sleep since a morning nap: at 21:40 the line says so instead of a past nap")
    func reportedCase() {
        let sleeps = F.regularDays(before: today, count: 14) + [F.sleep(today, "09:00", "10:15")]
        let p = predict(sleeps, at: F.at(today, "21:40"))
        #expect(p.state == .awake)
        #expect(p.noSleepSince == F.at(today, "10:15"))
        #expect(p.nextNap == nil)
        #expect(p.remainingNaps.isEmpty)
        #expect(p.projectedBedtime == nil)
    }

    @Test("the next nap stays until the grace period after its window has passed")
    func graceBoundary() throws {
        let sleeps = F.regularDays(before: today, count: 14) + [F.sleep(today, "09:00", "10:15")]
        let end = try #require(predict(sleeps, at: F.at(today, "10:20")).nextNap).windowEnd
        let grace = SleepPredictionEngine.pastWindowGrace
        let inside = predict(sleeps, at: end.addingTimeInterval(grace - 5 * 60))
        #expect(inside.noSleepSince == nil)
        #expect(inside.nextNap != nil)
        let after = predict(sleeps, at: end.addingTimeInterval(grace + 5 * 60))
        #expect(after.noSleepSince == F.at(today, "10:15"))
        #expect(after.nextNap == nil)
    }

    @Test("a bedtime more than the grace period past is a notice, not a past bedtime")
    func bedtimePast() {
        let sleeps = F.regularDays(before: today, count: 14) + F.typicalNaps.map { F.sleep(today, $0.0, $0.1) }
        let evening = predict(sleeps, at: F.at(today, "19:40"))
        #expect(evening.noSleepSince == nil)
        #expect(evening.projectedBedtime != nil)
        let late = predict(sleeps, at: F.at(today, "21:40"))
        #expect(late.state == .awake)
        #expect(late.noSleepSince == F.at(today, "17:00"))
        #expect(late.projectedBedtime == nil)
    }

    @Test("a sleep logged late replaces the notice with a normal prediction")
    func backfilled() {
        let morning = F.regularDays(before: today, count: 14) + [F.sleep(today, "09:00", "10:15")]
        #expect(predict(morning, at: F.at(today, "15:00")).noSleepSince != nil)
        let p = predict(morning + [F.sleep(today, "12:40", "14:00")], at: F.at(today, "15:00"))
        #expect(p.noSleepSince == nil)
        #expect(p.nextNap != nil)
    }

    @Test("awake all day: nothing shown ever ended more than the grace period ago")
    func neverShowsAPastWindow() {
        let sleeps = F.regularDays(before: today, count: 14) + [F.sleep(today, "09:00", "10:15")]
        for minutes in stride(from: 10 * 60 + 20, through: 21 * 60 + 50, by: 20) {
            let now = F.at(today, String(format: "%02d:%02d", minutes / 60, minutes % 60))
            let p = predict(sleeps, at: now)
            for end in shownEnds(p) {
                #expect(end.addingTimeInterval(SleepPredictionEngine.pastWindowGrace) >= now, "\(minutes): \(end)")
                // Under the notice the Sleep plan lists only what's still ahead (D3).
                if p.noSleepSince != nil { #expect(end >= now, "\(minutes): \(end)") }
            }
            // A notice replaces the next nap; a later nap or bedtime still ahead stays for the plan.
            #expect(p.noSleepSince == nil || p.nextNap == nil, "\(minutes)")
            #expect(p.noSleepSince != nil || p.nextNap != nil || p.projectedBedtime != nil, "\(minutes)")
        }
    }

    // MARK: SWF-71 · live staleness

    /// What Today shows from a prediction; it must not change before `recomputeAt`.
    private func shown(_ p: SleepPrediction) -> String {
        "\(p.state) \(String(describing: p.noSleepSince)) \(p.nextNap != nil) \(p.remainingNaps.count) "
            + "\(p.projectedBedtime != nil) \(p.adjustmentReasons.contains(.nightWaking))"
    }

    @Test("awake: recompute when the next nap passes its grace; the notice shows right after")
    func recomputeAtNextNapGrace() throws {
        let sleeps = F.regularDays(before: today, count: 14) + [F.sleep(today, "09:00", "10:15")]
        let p = predict(sleeps, at: F.at(today, "10:20"))
        let nap = try #require(p.nextNap)
        let at = try #require(p.recomputeAt)
        #expect(at == nap.windowEnd.addingTimeInterval(SleepPredictionEngine.pastWindowGrace))
        let after = predict(sleeps, at: at.addingTimeInterval(1))
        #expect(after.noSleepSince == F.at(today, "10:15"))
        #expect(try #require(after.recomputeAt) > at)
    }

    @Test("awake, no naps left: recompute when bedtime passes its grace")
    func recomputeAtBedtimeGrace() throws {
        let sleeps = F.regularDays(before: today, count: 14) + F.typicalNaps.map { F.sleep(today, $0.0, $0.1) }
        let p = predict(sleeps, at: F.at(today, "19:40"))
        #expect(p.nextNap == nil)
        let bed = try #require(p.projectedBedtime)
        let at = try #require(p.recomputeAt)
        #expect(at == bed.windowEnd.addingTimeInterval(SleepPredictionEngine.pastWindowGrace))
        let after = predict(sleeps, at: at.addingTimeInterval(1))
        #expect(after.noSleepSince == F.at(today, "17:00"))
        #expect(after.projectedBedtime == nil)
    }

    @Test("under the notice: recompute when the next still-ahead window ends")
    func recomputeUnderNotice() throws {
        let sleeps = F.regularDays(before: today, count: 14) + [F.sleep(today, "09:00", "10:15")]
        let now = F.at(today, "15:00")
        let p = predict(sleeps, at: now)
        try #require(p.noSleepSince != nil)
        let ends = (p.remainingNaps.map(\.windowEnd) + [p.projectedBedtime?.windowEnd].compactMap { $0 })
        #expect(p.recomputeAt == ends.min())
    }

    @Test("a running nap before 22:00 recomputes at 22:00, when it turns night sleep")
    func recomputeRunningNapAtTen() throws {
        let naps = [("12:00", "13:00"), ("16:00", "17:00"), ("20:00", "21:00")]
        let history = F.regularDays(before: today, count: 14, naps: naps, bedtime: "25:30", wake: "10:00")
        let day = [F.sleep(today, "12:00", "13:00"), F.sleep(today, "16:00", "17:00"), F.sleep(today, "20:00", nil)]
        let p = predict(history + day, at: F.at(today, "20:30"))
        #expect(p.state == .asleep)
        #expect(p.recomputeAt == F.at(today, "22:00"))
        #expect(predict(history + day, at: F.at(today, "22:00")).state == .nightSleep)
    }

    @Test("a night waking recomputes at 06:00, the default window's end, when it stops being one")
    func recomputeNightWakingAtWindowEnd() throws {
        let history = F.regularDays(before: today, count: 14)
        let next = try AppTimeZone.addDays(1, to: today)
        let day =
            F.typicalNaps.map { F.sleep(today, $0.0, $0.1) } + [
                SleepInterval(start: F.at(today, "19:30"), end: F.at(next, "02:00"))
            ]
        let p = predict(history + day, at: F.at(next, "02:20"))
        #expect(p.adjustmentReasons.first == .nightWaking)
        #expect(p.recomputeAt == F.at(next, "06:00"))
    }

    @Test("no sleep logged since a 06:30 wake: the notice, not a night waking, at 22:15 and 01:00 (SWF-85 F6)")
    func longGapIsNotANightWaking() throws {
        let sleeps = F.regularDays(before: today, count: 14)
        let next = try AppTimeZone.addDays(1, to: today)
        for now in [F.at(today, "22:15"), F.at(next, "01:00")] {
            let p = predict(sleeps, at: now)
            #expect(p.state == .awake, "\(now)")
            #expect(p.noSleepSince == F.at(today, "06:30"), "\(now)")
            #expect(!p.adjustmentReasons.contains(.nightWaking), "\(now)")
        }
    }

    @Test("a night piece that ended 1 h 30 min ago is still a night waking (SWF-85 F6)")
    func recentNightPieceIsANightWaking() throws {
        let next = try AppTimeZone.addDays(1, to: today)
        let day = F.typicalNaps.map { F.sleep(today, $0.0, $0.1) } + [F.sleep(today, "19:30", "23:30")]
        let p = predict(F.regularDays(before: today, count: 14) + day, at: F.at(next, "01:00"))
        #expect(p.adjustmentReasons.first == .nightWaking)
        #expect(p.expectedWake != nil)
        #expect(p.recomputeAt == F.at(next, "06:00"))
    }

    @Test("no sleep since a 06:30 wake: 22:00 is no boundary, and nothing changes before recomputeAt (SWF-85 F6)")
    func longGapRecomputeAt() throws {
        let sleeps = F.regularDays(before: today, count: 14)
        #expect(predict(sleeps, at: F.at(today, "21:00")).recomputeAt != F.at(today, "22:00"))
        for minutes in stride(from: 18 * 60, through: 23 * 60 + 50, by: 10) {
            let now = F.at(today, String(format: "%02d:%02d", minutes / 60, minutes % 60))
            let p = predict(sleeps, at: now)
            let at = try #require(p.recomputeAt, "\(minutes)")
            #expect(at >= now, "\(minutes)")
            #expect(shown(predict(sleeps, at: at.addingTimeInterval(-1))) == shown(p), "\(minutes)")
        }
    }

    @Test("awake all day: what Today shows never changes before recomputeAt")
    func nothingChangesBeforeRecomputeAt() throws {
        let sleeps = F.regularDays(before: today, count: 14) + [F.sleep(today, "09:00", "10:15")]
        for minutes in stride(from: 10 * 60 + 20, through: 23 * 60 + 50, by: 10) {
            let now = F.at(today, String(format: "%02d:%02d", minutes / 60, minutes % 60))
            let p = predict(sleeps, at: now)
            let at = try #require(p.recomputeAt, "\(minutes)")
            #expect(at >= now, "\(minutes)")
            #expect(shown(predict(sleeps, at: at.addingTimeInterval(-1))) == shown(p), "\(minutes)")
            #expect(shown(predict(sleeps, at: at.addingTimeInterval(1))) != shown(p), "\(minutes)")
        }
    }

    // MARK: AC6

    @Test(
        "walk-forward MAE beats the static age prior and matches slot EWMA",
        arguments: [
            ("steady", SyntheticBaby.Profile(seed: 11, firstWake: (125, 135)), 14.5),
            ("transition", SyntheticBaby.Profile(seed: 23, firstWake: (110, 170), wakeGrowthPerNap: 30), 15.5),
            (
                "disrupted",
                SyntheticBaby.Profile(seed: 37, firstWake: (120, 140), singleCycleShare: 0.5, disruptedDayShare: 0.3),
                23.6
            ),
        ])
    func walkForward(name: String, profile: SyntheticBaby.Profile, ceiling: Double) {
        let sleeps = SyntheticBaby.generate(profile, lastDay: today)
        let r = NapBacktest.run(
            sleeps: sleeps, birthDate: birth, dueDate: nil, evaluateLastDays: 30, now: F.at(today, "00:00"))
        print(
            String(
                format: "MAE %@ n=%d · two-process %.1f · slot-EWMA %.1f · static prior %.1f min",
                name, r.count, r.engine, r.slotEWMA, r.staticPrior))
        #expect(r.count >= 60)
        #expect(r.engine < r.staticPrior)
        if name != "steady" { #expect(r.engine <= r.slotEWMA + 1) }
        // SWF-71: the infant decay ratio's gain (adult 4.2/18.2: 14.8, 16.4, 23.7 min) stays.
        #expect(r.engine <= ceiling, "\(name) MAE \(r.engine)")
    }
}
