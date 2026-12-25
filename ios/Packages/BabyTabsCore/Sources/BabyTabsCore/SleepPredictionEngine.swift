import Foundation

// MARK: - Values

/// One logged sleep as the engine sees it; `end == nil` is the sleep still running.
public struct SleepInterval: Sendable, Equatable {
    public let start: Date
    public let end: Date?
    /// The parent's night/nap call; `nil` = `NightSleepRule`'s automatic one.
    public let kind: SleepKind?

    public init(start: Date, end: Date?, kind: SleepKind? = nil) {
        self.start = start
        self.end = end
        self.kind = kind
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
    /// The earliest moment after `generatedAt` at which predicting again with no new logs gives a
    /// different answer (a window opening before the mark its start rounds up to, one passing its
    /// grace, a later window ending, the night window's start or end, the 24 h staleness). Today re-runs the engine once `now` passes it.
    public var recomputeAt: Date? = nil
    /// Naps for today's day: logged since the morning wake (a running nap included) plus the
    /// predicted ones; `nil` at night and with insufficient data.
    public var plannedNapsToday: Int? = nil
    /// A preferred nap count didn't fit today's wake-window bounds, so the plan shows the nearest
    /// count that does (`plannedNapsToday`).
    public var napCountAdjusted = false
    /// Where the current stretch began: the last wake while awake, the sleep's start while asleep.
    public var stretchStart: Date? = nil

    public init(
        state: SleepPredictionState, confidence: SleepPredictionConfidence, sampleDays: Int,
        rollingMaeMinutes: Int? = nil, adjustmentReasons: [SleepAdjustmentReason], nextNap: PredictedNap? = nil,
        expectedWake: PredictedTimeWindow? = nil, remainingNaps: [PredictedNap],
        projectedBedtime: PredictedTimeWindow? = nil, generatedAt: Date, noSleepSince: Date? = nil,
        recomputeAt: Date? = nil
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
        self.recomputeAt = recomputeAt
    }
}

/// A parent's steer for today's plan on this device (SWF-72); `.auto` is the engine's own plan.
public struct SleepPlanOverrides: Sendable, Equatable, Hashable {
    /// Total daytime naps for today's day, 1…4, counting naps already logged.
    public var napCount: Int?
    /// Target bedtime as minutes after local midnight in the prediction's zone.
    public var bedtimeMinute: Int?

    public static let auto = SleepPlanOverrides()
    public static let napCounts = 1...4
    public static let bedtimeStep = 15

    /// 18:00–21:30 under the default window; it opens earlier for a night starting before 18:00 and
    /// later for one starting after 22:00, ending 30 min before the night does so a bedtime target
    /// doesn't collide with the automatic night rule (D4, SWF-114 D3).
    public static func bedtimeRange(for window: NightWindow) -> ClosedRange<Int> {
        let floor15 = { (minute: Int) in minute / bedtimeStep * bedtimeStep }
        return min(
            18 * 60, floor15(window.startMinute))...min(
                23 * 60 + 30, max(21 * 60 + 30, floor15(window.startMinute - 30)))
    }

    public init(napCount: Int? = nil, bedtimeMinute: Int? = nil) {
        self.napCount = napCount
        self.bedtimeMinute = bedtimeMinute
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
/// (τs = τw / 6, faster than the adult 4.2/18.2 of Daan et al. 1984; see `Model.decayRatio`).
/// The baby is predicted to fall asleep when S reaches a circadian threshold that climbs through
/// the day. Because S is
/// integrated over the sleeps actually logged, a short nap leaves more pressure and brings the next
/// nap forward, and a long one pushes it back. τw, the threshold and its slope, and a drift term
/// for growing wake windows are fitted by robust weighted least squares (14-day half-life) with
/// Empirical-Bayes shrinkage toward the age prior. Pure, deterministic and side-effect free.
public enum SleepPredictionEngine {
    static let minimumSleep: TimeInterval = 5 * 60
    static let resettleGap: TimeInterval = 15 * 60
    static let nightWakingGap: TimeInterval = 90 * 60
    static let staleAfter: TimeInterval = 24 * 3600
    static let historyDays = 60.0
    static let halfLifeDays = 14.0
    static let maxNaps = 6
    static let youngInfantDays = 84
    /// How long after a nap's or bedtime's window ends it still shows as "Past typical window"
    /// before Today says no sleep was logged instead (SWF-59 D5; same scale as the window
    /// half-widths and the bedtime clamp, no published source).
    static let pastWindowGrace: TimeInterval = 60 * 60

    /// `zone` sets the clock the circadian windows, the night rule and the age's "today" use;
    /// `nightWindow` is the baby's night (SWF-114). Every predicted time is on a 5-minute mark.
    public static func predict(
        birthDate: String, dueDate: String?, sleeps: [SleepInterval], now: Date, zone: TimeZone = AppTimeZone.current,
        overrides: SleepPlanOverrides = .auto, nightWindow: NightWindow = .default
    ) -> SleepPrediction {
        predictExact(
            birthDate: birthDate, dueDate: dueDate, sleeps: sleeps, now: now, zone: zone, overrides: overrides,
            nightWindow: nightWindow
        ).onFiveMinutes()
    }

    /// `predict` before rounding, for the back-test.
    static func predictExact(
        birthDate: String, dueDate: String?, sleeps: [SleepInterval], now: Date, zone: TimeZone = AppTimeZone.current,
        overrides: SleepPlanOverrides = .auto, nightWindow: NightWindow = .default
    ) -> SleepPrediction {
        let today = AppTimeZone.appDateString(at: now, in: zone)
        let ageDays = max(
            0, LeapSchedule.daysBetween(LeapSchedule.origin(birthDate: birthDate, dueDate: dueDate), today) ?? 0)
        let prior = SleepAgePrior.forAge(days: ageDays)
        let nowH = hours(now)

        let (blocks, active, activeKind) = preprocess(sleeps, now: nowH, zone: zone, window: nightWindow)
        var empty = SleepPrediction(
            state: .insufficientData, confidence: .low, sampleDays: 0, rollingMaeMinutes: nil,
            adjustmentReasons: [], nextNap: nil, expectedWake: nil, remainingNaps: [], projectedBedtime: nil,
            generatedAt: now
        )
        guard !blocks.isEmpty || active != nil else { return empty }
        if active == nil, let last = blocks.last, nowH - last.end > staleAfter / 3600 { return empty }

        let history = History(blocks: blocks, now: nowH, prior: prior, zone: zone, window: nightWindow)
        let model = Model.fit(history: history, prior: prior)
        let confidence: SleepPredictionConfidence =
            history.sampleDays < 7 || ageDays < youngInfantDays ? .low : history.sampleDays < 14 ? .medium : .high
        empty.confidence = confidence
        empty.sampleDays = history.sampleDays
        empty.rollingMaeMinutes = history.sampleDays >= 7 ? model.rollingMae.map { Int($0.rounded()) } : nil
        var baseReasons: [SleepAdjustmentReason] = []
        if history.sampleDays < 7 { baseReasons.append(.learningBaseline) }
        if ageDays < youngInfantDays { baseReasons.append(.youngInfantLowConfidence) }
        let planner = Planner(
            history: history, model: model, prior: prior, confidence: confidence, bedtimeMinute: overrides.bedtimeMinute
        )

        var result = empty
        if let activeStart = active {
            // The state just before this sleep: where pressure stood and what the day still held.
            let before = planner.context(awakeFrom: blocks.last, until: activeStart)
            // The night/nap call uses the automatic nap count: an extra nap past a fixed count is
            // still a nap, not the night.
            let planBefore = planner.plan(from: before)
            let startMinute = minuteOfDay(activeStart, in: zone)
            let nightStart = clock(Double(nightWindow.startMinute), dayOf: activeStart, in: zone)
            // A parent's night/nap call wins over the heuristic (SWF-71).
            let isNight =
                activeKind.map { $0 == .night }
                ?? (startMinute < Double(nightWindow.endMinute)
                    || planBefore.naps.isEmpty
                    || activeStart >= planBefore.bedtime.pointEstimate - 1.5
                    || nowH >= nightStart)
            let sAtStart = before.pressure(at: activeStart, model: model)
            // An unmarked nap still running when the night window opens turns night sleep then.
            if !isNight && activeKind == nil { result.recomputeAt = date(nightStart) }
            result.stretchStart = date(activeStart)
            if isNight {
                result.state = .nightSleep
                result.expectedWake = planner.morningWake(after: max(activeStart, nowH - 0.01), now: nowH)
            } else {
                result.state = .asleep
                let wake = planner.napWake(start: activeStart, precedingWake: activeStart - before.wakeStart, now: nowH)
                result.expectedWake = wake.window
                let sAtWake = sAtStart * exp(-(wake.point - activeStart) / model.tauS(daysAgo: 0))
                let after = Context(wakeStart: wake.point, pressureAtWake: sAtWake, morningWake: before.morningWake)
                let done = planner.napsDone(since: before.morningWake, before: activeStart) + 1
                let plan = planner.plan(from: after, napCount: overrides.napCount, done: done)
                result.remainingNaps = plan.naps
                result.plannedNapsToday = done + plan.naps.count
                result.napCountAdjusted = plan.adjusted
                result.projectedBedtime = plan.bedtime.window
                if plan.guardrail { baseReasons.append(.bedtimeGuardrail) }
            }
            result.adjustmentReasons = baseReasons.isEmpty ? [.typicalPattern] : baseReasons
            return result
        }

        // Awake.
        let last = blocks[blocks.count - 1]
        let nowMinute = minuteOfDay(nowH, in: zone)
        result.stretchStart = date(last.end)
        // A sleep marked night that ended this evening has already begun the night.
        let markedEvening =
            last.kind == .night && minuteOfDay(last.end, in: zone) >= 720 && nowMinute >= 720 && nowH - last.end < 12
        // A night piece that ended 12 h or more ago was the morning, not a waking: the day since
        // went unlogged, which the notice below says (SWF-85 F6).
        let nightWakingEnds = last.end + 12
        if (nightWindow.contains(minute: nowMinute) || markedEvening) && history.isNightPiece(blocks.count - 1)
            && nowH < nightWakingEnds
        {
            result.state = .awake
            result.adjustmentReasons = [.nightWaking] + baseReasons
            result.expectedWake = planner.morningWake(after: nowH, now: nowH)
            let endMinute = Double(nightWindow.endMinute)
            let nightEnd = clock(endMinute, dayOf: nowH, in: zone)
            result.recomputeAt = date(
                min(nightEnd >= nowH ? nightEnd : clock(endMinute + 1440, dayOf: nowH, in: zone), nightWakingEnds))
            return result
        }
        let context = planner.context(awakeFrom: last, until: nowH)
        let done = planner.napsDone(since: context.morningWake, before: nowH)
        let plan = planner.plan(from: context, napCount: overrides.napCount, done: done)
        result.state = .awake
        result.plannedNapsToday = done + plan.naps.count
        result.napCountAdjusted = plan.adjusted
        result.nextNap = plan.naps.first
        result.remainingNaps = Array(plan.naps.dropFirst())
        result.projectedBedtime = plan.bedtime.window
        // The plan chains forward from the last wake and never looks at now: once the next nap
        // (or bedtime) is well past and nothing was logged, say so and keep only what's ahead.
        let firstGraceEnd = (plan.naps.first?.windowEnd ?? plan.bedtime.window.windowEnd).addingTimeInterval(
            pastWindowGrace)
        // Times at which the answer below changes on its own (staleness, the night-waking switch).
        var boundaries = [date(last.end + staleAfter / 3600)]
        let nightStart = clock(Double(nightWindow.startMinute), dayOf: nowH, in: zone)
        if history.isNightPiece(blocks.count - 1) && nightStart < nightWakingEnds {
            boundaries.append(date(nightStart))
        }
        if firstGraceEnd < now {
            result.noSleepSince = date(last.end)
            result.nextNap = nil
            // Under the notice, only what's still ahead (D3): no grace for the later items.
            result.remainingNaps = plan.naps.dropFirst().filter { $0.windowEnd >= now }
            result.projectedBedtime = plan.bedtime.window.windowEnd >= now ? plan.bedtime.window : nil
            boundaries += result.remainingNaps.map(\.windowEnd) + [result.projectedBedtime?.windowEnd].compactMap { $0 }
        } else {
            boundaries.append(firstGraceEnd)
        }
        result.recomputeAt = boundaries.filter { $0 >= now }.min()

        var reasons = baseReasons
        if plan.guardrail { reasons.append(.bedtimeGuardrail) }
        if history.isNightPiece(blocks.count - 1) {
            let typical = history.morningWakeMinute ?? 7 * 60
            let woke = minuteOfDay(last.end, in: zone)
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

    struct Block: Equatable {
        var start: Double
        var end: Double
        var kind: SleepKind? = nil
    }

    /// Drops accidental taps, clamps future ends to now, merges overlaps, daytime resettles under
    /// 15 min and night wakings under 90 min between 19:00 and 06:30 or inside the night window.
    /// Returns completed blocks (oldest first) and the start and night/nap call of the running sleep,
    /// if any.
    static func preprocess(_ sleeps: [SleepInterval], now: Double, zone: TimeZone, window: NightWindow = .default)
        -> (
            blocks: [Block], active: Double?, activeKind: SleepKind?
        )
    {
        var completed: [Block] = []
        var active: Double?
        var activeKind: SleepKind?
        for sleep in sleeps {
            let start = hours(sleep.start)
            guard start <= now else { continue }
            if let end = sleep.end {
                let clamped = min(hours(end), now)
                if (clamped - start) * 3600 >= minimumSleep {
                    completed.append(Block(start: start, end: clamped, kind: sleep.kind))
                }
            } else if start >= active ?? start {
                active = start
                activeKind = sleep.kind
            }
        }
        completed.sort { $0.start < $1.start }
        var merged: [Block] = []
        for block in completed {
            if var last = merged.last,
                shouldMerge(last, next: block.start, kind: block.kind, zone: zone, window: window)
            {
                last.end = max(last.end, block.end)
                last.kind = combined(last.kind, block.kind)
                merged[merged.count - 1] = last
            } else {
                merged.append(block)
            }
        }
        if let start = active {
            // A completed sleep logged after the running one started belongs to it.
            while let last = merged.last, last.start >= start { merged.removeLast() }
            if let last = merged.last, shouldMerge(last, next: start, kind: activeKind, zone: zone, window: window) {
                active = last.start
                activeKind = combined(last.kind, activeKind)
                merged.removeLast()
            }
        }
        return (merged, active, activeKind)
    }

    /// A sleep marked nap is never joined to another as a night waking; a resettle still is.
    private static func shouldMerge(
        _ block: Block, next start: Double, kind: SleepKind?, zone: TimeZone, window: NightWindow
    ) -> Bool {
        let gap = start - block.end
        if gap * 3600 < resettleGap { return true }
        if block.kind == .nap || kind == .nap { return false }
        let resume = minuteOfDay(start, in: zone)
        let paused = minuteOfDay(block.end, in: zone)
        let inNight: (Double) -> Bool = { $0 >= 19 * 60 || $0 < 390 || window.contains(minute: $0) }
        return gap * 3600 < nightWakingGap && inNight(paused) && inNight(resume)
    }

    /// Two merged pieces' call: night if either was marked night, else nap if either was a nap.
    private static func combined(_ a: SleepKind?, _ b: SleepKind?) -> SleepKind? {
        a == .night || b == .night ? .night : a ?? b
    }

    // MARK: Time

    /// Engine time is hours since the reference date: elapsed arithmetic is DST-free.
    static func hours(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate / 3600 }
    static func date(_ hours: Double) -> Date { Date(timeIntervalSinceReferenceDate: hours * 3600) }

    /// Minutes since local midnight in `zone`. Offset arithmetic rather than calendar components:
    /// it runs for every block on every prediction.
    static func minuteOfDay(_ hours: Double, in zone: TimeZone) -> Double {
        let seconds = hours * 3600
        let local = seconds + Double(zone.secondsFromGMT(for: date(hours)))
        let r = local.truncatingRemainder(dividingBy: 86400)
        return (r < 0 ? r + 86400 : r) / 60
    }

    /// The instant a clock in `zone` shows `minutes` (may exceed 1440: the next day) on the local
    /// day of `day`. The offset is re-read at the target, so 23 h and 25 h days land right.
    static func clock(_ minutes: Double, dayOf day: Double, in zone: TimeZone) -> Double {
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
    struct History {
        struct Night {
            var onset: Double
            var wake: Double
            var lastPiece: Int
        }
        struct Observation {
            let wakeBlock: Int
            let morningWake: Double
            let wakeStart: Double
            let observed: Double
            let daysAgo: Double
            let weight: Double
        }
        struct NapSample {
            let startMinute: Double
            let precedingWake: Double
            let minutes: Double
            let weight: Double
        }

        let blocks: [Block]
        let now: Double
        let zone: TimeZone
        let window: NightWindow
        private(set) var nightPiece: [Bool]
        private(set) var nights: [Night] = []
        private(set) var observations: [Observation] = []
        private(set) var napSamples: [NapSample] = []
        private(set) var sampleDays = 0
        private(set) var morningWakeMinute: Double?
        private(set) var morningWakeSpread: Double = 30
        /// Typical night onset in minutes after local noon (19:30 → 450).
        private(set) var bedtimeAfterNoon: Double?
        private(set) var bedtimeSpread: Double = 30
        private(set) var lastWakeWindow: Double?
        /// Whether naps were logged on recent complete days; false for a baby who has dropped them.
        private(set) var stillNaps = true

        init(blocks: [Block], now: Double, prior: SleepAgePrior, zone: TimeZone, window: NightWindow = .default) {
            self.blocks = blocks
            self.now = now
            self.zone = zone
            self.window = window
            nightPiece = Array(repeating: false, count: blocks.count)

            var keyOf: [Int: Double] = [:]
            for (i, b) in blocks.enumerated() {
                if let onset = NightSleepRule.nightOnset(
                    start: b.start, end: b.end, kind: b.kind, window: window, zone: zone)
                {
                    nightPiece[i] = true
                    keyOf[i] = onset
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
                morning.append((SleepPredictionEngine.minuteOfDay(night.wake, in: zone), weight))
                if night.onset >= windowStart {
                    var onset = SleepPredictionEngine.minuteOfDay(night.onset, in: zone)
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
                                startMinute: SleepPredictionEngine.minuteOfDay(b.start, in: zone), precedingWake: wake,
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

        func isNightPiece(_ index: Int) -> Bool { nightPiece.indices.contains(index) && nightPiece[index] }

        /// The morning wake that starts the day containing `time`, if one was logged in the last 20 h.
        func morningWake(before time: Double) -> Double? {
            nights.last { $0.wake <= time && time - $0.wake < Self.maxDay }?.wake
        }

        /// Hours after a morning wake that can still belong to its day.
        static let maxDay = 20.0

        static func quantiles(_ values: [(Double, Double)]) -> (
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

    struct Model {
        /// τs/τw. The adult ratio 4.2/18.2 (Daan et al. 1984) left too much pressure after naps: on the
        /// walk-forward backtest, ratios 0.15–0.18 beat it on every profile and 1/6 sits mid-plateau
        /// (SWF-71: MAE steady 14.8 → 14.1, transition 16.4 → 14.9, disrupted 23.7 → 23.4, JSON
        /// fixture 16.3 → 15.2 min). Infants discharge sleep pressure fast (Jenni & LeBourgeois 2006).
        static let decayRatio = 1.0 / 6

        var logTauW: Double
        var h0: Double
        var hSlope: Double
        var drift: Double
        /// S at the end of each completed block, under these parameters.
        var pressureAfter: [Double] = []
        var residualHalfWidth: Double = 20
        var rollingMae: Double?

        func tauW(daysAgo: Double) -> Double { exp(logTauW) * max(0.3, 1 - drift * daysAgo / 30) }
        func tauS(daysAgo: Double) -> Double { tauW(daysAgo: daysAgo) * Self.decayRatio }

        func threshold(at time: Double, morningWake: Double) -> Double {
            min(0.95, h0 + hSlope * max(0, time - morningWake))
        }

        /// Hours awake until S, starting at `pressure`, meets the rising threshold (fixed point).
        func wakeWindow(from wakeStart: Double, pressure: Double, morningWake: Double, daysAgo: Double = 0)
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

        func trajectory(_ blocks: [Block], now: Double) -> [Double] {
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

        static func prior(_ prior: SleepAgePrior) -> Model {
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

        func get(_ j: Int) -> Double {
            switch j {
            case 0: logTauW
            case 1: h0
            case 2: hSlope
            default: drift
            }
        }

        mutating func set(_ j: Int, _ value: Double) {
            switch j {
            case 0: logTauW = value
            case 1: h0 = value
            case 2: hSlope = value
            default: drift = value
            }
        }

        static let lower = [log(0.2), 0.2, 0, -0.5]
        static let upper = [log(40.0), 0.9, 0.04, 0.5]
        static let priorScale = [0.4, 0.15, 0.02, 0.2]
        static let initialStep = [0.15, 0.05, 0.005, 0.05]
        /// Prior weight in units of one fully weighted observation's squared error at σ.
        static let priorStrength = 2.0

        func residuals(_ history: History, pressure: [Double]) -> [Double] {
            history.observations.map { o in
                let w = wakeWindow(
                    from: o.wakeStart, pressure: pressure[o.wakeBlock], morningWake: o.morningWake, daysAgo: o.daysAgo)
                return (w - o.observed) * 60
            }
        }

        func loss(_ history: History, prior: Model, sigma: Double) -> Double {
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
        mutating func descend(_ history: History, prior: Model, sigma: Double) {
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

        static func fit(history: History, prior ageprior: SleepAgePrior) -> Model {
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
    }

    // MARK: Planning

    struct Context {
        var wakeStart: Double
        var pressureAtWake: Double
        var morningWake: Double

        func pressure(at time: Double, model: Model) -> Double {
            1 - (1 - pressureAtWake) * exp(-(time - wakeStart) / model.tauW(daysAgo: 0))
        }
    }

    struct Plan {
        var naps: [PredictedNap]
        var bedtime: (pointEstimate: Double, window: PredictedTimeWindow)
        var guardrail: Bool
        /// A fixed nap count didn't fit and the plan holds the nearest count that does.
        var adjusted = false
    }

    struct Planner {
        let history: History
        let model: Model
        let prior: SleepAgePrior
        let confidence: SleepPredictionConfidence
        /// The parent's target bedtime, minutes after local midnight; `nil` = the learned one.
        var bedtimeMinute: Int? = nil

        var startHalfWidth: Double {
            let half = min(30, max(10, model.residualHalfWidth))
            return confidence == .low ? min(30, max(half, 20)) : half
        }

        /// The awake stretch that began at the end of `last` (or with no history, at `until`).
        func context(awakeFrom last: Block?, until time: Double) -> Context {
            guard let last, let index = history.blocks.firstIndex(of: last) else {
                let fallback = clock(history.morningWakeMinute ?? 7 * 60, dayOf: time, in: history.zone)
                return Context(wakeStart: time, pressureAtWake: 0.1, morningWake: min(fallback, time))
            }
            let wakeStart = last.end
            let morning: Double
            if history.isNightPiece(index) {
                morning = wakeStart
            } else if let logged = history.morningWake(before: wakeStart) {
                morning = logged
            } else {
                morning = min(clock(history.morningWakeMinute ?? 7 * 60, dayOf: wakeStart, in: history.zone), wakeStart)
            }
            return Context(wakeStart: wakeStart, pressureAtWake: model.pressureAfter[index], morningWake: morning)
        }

        func durations(startAt start: Double, precedingWake: Double, survivedPast elapsed: Double) -> (
            p25: Double, median: Double, p75: Double
        ) {
            let tod = minuteOfDay(start, in: history.zone)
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

        func napWake(start: Double, precedingWake: Double, now: Double) -> (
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

        func morningWake(after time: Double, now: Double) -> PredictedTimeWindow {
            let typical = history.morningWakeMinute ?? 7 * 60
            var point = clock(typical, dayOf: time, in: history.zone)
            if point <= time { point = clock(typical + 1440, dayOf: time, in: history.zone) }
            // A wake more than a day away means the clock time already passed this morning.
            if point - time > 18 { point = clock(typical, dayOf: time, in: history.zone) }
            point = max(point, now)
            let half = min(30, max(10, history.morningWakeSpread)) / 60
            return PredictedTimeWindow(
                windowStart: date(max(now, point - half)), pointEstimate: date(point), windowEnd: date(point + half))
        }

        /// Completed daytime naps that started in the day beginning at `morningWake`, before `time`.
        func napsDone(since morningWake: Double, before time: Double) -> Int {
            history.blocks.indices.filter {
                !history.isNightPiece($0) && history.blocks[$0].start >= morningWake && history.blocks[$0].start < time
            }.count
        }

        private var lastWake: Double { (history.lastWakeWindow ?? prior.wakeWindowHours * 1.25 * 60) / 60 }
        private var bedHalf: Double { min(30, max(10, history.bedtimeSpread)) / 60 }

        /// Bedtime's target and the clamp around it for the day that began at `morningWake`.
        private func bedtimeBounds(_ morningWake: Double) -> (earliest: Double, target: Double, latest: Double) {
            let learned = (history.bedtimeAfterNoon ?? (7 * 60 - prior.nightHours * 60 + 1440 - 720)) + 720
            let target = clock(bedtimeMinute.map(Double.init) ?? learned, dayOf: morningWake, in: history.zone)
            return (target - 1, target, target + 0.5)
        }

        private func bedtime(at point: Double) -> (pointEstimate: Double, window: PredictedTimeWindow) {
            (
                point,
                PredictedTimeWindow(
                    windowStart: date(point - bedHalf), pointEstimate: date(point), windowEnd: date(point + bedHalf))
            )
        }

        /// The plan with `napCount` total naps today (`done` of them already logged), or the
        /// automatic plan when `napCount` is `nil`. N that doesn't fit the wake-window bounds plans
        /// the nearest count that does (fewer first on a tie); `done ≥ N` is bedtime only (D2).
        /// N equal to the automatic plan's count is the automatic plan, as Auto shows it (SWF-85 Q3).
        func plan(from context: Context, napCount: Int?, done: Int) -> Plan {
            let auto = plan(from: context)
            guard let napCount, napCount != done + auto.naps.count else { return auto }
            let wanted = max(0, napCount - done)
            if wanted == 0 {
                let (earliest, _, latest) = bedtimeBounds(context.morningWake)
                return Plan(
                    naps: [], bedtime: bedtime(at: min(latest, max(earliest, context.wakeStart + lastWake))),
                    guardrail: false)
            }
            for distance in 0...maxNaps {
                for count in Set([wanted - distance, wanted + distance]).sorted() where (0...maxNaps).contains(count) {
                    if var plan = fixedPlan(from: context, naps: count) {
                        plan.adjusted = count != wanted
                        return plan
                    }
                }
            }
            var plan = auto
            plan.adjusted = true
            return plan
        }

        /// Exactly `count` naps before bedtime: the model's own wake windows and nap lengths, all
        /// windows stretched by one factor so bedtime lands as near its target as the clamp
        /// allows and the first nap isn't before now. `nil` when no factor keeps every window
        /// within 0.67×–1.5× the age prior (D3).
        private func fixedPlan(from context: Context, naps count: Int) -> Plan? {
            var windows: [Double] = []
            var lengths: [(p25: Double, median: Double, p75: Double)] = []
            var t = context.wakeStart
            var s = context.pressureAtWake
            for _ in 0..<count {
                let w = model.wakeWindow(from: t, pressure: s, morningWake: context.morningWake)
                let d = durations(startAt: t + w, precedingWake: w, survivedPast: 0)
                windows.append(w)
                lengths.append(d)
                s = (1 - (1 - s) * exp(-w / model.tauW(daysAgo: 0))) * exp(-(d.median / 60) / model.tauS(daysAgo: 0))
                t += w + d.median / 60
            }
            windows.append(lastWake)
            let (earliest, target, latest) = bedtimeBounds(context.morningWake)
            let awake = windows.reduce(0, +)
            let fixed = context.wakeStart + lengths.reduce(0) { $0 + $1.median / 60 }
            var lo = (earliest - fixed) / awake
            var hi = (latest - fixed) / awake
            for w in windows {
                lo = max(lo, Self.minWakeFactor * prior.wakeWindowHours / w)
                hi = min(hi, Self.maxWakeFactor * prior.wakeWindowHours / w)
            }
            // The naps still ahead: the first one never lands before now (a shorter-window plan
            // picked mid-afternoon would otherwise start overdue).
            if count > 0 { lo = max(lo, (history.now - context.wakeStart) / windows[0]) }
            guard lo <= hi else { return nil }
            let k = min(hi, max(lo, (target - fixed) / awake))
            var naps: [PredictedNap] = []
            t = context.wakeStart
            let half = startHalfWidth / 60
            for (w, d) in zip(windows, lengths) {
                let crossing = t + k * w
                naps.append(
                    PredictedNap(
                        windowStart: date(crossing - half), pointEstimate: date(crossing),
                        windowEnd: date(crossing + half),
                        durationMinMinutes: Int(d.p25.rounded()), durationMedianMinutes: Int(d.median.rounded()),
                        durationMaxMinutes: Int(d.p75.rounded())
                    ))
                t = crossing + d.median / 60
            }
            return Plan(naps: naps, bedtime: bedtime(at: t + k * windows[count]), guardrail: false)
        }

        /// Wake-window bounds under a fixed nap count, as multiples of the age prior's mean wake
        /// window (D3: no published bound; keeps an override from planning e.g. a 6 h window at 9 weeks).
        static let minWakeFactor = 0.67
        static let maxWakeFactor = 1.5

        func plan(from context: Context) -> Plan {
            let (earliest, target, latest) = bedtimeBounds(context.morningWake)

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
    }
}
