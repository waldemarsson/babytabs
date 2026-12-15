import Foundation
import Testing

@testable import BabyTabsCore

private let today = "2026-11-20"
private let birth = "2026-06-01"
private typealias F = SleepFixture

private func predict(
    _ sleeps: [SleepInterval], at now: Date, birthDate: String = birth, _ overrides: SleepPlanOverrides = .auto
) -> SleepPrediction {
    SleepPredictionEngine.predict(
        birthDate: birthDate, dueDate: nil, sleeps: sleeps, now: now, zone: AppTimeZone.defaultZone,
        overrides: overrides)
}

private func minutes(_ from: Date, _ to: Date) -> Double { to.timeIntervalSince(from) / 60 }

/// Every predicted naps of the plan, the next one first.
private func naps(_ p: SleepPrediction) -> [PredictedNap] { [p.nextNap].compactMap { $0 } + p.remainingNaps }

/// The predicted wake windows (hours): from `start` to each predicted nap and from the last nap's
/// median wake to bedtime.
private func wakeWindows(_ p: SleepPrediction, from start: Date) -> [Double] {
    var out: [Double] = []
    var t = start
    for nap in naps(p) {
        out.append(minutes(t, nap.pointEstimate) / 60)
        t = nap.pointEstimate.addingTimeInterval(Double(nap.durationMedianMinutes) * 60)
    }
    if let bed = p.projectedBedtime { out.append(minutes(t, bed.pointEstimate) / 60) }
    return out
}

private func ageDays(_ birthDate: String) -> Int { LeapSchedule.daysBetween(birthDate, today) ?? 0 }

private let fourNapDays = [("08:15", "09:00"), ("10:45", "11:45"), ("13:30", "14:30"), ("16:15", "16:45")]

@Suite struct SleepPlanOverrideTests {
    @Test("auto reports the planned naps and the stretch start without changing the plan")
    func autoFields() throws {
        let sleeps = F.regularDays(before: today, count: 21)
        let now = F.at(today, "07:00")
        let p = predict(sleeps, at: now)
        #expect(p.plannedNapsToday == 3)
        #expect(p.napCountAdjusted == false)
        #expect(p.stretchStart == F.at(today, "06:30"))
        #expect(p == predict(sleeps, at: now, .auto))
    }

    @Test("a fixed nap count plans exactly that many naps (auto 4 → N 3)")
    func autoFourToThree() throws {
        let born = try AppTimeZone.addDays(-105, to: today)
        let sleeps = F.regularDays(before: today, count: 21, naps: fourNapDays, bedtime: "19:00")
        let now = F.at(today, "07:00")
        let auto = predict(sleeps, at: now, birthDate: born)
        #expect(auto.plannedNapsToday == 4)
        let three = predict(sleeps, at: now, birthDate: born, .init(napCount: 3))
        #expect(naps(three).count == 3)
        #expect(three.plannedNapsToday == 3)
        #expect(three.napCountAdjusted == false)
        let bed = try #require(three.projectedBedtime)
        #expect(abs(minutes(F.at(today, "19:00"), bed.pointEstimate)) <= 60, "\(bed.pointEstimate)")
    }

    @Test("naps already logged count toward N", arguments: [2, 4])
    func countsLoggedNaps(n: Int) throws {
        let sleeps = F.regularDays(before: today, count: 21) + [F.sleep(today, "09:00", "10:15")]
        let p = predict(sleeps, at: F.at(today, "10:30"), .init(napCount: n))
        #expect(naps(p).count == n - 1)
        #expect(p.plannedNapsToday == n)
        #expect(p.napCountAdjusted == false)
    }

    @Test("N 2 with 2 naps done: bedtime only")
    func doneMeansBedtimeOnly() throws {
        let sleeps =
            F.regularDays(before: today, count: 21) + [
                F.sleep(today, "09:00", "10:15"), F.sleep(today, "12:45", "14:00"),
            ]
        let p = predict(sleeps, at: F.at(today, "14:30"), .init(napCount: 2))
        #expect(p.state == .awake)
        #expect(p.nextNap == nil)
        #expect(p.remainingNaps.isEmpty)
        #expect(p.plannedNapsToday == 2)
        #expect(p.projectedBedtime != nil)
        // Auto would still plan the third nap.
        #expect(predict(sleeps, at: F.at(today, "14:30")).nextNap != nil)
    }

    @Test("N 1 at 9 weeks doesn't fit the wake windows: the nearest fitting count, adjusted")
    func adjusted() throws {
        let born = try AppTimeZone.addDays(-63, to: today)
        let sleeps = F.regularDays(
            before: today, count: 10,
            naps: [("08:00", "08:45"), ("10:30", "11:30"), ("13:15", "14:15"), ("16:00", "16:40")],
            bedtime: "19:00")
        let now = F.at(today, "07:00")
        let p = predict(sleeps, at: now, birthDate: born, .init(napCount: 1))
        #expect(p.napCountAdjusted)
        let planned = try #require(p.plannedNapsToday)
        #expect(planned > 1)
        #expect(naps(p).count == planned)
        let prior = SleepAgePrior.forAge(days: ageDays(born)).wakeWindowHours
        for w in wakeWindows(p, from: F.at(today, "06:30")) {
            #expect(w >= 0.67 * prior - 1.0 / 60 && w <= 1.5 * prior + 1.0 / 60, "\(w) h vs prior \(prior) h")
        }
    }

    @Test("asleep: the running nap counts toward N")
    func asleepWithCount() throws {
        let sleeps = F.regularDays(before: today, count: 21) + [F.sleep(today, "09:00", nil)]
        let now = F.at(today, "09:30")
        let p = predict(sleeps, at: now, .init(napCount: 2))
        #expect(p.state == .asleep)
        #expect(p.remainingNaps.count == 1)
        #expect(p.plannedNapsToday == 2)
        #expect(p.stretchStart == F.at(today, "09:00"))
        #expect(predict(sleeps, at: now).plannedNapsToday == 3)
    }

    @Test("a fixed nap count never turns an extra nap into night sleep")
    func extraNapStaysNap() throws {
        let sleeps =
            F.regularDays(before: today, count: 21) + [
                F.sleep(today, "09:00", "10:15"), F.sleep(today, "12:45", "14:00"), F.sleep(today, "16:30", nil),
            ]
        let p = predict(sleeps, at: F.at(today, "16:45"), .init(napCount: 2))
        #expect(p.state == .asleep)
        #expect(p.plannedNapsToday == 3)
    }

    @Test("every predicted wake window stays within 0.67×–1.5× the age prior", arguments: [1, 2, 3, 4])
    func bounds(n: Int) throws {
        let fixtures: [(String, [SleepInterval], [String])] = [
            (birth, F.regularDays(before: today, count: 21), ["07:00", "10:30", "15:00"]),
            (
                try AppTimeZone.addDays(-105, to: today),
                F.regularDays(before: today, count: 21, naps: fourNapDays, bedtime: "19:00"), ["07:00", "12:00"]
            ),
            (
                "2026-01-10", F.regularDays(before: today, count: 21, naps: [("12:30", "14:30")], bedtime: "19:30"),
                ["07:00", "11:00"]
            ),
        ]
        for (born, history, times) in fixtures {
            let prior = SleepAgePrior.forAge(days: ageDays(born)).wakeWindowHours
            for time in times {
                // Today's logs up to `time`, copied from yesterday's pattern.
                let now = F.at(today, time)
                let yesterday = try AppTimeZone.addDays(-1, to: today)
                let todays = history.filter {
                    AppTimeZone.appDateString(at: $0.start, in: AppTimeZone.defaultZone) == yesterday
                        && $0.end! < F.at(yesterday, "19:00")
                }.map {
                    SleepInterval(start: $0.start.addingTimeInterval(86400), end: $0.end!.addingTimeInterval(86400))
                }.filter { $0.end! <= now }
                let p = predict(history + todays, at: now, birthDate: born, .init(napCount: n))
                guard p.state == .awake, !naps(p).isEmpty else { continue }
                let auto = predict(history + todays, at: now, birthDate: born)
                // Auto's own count is Auto's plan (SWF-85 Q3); no count fits at all: the engine's
                // own plan, flagged adjusted.
                if n == auto.plannedNapsToday || (p.napCountAdjusted && naps(p) == naps(auto)) { continue }
                let lastWake = todays.last?.end ?? F.at(today, "06:30")
                for w in wakeWindows(p, from: lastWake) {
                    #expect(
                        w >= 0.67 * prior - 1.0 / 60 && w <= 1.5 * prior + 1.0 / 60,
                        "N \(n) at \(time), born \(born): \(w) h vs prior \(prior) h")
                }
            }
        }
    }

    /// Q3 (b): the count Auto shows is Auto's plan, even when its wake windows run past the D3
    /// bounds a different picked count is held to.
    @Test("picking the nap count Auto shows plans Auto's naps, no note (SWF-85 Q3)")
    func pickingAutosCountIsAuto() throws {
        let born = try AppTimeZone.addDays(-100, to: today)
        let longWindows = [("10:00", "10:45"), ("14:00", "14:45"), ("17:45", "18:15")]
        let sleeps = F.regularDays(before: today, count: 21, naps: longWindows, bedtime: "21:00")
        let now = F.at(today, "07:00")
        let auto = predict(sleeps, at: now, birthDate: born)
        #expect(auto.plannedNapsToday == 3)
        let prior = SleepAgePrior.forAge(days: 100).wakeWindowHours
        #expect(try #require(wakeWindows(auto, from: F.at(today, "06:30")).max()) > 1.5 * prior)
        let three = predict(sleeps, at: now, birthDate: born, .init(napCount: 3))
        #expect(naps(three).count == 3)
        #expect(three.napCountAdjusted == false)
        #expect(naps(three) == naps(auto) && three.projectedBedtime == auto.projectedBedtime)
    }

    @Test("N above auto mid-afternoon never plans a nap before now (review M1)", arguments: ["13:00", "13:30"])
    func neverInThePast(time: String) throws {
        let sleeps = F.regularDays(before: today, count: 21) + [F.sleep(today, "09:00", "10:15")]
        let now = F.at(today, time)
        let p = predict(sleeps, at: now, .init(napCount: 4))
        #expect(p.noSleepSince == nil)
        let next = try #require(p.nextNap)
        #expect(next.pointEstimate >= now, "\(next.pointEstimate)")
        let prior = SleepAgePrior.forAge(days: ageDays(birth)).wakeWindowHours
        for w in wakeWindows(p, from: F.at(today, "10:15")) {
            #expect(w >= 0.67 * prior - 1.0 / 60 && w <= 1.5 * prior + 1.0 / 60, "\(w) h vs prior \(prior) h")
        }
    }

    @Test("a target bedtime moves bedtime toward it inside the clamp", arguments: ["19:00", "21:00"])
    func bedtimeHint(hint: String) throws {
        let sleeps = F.regularDays(before: today, count: 21)
        let now = F.at(today, "07:00")
        let parts = hint.split(separator: ":").compactMap { Int($0) }
        let p = predict(sleeps, at: now, .init(bedtimeMinute: parts[0] * 60 + parts[1]))
        let bed = try #require(p.projectedBedtime)
        let offset = minutes(F.at(today, hint), bed.pointEstimate)
        #expect(offset >= -60 && offset <= 30, "\(bed.pointEstimate)")
        // Auto restores the learned 19:30.
        let auto = try #require(predict(sleeps, at: now).projectedBedtime)
        #expect(abs(minutes(F.at(today, "19:30"), auto.pointEstimate)) <= 15)
        if hint == "21:00" { #expect(bed.pointEstimate > auto.pointEstimate) }
    }

    @Test("a nap count and a target bedtime together")
    func countAndHint() throws {
        let sleeps = F.regularDays(before: today, count: 21)
        let p = predict(sleeps, at: F.at(today, "07:00"), .init(napCount: 2, bedtimeMinute: 20 * 60))
        #expect(naps(p).count == 2)
        let bed = try #require(p.projectedBedtime)
        let offset = minutes(F.at(today, "20:00"), bed.pointEstimate)
        #expect(offset >= -60 && offset <= 30, "\(bed.pointEstimate)")
    }

    @Test("an override stays under 500 ms on 60 days of history")
    func performance() {
        let sleeps = SyntheticBaby.generate(.init(seed: 7, firstWake: (85, 95), wakeGrowthPerNap: 15), lastDay: today)
        let now = F.at(today, "07:00")
        let clock = ContinuousClock()
        let runs = (0..<3).map { _ in
            clock.measure { _ = predict(sleeps, at: now, .init(napCount: 2, bedtimeMinute: 19 * 60)) }
        }.sorted()
        #expect(runs[1] < .milliseconds(500), "took \(runs[1])")
    }
}
