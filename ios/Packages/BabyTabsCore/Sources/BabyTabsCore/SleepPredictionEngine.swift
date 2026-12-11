import Foundation

// MARK: - Values

/// One logged sleep as the engine sees it; `end == nil` is the sleep still running.
public struct SleepInterval: Sendable, Equatable {
    public let start: Date
    public let end: Date?

    public init(start: Date, end: Date?) {
        self.start = start
        self.end = end
    }
}

public struct PredictedTimeWindow: Sendable, Equatable {
    public let windowStart: Date
    public let pointEstimate: Date
    public let windowEnd: Date

    public init(windowStart: Date, pointEstimate: Date, windowEnd: Date) {
        self.windowStart = windowStart
        self.pointEstimate = pointEstimate
        self.windowEnd = windowEnd
    }
}

public struct PredictedNap: Sendable, Equatable {
    public let windowStart: Date
    public let pointEstimate: Date
    public let windowEnd: Date
    /// P25, median and P75 of this baby's naps at that time of day after a similar wake.
    public let durationMinMinutes: Int
    public let durationMedianMinutes: Int
    public let durationMaxMinutes: Int

    public init(
        windowStart: Date, pointEstimate: Date, windowEnd: Date, durationMinMinutes: Int, durationMedianMinutes: Int,
        durationMaxMinutes: Int
    ) {
        self.windowStart = windowStart
        self.pointEstimate = pointEstimate
        self.windowEnd = windowEnd
        self.durationMinMinutes = durationMinMinutes
        self.durationMedianMinutes = durationMedianMinutes
        self.durationMaxMinutes = durationMaxMinutes
    }
}

public enum SleepPredictionState: Sendable, Equatable {
    case awake, asleep, nightSleep, insufficientData
}

public enum SleepPredictionConfidence: Sendable, Equatable {
    case low, medium, high
}

public enum SleepAdjustmentReason: String, Sendable, Equatable {
    case typicalPattern, shortPreviousNap, longPreviousNap, earlyMorningWake, lateMorningWake
    case nightWaking, bedtimeGuardrail, learningBaseline, youngInfantLowConfidence
}

public struct SleepPrediction: Sendable, Equatable {
    public var state: SleepPredictionState
    public var confidence: SleepPredictionConfidence
    public var sampleDays: Int
    public var rollingMaeMinutes: Int?
    public var adjustmentReasons: [SleepAdjustmentReason]
    public var nextNap: PredictedNap?
    /// When the running sleep should end (`.asleep`, `.nightSleep`), or the morning wake during a
    /// night waking.
    public var expectedWake: PredictedTimeWindow?
    /// Daytime naps after `nextNap` (awake) or after the running nap (asleep).
    public var remainingNaps: [PredictedNap]
    public var projectedBedtime: PredictedTimeWindow?
    public var generatedAt: Date
    /// Awake with nothing left to predict: the next nap's (or bedtime's) window ended more than
    /// `pastWindowGrace` ago and no sleep was logged since this wake (SWF-59).
    public var noSleepSince: Date? = nil

    public init(
        state: SleepPredictionState, confidence: SleepPredictionConfidence, sampleDays: Int,
        rollingMaeMinutes: Int? = nil, adjustmentReasons: [SleepAdjustmentReason], nextNap: PredictedNap? = nil,
        expectedWake: PredictedTimeWindow? = nil, remainingNaps: [PredictedNap],
        projectedBedtime: PredictedTimeWindow? = nil, generatedAt: Date, noSleepSince: Date? = nil
    ) {
        self.state = state
        self.confidence = confidence
        self.sampleDays = sampleDays
        self.rollingMaeMinutes = rollingMaeMinutes
        self.adjustmentReasons = adjustmentReasons
        self.nextNap = nextNap
        self.expectedWake = expectedWake
        self.remainingNaps = remainingNaps
        self.projectedBedtime = projectedBedtime
        self.generatedAt = generatedAt
        self.noSleepSince = noSleepSince
    }
}

// MARK: - Age prior

/// Population sleep by developmental age, the starting point the personal fit shrinks toward.
/// Anchors (months → 24 h sleep, daytime sleep, naps/day):
/// - 24 h sleep: Galland et al. 2012 (doi:10.1016/j.smrv.2011.06.001) for 0–2 mo, Paruthi et al.
///   2016 (AASM, 12–16 h at 4–12 mo, midpoint) for 3–8 mo, Iglowstein et al. 2003
///   (doi:10.1542/peds.111.2.302) for 12, 18 and 24 mo.
/// - Daytime sleep: Paavonen et al. 2020 (doi:10.1016/j.sleep.2020.01.009) at 3, 8, 18 and 24 mo,
///   linear in between; held at the 3 mo value below 3 mo.
/// - Naps/day: rounded modal counts (5 → 4 → 3 → 2 → 1) consistent with the polyphasic-to-
///   consolidated course in Mindell et al. 2016 (doi:10.1111/jsr.12414) and Iglowstein 2003.
/// The mean wake window follows: awake hours / (naps + 1); the mean nap: daytime sleep / naps.
public struct SleepAgePrior: Sendable, Equatable {
    public let wakeWindowHours: Double
    public let napHours: Double
    public let napsPerDay: Double
    public let nightHours: Double

    private static let anchors: [(months: Double, total: Double, day: Double, naps: Double)] = [
        (0, 14.6, 5.3, 5),
        (3, 14.0, 5.3, 4),
        (8, 14.0, 3.5, 2.5),
        (12, 13.9, 3.0, 2),
        (18, 13.6, 2.3, 1),
        (24, 13.2, 1.9, 1),
    ]

    public static func forAge(days: Int) -> SleepAgePrior {
        let months = Double(max(0, days)) / 30.4375
        let a = anchors
        var total = a.last!.total
        var day = a.last!.day
        var naps = a.last!.naps
        for (lo, hi) in zip(a, a.dropFirst()) where months < hi.months {
            let f = max(0, (months - lo.months) / (hi.months - lo.months))
            total = lo.total + f * (hi.total - lo.total)
            day = lo.day + f * (hi.day - lo.day)
            naps = lo.naps + f * (hi.naps - lo.naps)
            break
        }
        return SleepAgePrior(
            wakeWindowHours: (24 - total) / (naps + 1), napHours: day / naps, napsPerDay: naps, nightHours: total - day)
    }

    public init(wakeWindowHours: Double, napHours: Double, napsPerDay: Double, nightHours: Double) {
        self.wakeWindowHours = wakeWindowHours
        self.napHours = napHours
        self.napsPerDay = napsPerDay
        self.nightHours = nightHours
    }
}

// MARK: - Engine

/// Adaptive nap prediction: a two-process sleep model (Borbély 1982; Daan, Beersma & Borbély
/// 1984; infants: Jenni & LeBourgeois 2006) fitted to this baby's own logs.
///
/// Sleep pressure S rises toward 1 while awake (time constant τw) and decays toward 0 while asleep
/// (τs = τw · 4.2/18.2, the adult rise/decay ratio of Daan et al. 1984). The baby is predicted to
/// fall asleep when S reaches a circadian threshold that climbs through the day. Because S is
/// integrated over the sleeps actually logged, a short nap leaves more pressure and brings the next
/// nap forward, and a long one pushes it back. τw, the threshold and its slope, and a drift term
/// for growing wake windows are fitted by robust weighted least squares (14-day half-life) with
/// Empirical-Bayes shrinkage toward the age prior. Pure, deterministic and side-effect free.
public enum SleepPredictionEngine {
    public static let minimumSleep: TimeInterval = 5 * 60
    public static let resettleGap: TimeInterval = 15 * 60
    public static let nightWakingGap: TimeInterval = 90 * 60
    public static let staleAfter: TimeInterval = 24 * 3600
    public static let historyDays = 60.0
    public static let halfLifeDays = 14.0
    public static let maxNaps = 6
    public static let youngInfantDays = 84
    /// How long after a nap's or bedtime's window ends it still shows as "Past typical window"
    /// before Today says no sleep was logged instead (SWF-59 D5; same scale as the window
    /// half-widths and the bedtime clamp, no published source).
    public static let pastWindowGrace: TimeInterval = 60 * 60

    public static func predict(birthDate: String, dueDate: String?, sleeps: [SleepInterval], now: Date)
        -> SleepPrediction
    {
        let today = AppTimeZone.appDateString(at: now)
        let ageDays = max(
            0, LeapSchedule.daysBetween(LeapSchedule.origin(birthDate: birthDate, dueDate: dueDate), today) ?? 0)
        let prior = SleepAgePrior.forAge(days: ageDays)
        let nowH = hours(now)

        let (blocks, active) = preprocess(sleeps, now: nowH)
        var empty = SleepPrediction(
            state: .insufficientData, confidence: .low, sampleDays: 0, rollingMaeMinutes: nil,
            adjustmentReasons: [], nextNap: nil, expectedWake: nil, remainingNaps: [], projectedBedtime: nil,
            generatedAt: now
        )
        guard !blocks.isEmpty || active != nil else { return empty }
        if active == nil, let last = blocks.last, nowH - last.end > staleAfter / 3600 { return empty }

        let history = History(blocks: blocks, now: nowH, prior: prior)
        let model = Model.fit(history: history, prior: prior)
        let confidence: SleepPredictionConfidence =
            history.sampleDays < 7 || ageDays < youngInfantDays ? .low : history.sampleDays < 14 ? .medium : .high
        empty.confidence = confidence
        empty.sampleDays = history.sampleDays
        empty.rollingMaeMinutes = history.sampleDays >= 7 ? model.rollingMae.map { Int($0.rounded()) } : nil
        var baseReasons: [SleepAdjustmentReason] = []
        if history.sampleDays < 7 { baseReasons.append(.learningBaseline) }
        if ageDays < youngInfantDays { baseReasons.append(.youngInfantLowConfidence) }
        let planner = Planner(history: history, model: model, prior: prior, confidence: confidence)

        var result = empty
        if let activeStart = active {
            // The state just before this sleep: where pressure stood and what the day still held.
            let before = planner.context(awakeFrom: blocks.last, until: activeStart)
            let planBefore = planner.plan(from: before)
            let startMinute = minuteOfDay(activeStart)
            let tenPm = clock(22 * 60, dayOf: activeStart)
            let isNight =
                startMinute < 330
                || planBefore.naps.isEmpty
                || activeStart >= planBefore.bedtime.pointEstimate - 1.5
                || nowH >= tenPm
            let sAtStart = before.pressure(at: activeStart, model: model)
            if isNight {
                result.state = .nightSleep
                result.expectedWake = planner.morningWake(after: max(activeStart, nowH - 0.01), now: nowH)
            } else {
                result.state = .asleep
                let wake = planner.napWake(start: activeStart, precedingWake: activeStart - before.wakeStart, now: nowH)
                result.expectedWake = wake.window
                let sAtWake = sAtStart * exp(-(wake.point - activeStart) / model.tauS(daysAgo: 0))
                let after = Context(wakeStart: wake.point, pressureAtWake: sAtWake, morningWake: before.morningWake)
                let plan = planner.plan(from: after)
                result.remainingNaps = plan.naps
                result.projectedBedtime = plan.bedtime.window
                if plan.guardrail { baseReasons.append(.bedtimeGuardrail) }
            }
            result.adjustmentReasons = baseReasons.isEmpty ? [.typicalPattern] : baseReasons
            return result
        }

        // Awake.
        let last = blocks[blocks.count - 1]
        let nowMinute = minuteOfDay(nowH)
        if (nowMinute >= 22 * 60 || nowMinute < 330) && history.isNightPiece(blocks.count - 1) {
            result.state = .awake
            result.adjustmentReasons = [.nightWaking] + baseReasons
            result.expectedWake = planner.morningWake(after: nowH, now: nowH)
            return result
        }
        let context = planner.context(awakeFrom: last, until: nowH)
        let plan = planner.plan(from: context)
        result.state = .awake
        result.nextNap = plan.naps.first
        result.remainingNaps = Array(plan.naps.dropFirst())
        result.projectedBedtime = plan.bedtime.window
        // The plan chains forward from the last wake and never looks at now: once the next nap
        // (or bedtime) is well past and nothing was logged, say so and keep only what's ahead.
        if (plan.naps.first?.windowEnd ?? plan.bedtime.window.windowEnd).addingTimeInterval(pastWindowGrace) < now {
            result.noSleepSince = date(last.end)
            result.nextNap = nil
            // Under the notice, only what's still ahead (D3): no grace for the later items.
            result.remainingNaps = plan.naps.dropFirst().filter { $0.windowEnd >= now }
            result.projectedBedtime = plan.bedtime.window.windowEnd >= now ? plan.bedtime.window : nil
        }

        var reasons = baseReasons
        if plan.guardrail { reasons.append(.bedtimeGuardrail) }
        if history.isNightPiece(blocks.count - 1) {
            let typical = history.morningWakeMinute ?? 7 * 60
            let woke = minuteOfDay(last.end)
            if woke < typical - 30 { reasons.append(.earlyMorningWake) }
            if woke > typical + 30 { reasons.append(.lateMorningWake) }
        } else {
            let precedingWake = blocks.count >= 2 ? last.start - blocks[blocks.count - 2].end : prior.wakeWindowHours
            let d = planner.durations(startAt: last.start, precedingWake: precedingWake, survivedPast: 0)
            let minutes = (last.end - last.start) * 60
            if minutes < d.p25 { reasons.append(.shortPreviousNap) }
            if minutes > d.p75 { reasons.append(.longPreviousNap) }
        }
        result.adjustmentReasons = reasons.isEmpty ? [.typicalPattern] : reasons
        return result
    }

    // MARK: Preprocessing

    public struct Block: Equatable {
        public var start: Double
        public var end: Double

        public init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    /// Drops accidental taps, clamps future ends to now, merges overlaps, daytime resettles under
    /// 15 min and night wakings under 90 min that resume before 06:30. Returns completed blocks
    /// (oldest first) and the start of the running sleep, if any.
    public static func preprocess(_ sleeps: [SleepInterval], now: Double) -> (blocks: [Block], active: Double?) {
        var completed: [Block] = []
        var active: Double?
        for sleep in sleeps {
            let start = hours(sleep.start)
            guard start <= now else { continue }
            if let end = sleep.end {
                let clamped = min(hours(end), now)
                if (clamped - start) * 3600 >= minimumSleep { completed.append(Block(start: start, end: clamped)) }
            } else {
                active = max(active ?? start, start)
            }
        }
        completed.sort { $0.start < $1.start }
        var merged: [Block] = []
        for block in completed {
            if var last = merged.last, shouldMerge(last, next: block.start) {
                last.end = max(last.end, block.end)
                merged[merged.count - 1] = last
            } else {
                merged.append(block)
            }
        }
        if let start = active {
            // A completed sleep logged after the running one started belongs to it.
            while let last = merged.last, last.start >= start { merged.removeLast() }
            if let last = merged.last, shouldMerge(last, next: start) {
                active = last.start
                merged.removeLast()
            }
        }
        return (merged, active)
    }

    private static func shouldMerge(_ block: Block, next start: Double) -> Bool {
        let gap = start - block.end
        if gap * 3600 < resettleGap { return true }
        let resume = minuteOfDay(start)
        let paused = minuteOfDay(block.end)
        let inNight: (Double) -> Bool = { $0 >= 19 * 60 || $0 < 390 }
        return gap * 3600 < nightWakingGap && inNight(paused) && inNight(resume)
    }

    // MARK: Time

    /// Engine time is hours since the reference date: elapsed arithmetic is DST-free.
    public static func hours(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate / 3600 }
    public static func date(_ hours: Double) -> Date { Date(timeIntervalSinceReferenceDate: hours * 3600) }

    private static let zone = TimeZone(identifier: AppTimeZone.id)!

    /// Stockholm minutes since local midnight. Offset arithmetic rather than calendar components:
    /// it runs for every block on every prediction.
    public static func minuteOfDay(_ hours: Double) -> Double {
        let seconds = hours * 3600
        let local = seconds + Double(zone.secondsFromGMT(for: date(hours)))
        let r = local.truncatingRemainder(dividingBy: 86400)
        return (r < 0 ? r + 86400 : r) / 60
    }

    /// The instant a Stockholm clock shows `minutes` (may exceed 1440: the next day) on the local
    /// day of `day`. The offset is re-read at the target, so 23 h and 25 h days land right.
    public static func clock(_ minutes: Double, dayOf day: Double) -> Double {
        let seconds = day * 3600
        let offset = Double(zone.secondsFromGMT(for: date(day)))
        let local = seconds + offset
        let midnight = (local / 86400).rounded(.down) * 86400
        let target = midnight + minutes.rounded() * 60
        let targetOffset = Double(zone.secondsFromGMT(for: Date(timeIntervalSinceReferenceDate: target - offset)))
        return (target - targetOffset) / 3600
    }

    // MARK: History

    /// Night/day segmentation and the observations the fit uses.
    public struct History {
        public struct Night {
            public var onset: Double
            public var wake: Double
            public var lastPiece: Int

            public init(onset: Double, wake: Double, lastPiece: Int) {
                self.onset = onset
                self.wake = wake
                self.lastPiece = lastPiece
            }
        }
        public struct Observation {
            public let wakeBlock: Int
            public let morningWake: Double
            public let wakeStart: Double
            public let observed: Double
            public let daysAgo: Double
            public let weight: Double

            public init(
                wakeBlock: Int, morningWake: Double, wakeStart: Double, observed: Double, daysAgo: Double,
                weight: Double
            ) {
                self.wakeBlock = wakeBlock
                self.morningWake = morningWake
                self.wakeStart = wakeStart
                self.observed = observed
                self.daysAgo = daysAgo
                self.weight = weight
            }
        }
        public struct NapSample {
            public let startMinute: Double
            public let precedingWake: Double
            public let minutes: Double
            public let weight: Double

            public init(startMinute: Double, precedingWake: Double, minutes: Double, weight: Double) {
                self.startMinute = startMinute
                self.precedingWake = precedingWake
                self.minutes = minutes
                self.weight = weight
            }
        }

        public let blocks: [Block]
        public let now: Double
        public private(set) var nightPiece: [Bool]
        public private(set) var nights: [Night] = []
        public private(set) var observations: [Observation] = []
        public private(set) var napSamples: [NapSample] = []
        public private(set) var sampleDays = 0
        public private(set) var morningWakeMinute: Double?
        public private(set) var morningWakeSpread: Double = 30
        /// Typical night onset in minutes after local noon (19:30 → 450).
        public private(set) var bedtimeAfterNoon: Double?
        public private(set) var bedtimeSpread: Double = 30
        public private(set) var lastWakeWindow: Double?
        /// Whether naps were logged on recent complete days; false for a baby who has dropped them.
        public private(set) var stillNaps = true

        public init(blocks: [Block], now: Double, prior: SleepAgePrior) {
            self.blocks = blocks
            self.now = now
            nightPiece = Array(repeating: false, count: blocks.count)

            // A block is part of a night when it overlaps 22:00–05:00 local.
            var keyOf: [Int: Double] = [:]
            for (i, b) in blocks.enumerated() {
                for offset in [-1.0, 0] {
                    let ten = SleepPredictionEngine.clock(22 * 60 + offset * 1440, dayOf: b.start)
                    let five = SleepPredictionEngine.clock(29 * 60 + offset * 1440, dayOf: b.start)
                    if b.start < five && b.end > ten {
                        nightPiece[i] = true
                        keyOf[i] = ten
                        break
                    }
                }
            }
            for i in blocks.indices where nightPiece[i] {
                if let last = nights.last, keyOf[last.lastPiece] == keyOf[i] {
                    nights[nights.count - 1].wake = blocks[i].end
                    nights[nights.count - 1].lastPiece = i
                } else {
                    nights.append(Night(onset: blocks[i].start, wake: blocks[i].end, lastPiece: i))
                }
            }

            let windowStart = now - SleepPredictionEngine.historyDays * 24
            let maxWake = max(5, 2.5 * prior.wakeWindowHours)
            var morning: [(Double, Double)] = []
            var bedtimes: [(Double, Double)] = []
            var lastWakes: [(Double, Double)] = []
            var napDays: [Double] = []
            for (k, night) in nights.enumerated() where night.wake >= windowStart {
                let daysAgo = (now - night.wake) / 24
                let weight = pow(0.5, daysAgo / SleepPredictionEngine.halfLifeDays)
                morning.append((SleepPredictionEngine.minuteOfDay(night.wake), weight))
                if night.onset >= windowStart {
                    var onset = SleepPredictionEngine.minuteOfDay(night.onset)
                    if onset < 720 { onset += 1440 }
                    bedtimes.append((onset - 720, weight))
                }
                // A day lasts at most `maxDay` from its morning: after a night that wasn't logged
                // (or days without logs) the next naps would otherwise follow a stale morning.
                let nextOnset = k + 1 < nights.count ? nights[k + 1].onset : nil
                let dayEnd = nextOnset.flatMap { $0 - night.wake < Self.maxDay ? $0 : nil }
                var prevEnd = night.wake
                var prevBlock = night.lastPiece
                var napCount = 0
                for j in (night.lastPiece + 1)..<blocks.count where !nightPiece[j] {
                    let b = blocks[j]
                    if let nextOnset, b.start >= nextOnset { break }
                    if b.start - night.wake >= Self.maxDay { break }
                    let wake = b.start - prevEnd
                    if wake <= maxWake {
                        observations.append(
                            Observation(
                                wakeBlock: prevBlock, morningWake: night.wake, wakeStart: prevEnd, observed: wake,
                                daysAgo: daysAgo, weight: weight))
                        napSamples.append(
                            NapSample(
                                startMinute: SleepPredictionEngine.minuteOfDay(b.start), precedingWake: wake,
                                minutes: (b.end - b.start) * 60, weight: weight))
                    }
                    prevEnd = b.end
                    prevBlock = j
                    napCount += 1
                }
                if let dayEnd {
                    // Bedtime is a crossing too: it teaches the fit the day's last wake window.
                    if napCount > 0, dayEnd - prevEnd <= maxWake {
                        observations.append(
                            Observation(
                                wakeBlock: prevBlock, morningWake: night.wake, wakeStart: prevEnd,
                                observed: dayEnd - prevEnd, daysAgo: daysAgo, weight: weight))
                    }
                    sampleDays += 1
                    if napCount > 0 { lastWakes.append(((dayEnd - prevEnd) * 60, weight)) }
                    if daysAgo <= 14 { napDays.append(Double(napCount)) }
                }
            }
            if let m = Self.quantiles(morning) {
                morningWakeMinute = m.median
                morningWakeSpread = m.iqr
            }
            if let b = Self.quantiles(bedtimes) {
                bedtimeAfterNoon = b.median
                bedtimeSpread = b.iqr
            }
            lastWakeWindow = Self.quantiles(lastWakes)?.median
            stillNaps = napDays.count < 3 || napDays.contains { $0 > 0 }
        }

        public func isNightPiece(_ index: Int) -> Bool { nightPiece.indices.contains(index) && nightPiece[index] }

        /// The morning wake that starts the day containing `time`, if one was logged in the last 20 h.
        public func morningWake(before time: Double) -> Double? {
            nights.last { $0.wake <= time && time - $0.wake < Self.maxDay }?.wake
        }

        /// Hours after a morning wake that can still belong to its day.
        public static let maxDay = 20.0

        public static func quantiles(_ values: [(Double, Double)]) -> (
            p25: Double, median: Double, p75: Double, iqr: Double
        )? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted { $0.0 < $1.0 }
            let total = sorted.reduce(0) { $0 + $1.1 }
            func q(_ p: Double) -> Double {
                var cumulative = 0.0
                for (value, weight) in sorted {
                    cumulative += weight
                    if cumulative >= p * total { return value }
                }
                return sorted.last!.0
            }
            let p25 = q(0.25)
            let p75 = q(0.75)
            return (p25, q(0.5), p75, p75 - p25)
        }
    }

    // MARK: Model

    public struct Model {
        public static let decayRatio = 4.2 / 18.2

        public var logTauW: Double
        public var h0: Double
        public var hSlope: Double
        public var drift: Double
        /// S at the end of each completed block, under these parameters.
        public var pressureAfter: [Double] = []
        public var residualHalfWidth: Double = 20
        public var rollingMae: Double?

        public func tauW(daysAgo: Double) -> Double { exp(logTauW) * max(0.3, 1 - drift * daysAgo / 30) }
        public func tauS(daysAgo: Double) -> Double { tauW(daysAgo: daysAgo) * Self.decayRatio }

        public func threshold(at time: Double, morningWake: Double) -> Double {
            min(0.95, h0 + hSlope * max(0, time - morningWake))
        }

        /// Hours awake until S, starting at `pressure`, meets the rising threshold (fixed point).
        public func wakeWindow(from wakeStart: Double, pressure: Double, morningWake: Double, daysAgo: Double = 0)
            -> Double
        {
            let tau = tauW(daysAgo: daysAgo)
            var w = 0.0
            for _ in 0..<6 {
                let h = threshold(at: wakeStart + w, morningWake: morningWake)
                if pressure >= h { return 1.0 / 6 }
                w = tau * log((1 - pressure) / (1 - h))
            }
            return max(1.0 / 6, w)
        }

        public func trajectory(_ blocks: [Block], now: Double) -> [Double] {
            var out = [Double](repeating: 0, count: blocks.count)
            var s = h0
            for (i, b) in blocks.enumerated() {
                let daysAgo = (now - b.end) / 24
                if i > 0 {
                    let gap = b.start - blocks[i - 1].end
                    s = 1 - (1 - s) * exp(-gap / tauW(daysAgo: daysAgo))
                }
                s *= exp(-(b.end - b.start) / tauS(daysAgo: daysAgo))
                out[i] = s
            }
            return out
        }

        public static func prior(_ prior: SleepAgePrior) -> Model {
            // Solve τw so the age-typical day repeats: a mean nap followed by a mean wake window.
            let h = 0.6 + 0.01 * 4
            var lo = 0.2
            var hi = 40.0
            for _ in 0..<50 {
                let mid = (lo + hi) / 2
                let s0 = h * exp(-prior.napHours / (mid * decayRatio))
                if mid * log((1 - s0) / (1 - h)) < prior.wakeWindowHours { lo = mid } else { hi = mid }
            }
            return Model(logTauW: log((lo + hi) / 2), h0: 0.6, hSlope: 0.01, drift: 0)
        }

        public func get(_ j: Int) -> Double {
            switch j {
            case 0: logTauW
            case 1: h0
            case 2: hSlope
            default: drift
            }
        }

        public mutating func set(_ j: Int, _ value: Double) {
            switch j {
            case 0: logTauW = value
            case 1: h0 = value
            case 2: hSlope = value
            default: drift = value
            }
        }

        public static let lower = [log(0.2), 0.2, 0, -0.5]
        public static let upper = [log(40.0), 0.9, 0.04, 0.5]
        public static let priorScale = [0.4, 0.15, 0.02, 0.2]
        public static let initialStep = [0.15, 0.05, 0.005, 0.05]
        /// Prior weight in units of one fully weighted observation's squared error at σ.
        public static let priorStrength = 2.0

        public func residuals(_ history: History, pressure: [Double]) -> [Double] {
            history.observations.map { o in
                let w = wakeWindow(
                    from: o.wakeStart, pressure: pressure[o.wakeBlock], morningWake: o.morningWake, daysAgo: o.daysAgo)
                return (w - o.observed) * 60
            }
        }

        public func loss(_ history: History, prior: Model, sigma: Double) -> Double {
            let pressure = trajectory(history.blocks, now: history.now)
            var total = 0.0
            for o in history.observations {
                let w = wakeWindow(
                    from: o.wakeStart, pressure: pressure[o.wakeBlock], morningWake: o.morningWake, daysAgo: o.daysAgo)
                let z = abs((w - o.observed) * 60 / sigma)
                total += o.weight * (z <= 1.5 ? 0.5 * z * z : 1.5 * z - 1.125)
            }
            for j in 0..<4 {
                let z = (get(j) - prior.get(j)) / Self.priorScale[j]
                total += Self.priorStrength * 0.5 * z * z
            }
            return total
        }

        /// Deterministic bounded coordinate descent.
        public mutating func descend(_ history: History, prior: Model, sigma: Double) {
            var step = Self.initialStep
            var best = loss(history, prior: prior, sigma: sigma)
            for _ in 0..<30 {
                var improved = false
                for j in 0..<4 {
                    for direction in [1.0, -1.0] {
                        var trial = self
                        trial.set(j, min(Self.upper[j], max(Self.lower[j], trial.get(j) + direction * step[j])))
                        let l = trial.loss(history, prior: prior, sigma: sigma)
                        if l < best - 1e-9 {
                            best = l
                            self = trial
                            improved = true
                            break
                        }
                    }
                }
                if !improved {
                    step = step.map { $0 / 2 }
                    if step[0] < 0.01 { break }
                }
            }
        }

        public static func fit(history: History, prior ageprior: SleepAgePrior) -> Model {
            let start = Model.prior(ageprior)
            var model = start
            if !history.observations.isEmpty {
                model.descend(history, prior: start, sigma: 20)
                // Empirical Bayes: the residual scale (robust, from the data) sets how strongly the
                // prior holds; noisy logs lean on it more.
                let r = model.residuals(history, pressure: model.trajectory(history.blocks, now: history.now))
                let mad = History.quantiles(zip(r, history.observations).map { (abs($0), $1.weight) })?.median ?? 13.5
                let sigma = min(45, max(8, 1.4826 * mad))
                if abs(sigma - 20) > 2 { model.descend(history, prior: start, sigma: sigma) }
            }
            model.pressureAfter = model.trajectory(history.blocks, now: history.now)

            // Causal replay over the last 14 sample days with the fitted parameters.
            let r = model.residuals(history, pressure: model.pressureAfter)
            let recent = zip(r, history.observations).filter { $0.1.daysAgo <= 14 }.map { ($0.0, 1.0) }
            if !recent.isEmpty {
                model.rollingMae = recent.reduce(0) { $0 + abs($1.0) } / Double(recent.count)
                if let q = History.quantiles(recent) { model.residualHalfWidth = q.iqr }
            }
            return model
        }

        public init(
            logTauW: Double, h0: Double, hSlope: Double, drift: Double, pressureAfter: [Double] = [],
            residualHalfWidth: Double = 20, rollingMae: Double? = nil
        ) {
            self.logTauW = logTauW
            self.h0 = h0
            self.hSlope = hSlope
            self.drift = drift
            self.pressureAfter = pressureAfter
            self.residualHalfWidth = residualHalfWidth
            self.rollingMae = rollingMae
        }
    }

    // MARK: Planning

    public struct Context {
        public var wakeStart: Double
        public var pressureAtWake: Double
        public var morningWake: Double

        public func pressure(at time: Double, model: Model) -> Double {
            1 - (1 - pressureAtWake) * exp(-(time - wakeStart) / model.tauW(daysAgo: 0))
        }

        public init(wakeStart: Double, pressureAtWake: Double, morningWake: Double) {
            self.wakeStart = wakeStart
            self.pressureAtWake = pressureAtWake
            self.morningWake = morningWake
        }
    }

    public struct Plan {
        public var naps: [PredictedNap]
        public var bedtime: (pointEstimate: Double, window: PredictedTimeWindow)
        public var guardrail: Bool

        public init(
            naps: [PredictedNap], bedtime: (pointEstimate: Double, window: PredictedTimeWindow), guardrail: Bool
        ) {
            self.naps = naps
            self.bedtime = bedtime
            self.guardrail = guardrail
        }
    }

    public struct Planner {
        public let history: History
        public let model: Model
        public let prior: SleepAgePrior
        public let confidence: SleepPredictionConfidence

        public var startHalfWidth: Double {
            let half = min(30, max(10, model.residualHalfWidth))
            return confidence == .low ? min(30, max(half, 20)) : half
        }

        /// The awake stretch that began at the end of `last` (or with no history, at `until`).
        public func context(awakeFrom last: Block?, until time: Double) -> Context {
            guard let last, let index = history.blocks.firstIndex(of: last) else {
                let fallback = clock(history.morningWakeMinute ?? 7 * 60, dayOf: time)
                return Context(wakeStart: time, pressureAtWake: 0.1, morningWake: min(fallback, time))
            }
            let wakeStart = last.end
            let morning: Double
            if history.isNightPiece(index) {
                morning = wakeStart
            } else if let logged = history.morningWake(before: wakeStart) {
                morning = logged
            } else {
                morning = min(clock(history.morningWakeMinute ?? 7 * 60, dayOf: wakeStart), wakeStart)
            }
            return Context(wakeStart: wakeStart, pressureAtWake: model.pressureAfter[index], morningWake: morning)
        }

        public func durations(startAt start: Double, precedingWake: Double, survivedPast elapsed: Double) -> (
            p25: Double, median: Double, p75: Double
        ) {
            let tod = minuteOfDay(start)
            let wakeMinutes = precedingWake * 60
            var values: [(Double, Double)] = history.napSamples.compactMap { s in
                guard s.minutes > elapsed else { return nil }
                var dt = abs(s.startMinute - tod)
                dt = min(dt, 1440 - dt)
                let dw = s.precedingWake * 60 - wakeMinutes
                return (s.minutes, s.weight * exp(-0.5 * pow(dt / 90, 2)) * exp(-0.5 * pow(dw / 45, 2)))
            }
            let napMinutes = prior.napHours * 60
            for (factor, weight) in [(0.65, 0.4), (1.0, 0.4), (1.35, 0.4)] where napMinutes * factor > elapsed {
                values.append((napMinutes * factor, weight))
            }
            guard let q = History.quantiles(values) else {
                return (elapsed + 5, elapsed + 10, elapsed + 30)
            }
            return (q.p25, q.median, q.p75)
        }

        public func napWake(start: Double, precedingWake: Double, now: Double) -> (
            point: Double, window: PredictedTimeWindow
        ) {
            let elapsed = max(0, (now - start) * 60)
            let d = durations(startAt: start, precedingWake: precedingWake, survivedPast: elapsed)
            let point = max(now, start + d.median / 60)
            return (
                point,
                PredictedTimeWindow(
                    windowStart: date(max(now, start + d.p25 / 60)), pointEstimate: date(point),
                    windowEnd: date(max(point, start + d.p75 / 60))
                )
            )
        }

        public func morningWake(after time: Double, now: Double) -> PredictedTimeWindow {
            let typical = history.morningWakeMinute ?? 7 * 60
            var point = clock(typical, dayOf: time)
            if point <= time { point = clock(typical + 1440, dayOf: time) }
            // A wake more than a day away means the clock time already passed this morning.
            if point - time > 18 { point = clock(typical, dayOf: time) }
            point = max(point, now)
            let half = min(30, max(10, history.morningWakeSpread)) / 60
            return PredictedTimeWindow(
                windowStart: date(max(now, point - half)), pointEstimate: date(point), windowEnd: date(point + half))
        }

        public func plan(from context: Context) -> Plan {
            let bedtimeMinute = (history.bedtimeAfterNoon ?? (7 * 60 - prior.nightHours * 60 + 1440 - 720)) + 720
            let target = clock(bedtimeMinute, dayOf: context.morningWake)
            let earliest = target - 1
            let latest = target + 0.5
            let lastWake = (history.lastWakeWindow ?? prior.wakeWindowHours * 1.25 * 60) / 60
            let bedHalf = min(30, max(10, history.bedtimeSpread)) / 60

            var naps: [PredictedNap] = []
            var t = context.wakeStart
            var s = context.pressureAtWake
            for _ in 0..<maxNaps {
                let crossing = t + model.wakeWindow(from: t, pressure: s, morningWake: context.morningWake)
                let d = durations(startAt: crossing, precedingWake: crossing - t, survivedPast: 0)
                let fits =
                    history.stillNaps
                    && crossing < earliest
                    && crossing + d.median / 60 + 0.75 * lastWake <= latest
                    && crossing - context.wakeStart < 24
                if !fits {
                    let point = min(latest, max(earliest, crossing))
                    let window = PredictedTimeWindow(
                        windowStart: date(point - bedHalf), pointEstimate: date(point), windowEnd: date(point + bedHalf)
                    )
                    return Plan(naps: naps, bedtime: (point, window), guardrail: point < target - 0.25)
                }
                let half = startHalfWidth / 60
                naps.append(
                    PredictedNap(
                        windowStart: date(crossing - half), pointEstimate: date(crossing),
                        windowEnd: date(crossing + half),
                        durationMinMinutes: Int(d.p25.rounded()), durationMedianMinutes: Int(d.median.rounded()),
                        durationMaxMinutes: Int(d.p75.rounded())
                    ))
                let sAtCrossing = 1 - (1 - s) * exp(-(crossing - t) / model.tauW(daysAgo: 0))
                s = sAtCrossing * exp(-(d.median / 60) / model.tauS(daysAgo: 0))
                t = crossing + d.median / 60
            }
            let point = min(latest, max(earliest, t + lastWake))
            let window = PredictedTimeWindow(
                windowStart: date(point - bedHalf), pointEstimate: date(point), windowEnd: date(point + bedHalf))
            return Plan(naps: naps, bedtime: (point, window), guardrail: false)
        }

        public init(history: History, model: Model, prior: SleepAgePrior, confidence: SleepPredictionConfidence) {
            self.history = history
            self.model = model
            self.prior = prior
            self.confidence = confidence
        }
    }
}
