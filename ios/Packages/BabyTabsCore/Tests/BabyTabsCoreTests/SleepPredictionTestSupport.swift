import Foundation

@testable import BabyTabsCore

/// Builds Stockholm-local sleep logs for prediction tests.
nonisolated enum SleepFixture {
    /// `day` (`YYYY-MM-DD`) at clock `hhmm` in `zone` (Stockholm); `"25:30"` is 01:30 the next day.
    static func at(_ day: String, _ hhmm: String, in zone: TimeZone = AppTimeZone.defaultZone) -> Date {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        let minutes = Double(parts[0] * 60 + parts[1])
        let (start, _) = try! AppTimeZone.dayRange(day, in: zone)
        return SleepPredictionEngine.date(
            SleepPredictionEngine.clock(minutes, dayOf: SleepPredictionEngine.hours(start) + 1, in: zone))
    }

    static func sleep(_ day: String, _ from: String, _ to: String?, in zone: TimeZone = AppTimeZone.defaultZone)
        -> SleepInterval
    {
        SleepInterval(start: at(day, from, in: zone), end: to.map { at(day, $0, in: zone) })
    }

    static let typicalNaps = [("09:00", "10:15"), ("12:45", "14:00"), ("16:30", "17:00")]

    /// `count` regular days before `today`: night 19:30 → 06:30 and the given naps.
    /// The night into `today` is included (ending 06:30 on `today`).
    static func regularDays(
        before today: String, count: Int, naps: [(String, String)] = typicalNaps,
        bedtime: String = "19:30", wake: String = "06:30", in zone: TimeZone = AppTimeZone.defaultZone
    ) -> [SleepInterval] {
        var out: [SleepInterval] = []
        for offset in stride(from: count, through: 1, by: -1) {
            let day = try! AppTimeZone.addDays(-offset, to: today)
            let next = try! AppTimeZone.addDays(1, to: day)
            out += naps.map { sleep(day, $0.0, $0.1, in: zone) }
            out.append(SleepInterval(start: at(day, bedtime, in: zone), end: at(next, wake, in: zone)))
        }
        return out
    }
}

/// A deterministic pseudo-random source (SplitMix64) so synthetic trajectories never change.
nonisolated struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }

    mutating func normal(_ mean: Double, _ sd: Double) -> Double {
        let u1 = max(next(), 1e-12)
        let u2 = next()
        return mean + sd * sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }

    mutating func uniform(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * next() }
}

/// Synthetic 60-day logs from rules that are independent of the engine's model: wake windows
/// that lengthen through the day and over weeks, a fixed catnap penalty after a short nap, bimodal
/// one-cycle/two-cycle naps, a bedtime cut-off, and split nights.
nonisolated enum SyntheticBaby {
    struct Profile {
        var seed: UInt64
        /// First wake window of the day at the start and end of the 60 days, minutes.
        var firstWake: (start: Double, end: Double)
        var wakeGrowthPerNap: Double = 20
        var shortNapPenalty: Double = 30
        var singleCycleShare: Double = 0.35
        var disruptedDayShare: Double = 0
        var wakeNoise: Double = 12
    }

    static func generate(_ p: Profile, lastDay: String, days: Int = 60) -> [SleepInterval] {
        var rng = SeededRandom(seed: p.seed)
        var out: [SleepInterval] = []
        for offset in stride(from: days, through: 1, by: -1) {
            let day = try! AppTimeZone.addDays(-offset, to: lastDay)
            let next = try! AppTimeZone.addDays(1, to: day)
            let progress = Double(days - offset) / Double(days)
            let firstWake = p.firstWake.start + (p.firstWake.end - p.firstWake.start) * progress
            let disrupted = rng.next() < p.disruptedDayShare
            var t = SleepPredictionEngine.hours(SleepFixture.at(day, "06:30")) + rng.normal(0, 20) / 60
            let bedtimeLatest = SleepPredictionEngine.hours(SleepFixture.at(day, "19:45")) + rng.normal(0, 10) / 60
            var napIndex = 0
            var previousShort = false
            while napIndex < 5 {
                var wake = firstWake + p.wakeGrowthPerNap * Double(napIndex) + rng.normal(0, p.wakeNoise)
                if previousShort { wake -= p.shortNapPenalty }
                if disrupted { wake += rng.normal(0, 35) }
                let napStart = t + max(30, wake) / 60
                let single = rng.next() < (disrupted ? 0.7 : p.singleCycleShare)
                let length = single ? rng.uniform(25, 48) : rng.uniform(75, 110)
                // No nap that would end within 2 h of bedtime.
                if napStart + length / 60 + 2 > bedtimeLatest { break }
                out.append(
                    SleepInterval(
                        start: SleepPredictionEngine.date(napStart),
                        end: SleepPredictionEngine.date(napStart + length / 60)))
                t = napStart + length / 60
                previousShort = length < 50
                napIndex += 1
            }
            let bed = max(t + 2.0, bedtimeLatest - 0.3)
            let morning = SleepPredictionEngine.hours(SleepFixture.at(next, "06:30"))
            // One split night in four: a 20–60 min waking around 02:00.
            if rng.next() < 0.25 {
                let wakeAt = SleepPredictionEngine.hours(SleepFixture.at(next, "02:00")) + rng.normal(0, 0.5)
                let back = wakeAt + rng.uniform(20, 60) / 60
                out.append(
                    SleepInterval(start: SleepPredictionEngine.date(bed), end: SleepPredictionEngine.date(wakeAt)))
                out.append(
                    SleepInterval(start: SleepPredictionEngine.date(back), end: SleepPredictionEngine.date(morning)))
            } else {
                out.append(
                    SleepInterval(start: SleepPredictionEngine.date(bed), end: SleepPredictionEngine.date(morning)))
            }
        }
        return out
    }
}

/// Walk-forward evaluation: each nap start is predicted from what was logged up to the wake that
/// preceded it, with a fresh fit per prediction. Reports mean absolute error in minutes.
nonisolated enum NapBacktest {
    struct Result {
        var engine: Double
        var slotEWMA: Double
        var staticPrior: Double
        var count: Int
    }

    static func run(sleeps: [SleepInterval], birthDate: String, dueDate: String?, evaluateLastDays: Int = 30, now: Date)
        -> Result
    {
        let sorted = sleeps.filter { $0.end != nil }.sorted { $0.start < $1.start }
        let nowH = SleepPredictionEngine.hours(now)
        let (blocks, _, _) = SleepPredictionEngine.preprocess(sorted, now: nowH, zone: AppTimeZone.defaultZone)
        let today = AppTimeZone.appDateString(at: now)
        let age = max(
            0, LeapSchedule.daysBetween(LeapSchedule.origin(birthDate: birthDate, dueDate: dueDate), today) ?? 0)
        let prior = SleepAgePrior.forAge(days: age)
        let history = SleepPredictionEngine.History(
            blocks: blocks, now: nowH, prior: prior, zone: AppTimeZone.defaultZone)
        let cutoff = nowH - Double(evaluateLastDays) * 24

        var engineErr = 0.0
        var slotErr = 0.0
        var priorErr = 0.0
        var n = 0
        var slotMean: [Int: Double] = [:]
        // Slot EWMA learns from every day in order, evaluated only inside the window.
        for (k, night) in history.nights.enumerated() {
            let dayEnd = k + 1 < history.nights.count ? history.nights[k + 1].onset : nowH
            var prevEnd = night.wake
            var slot = 0
            for b in blocks.indices
            where !history.isNightPiece(b) && blocks[b].start > night.wake && blocks[b].start < dayEnd {
                let block = blocks[b]
                let observed = (block.start - prevEnd) * 60
                if prevEnd >= cutoff {
                    let past = sorted.filter { $0.end! <= SleepPredictionEngine.date(prevEnd) }
                    let at = SleepPredictionEngine.date(prevEnd + 1.0 / 60)
                    let prediction = SleepPredictionEngine.predictExact(
                        birthDate: birthDate, dueDate: dueDate, sleeps: past, now: at)
                    if let next = prediction.nextNap {
                        let predicted = (SleepPredictionEngine.hours(next.pointEstimate) - prevEnd) * 60
                        engineErr += abs(predicted - observed)
                        slotErr += abs((slotMean[slot] ?? prior.wakeWindowHours * 60) - observed)
                        priorErr += abs(prior.wakeWindowHours * 60 - observed)
                        n += 1
                    }
                }
                slotMean[slot] = slotMean[slot].map { 0.7 * $0 + 0.3 * observed } ?? observed
                prevEnd = block.end
                slot += 1
            }
        }
        let c = Double(max(1, n))
        return Result(engine: engineErr / c, slotEWMA: slotErr / c, staticPrior: priorErr / c, count: n)
    }
}
