import Foundation

/// One block on the Sleep plan's 24-hour strip, in clock minutes of today (0…1440).
public struct DayBlock: Sendable, Equatable {
    public let startMinute: Int
    public let endMinute: Int
    public let kind: SleepKind
    public let predicted: Bool

    public init(startMinute: Int, endMinute: Int, kind: SleepKind, predicted: Bool) {
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.kind = kind
        self.predicted = predicted
    }
}

/// Today's sleep as the strip draws it (SWF-72): logged sleeps solid, predictions dashed.
public enum SleepDayMap {
    public static func blocks(
        sleeps: [SleepInterval], prediction: SleepPrediction?, now: Date, zone: TimeZone = AppTimeZone.current
    ) -> [DayBlock] {
        var out: [DayBlock] = []
        func add(_ start: Date, _ end: Date, _ kind: SleepKind, predicted: Bool) {
            // Only what overlaps today; a sleep under a minute keeps a zero-width block (drawn 3 pt wide).
            guard end > start, end > dayStart(now, zone), start < dayEnd(now, zone) else { return }
            let from = minute(start, now: now, zone: zone)
            out.append(
                DayBlock(
                    startMinute: from, endMinute: max(from, minute(end, now: now, zone: zone)), kind: kind,
                    predicted: predicted))
        }
        for sleep in sleeps where sleep.start <= now {
            let end = min(sleep.end ?? now, now)
            let kind = NightSleepRule.effectiveKind(
                start: sleep.start, end: end, kind: sleep.kind,
                predicted: sleep.end == nil ? prediction?.state : nil, zone: zone)
            add(sleep.start, end, kind, predicted: false)
        }
        if let prediction {
            switch prediction.state {
            case .asleep, .nightSleep:
                if let wake = prediction.expectedWake?.pointEstimate {
                    add(now, wake, prediction.state == .asleep ? .nap : .night, predicted: true)
                }
            case .awake, .insufficientData:
                break
            }
            for nap in [prediction.nextNap].compactMap({ $0 }) + prediction.remainingNaps {
                let end = nap.pointEstimate.addingTimeInterval(Double(nap.durationMedianMinutes) * 60)
                add(max(now, nap.pointEstimate), end, .nap, predicted: true)
            }
            if let bed = prediction.projectedBedtime?.pointEstimate {
                add(max(now, bed), dayEnd(now, zone), .night, predicted: true)
            }
        }
        return out.sorted { ($0.startMinute, $0.predicted ? 1 : 0) < ($1.startMinute, $1.predicted ? 1 : 0) }
    }

    /// The clock minute of `date` on today's strip, clamped to 0…1440. Clock minutes, so a 23 h
    /// or 25 h day still spans 00:00–24:00.
    public static func minute(_ date: Date, now: Date, zone: TimeZone = AppTimeZone.current) -> Int {
        if date <= dayStart(now, zone) { return 0 }
        if date >= dayEnd(now, zone) { return 1440 }
        return Int(SleepPredictionEngine.minuteOfDay(SleepPredictionEngine.hours(date), in: zone))
    }

    private static func dayStart(_ now: Date, _ zone: TimeZone) -> Date {
        (try? AppTimeZone.dayRange(AppTimeZone.appDateString(at: now, in: zone), in: zone).start) ?? now
    }

    private static func dayEnd(_ now: Date, _ zone: TimeZone) -> Date {
        (try? AppTimeZone.dayRange(AppTimeZone.appDateString(at: now, in: zone), in: zone).end) ?? now
    }
}

/// How far the current stretch is toward its next target, for Today's progress accent.
public enum SleepStretchProgress {
    /// Target: the next nap (awake), bedtime (awake, no naps left), the expected wake (asleep,
    /// night). `nil` with nothing to aim at or under `noSleepSince` (D8). Clamped to 0…1.
    public static func fraction(_ prediction: SleepPrediction?, now: Date) -> Double? {
        guard let prediction, prediction.noSleepSince == nil, let start = prediction.stretchStart else { return nil }
        let target: Date?
        switch prediction.state {
        case .awake:
            target = prediction.nextNap?.pointEstimate ?? prediction.projectedBedtime?.pointEstimate
        case .asleep, .nightSleep:
            target = prediction.expectedWake?.pointEstimate
        case .insufficientData:
            target = nil
        }
        guard let target else { return nil }
        let span = target.timeIntervalSince(start)
        guard span > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(start) / span))
    }
}

/// One plan's headline for Compare: the next nap (awake) or wake (asleep), naps still ahead, bedtime.
public struct SleepPlanSummary: Sendable, Equatable {
    public let next: Date?
    public let nextIsWake: Bool
    public let moreNaps: Int
    public let bedtime: Date?

    public init(next: Date?, nextIsWake: Bool, moreNaps: Int, bedtime: Date?) {
        self.next = next
        self.nextIsWake = nextIsWake
        self.moreNaps = moreNaps
        self.bedtime = bedtime
    }
}

/// Compare (SWF-72 D6): one alternative to the effective plan, previewed without changing it.
public enum SleepPlanCompare {
    /// Auto with A planned naps → A − 1 (when it's still ≥ 1 and ≥ the naps done); a fixed count →
    /// Auto. `nil` when there's nothing to compare: at night, insufficient data or `noSleepSince`.
    public static func alternative(to effective: SleepPlanOverrides, prediction: SleepPrediction)
        -> SleepPlanOverrides?
    {
        guard prediction.state == .awake || prediction.state == .asleep, prediction.noSleepSince == nil,
            let planned = prediction.plannedNapsToday
        else { return nil }
        guard effective.napCount == nil else { return SleepPlanOverrides(bedtimeMinute: effective.bedtimeMinute) }
        let ahead = (prediction.nextNap == nil ? 0 : 1) + prediction.remainingNaps.count
        let done = planned - ahead
        let fewer = planned - 1
        guard fewer >= max(1, done), SleepPlanOverrides.napCounts.contains(fewer) else { return nil }
        return SleepPlanOverrides(napCount: fewer, bedtimeMinute: effective.bedtimeMinute)
    }

    public static func summary(_ prediction: SleepPrediction) -> SleepPlanSummary {
        let asleep = prediction.state == .asleep
        return SleepPlanSummary(
            next: asleep ? prediction.expectedWake?.pointEstimate : prediction.nextNap?.pointEstimate,
            nextIsWake: asleep, moreNaps: (prediction.nextNap == nil ? 0 : 1) + prediction.remainingNaps.count,
            bedtime: prediction.projectedBedtime?.pointEstimate)
    }
}

/// What the rest of the day looks like if the running nap ends at `now + offset` (SWF-72 D7).
public struct SleepWhatIf: Sendable, Equatable {
    public let wakes: Date
    public let napMinutes: Int
    public let nextNap: PredictedNap?
    public let bedtime: PredictedTimeWindow?
    /// New bedtime minus the current plan's, in minutes; 0 within 5 min ("unchanged").
    public let bedtimeShiftMinutes: Int?

    public static let offsets = [0, 15, 30]

    public init(
        wakes: Date, napMinutes: Int, nextNap: PredictedNap?, bedtime: PredictedTimeWindow?, bedtimeShiftMinutes: Int?
    ) {
        self.wakes = wakes
        self.napMinutes = napMinutes
        self.nextNap = nextNap
        self.bedtime = bedtime
        self.bedtimeShiftMinutes = bedtimeShiftMinutes
    }

    /// `nil` unless `current` is a running nap. Never touches the logs: it predicts again on a copy
    /// with the running sleep ended.
    public static func preview(
        birthDate: String, dueDate: String?, sleeps: [SleepInterval], current: SleepPrediction, now: Date,
        offsetMinutes: Int, overrides: SleepPlanOverrides, zone: TimeZone = AppTimeZone.current
    ) -> SleepWhatIf? {
        guard current.state == .asleep,
            let running = sleeps.filter({ $0.end == nil && $0.start <= now }).max(by: { $0.start < $1.start })
        else { return nil }
        let wakes = now.addingTimeInterval(Double(offsetMinutes) * 60)
        let ended = sleeps.map { $0 == running ? SleepInterval(start: $0.start, end: wakes, kind: $0.kind) : $0 }
        let after = SleepPredictionEngine.predict(
            birthDate: birthDate, dueDate: dueDate, sleeps: ended, now: wakes, zone: zone, overrides: overrides)
        var shift: Int?
        if let new = after.projectedBedtime?.pointEstimate, let old = current.projectedBedtime?.pointEstimate {
            shift = Int((new.timeIntervalSince(old) / 60).rounded())
        }
        return SleepWhatIf(
            wakes: wakes, napMinutes: Int((wakes.timeIntervalSince(running.start) / 60).rounded()),
            nextNap: after.nextNap, bedtime: after.projectedBedtime,
            bedtimeShiftMinutes: shift.map { abs($0) <= 5 ? 0 : $0 })
    }
}
