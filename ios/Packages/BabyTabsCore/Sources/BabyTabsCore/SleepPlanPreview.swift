import Foundation

/// One block on the Sleep plan's strip, in clock minutes from the strip's start.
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

/// The current day as the Sleep plan draws it (SWF-180): from the whole hour at or before the day's start,
/// so the night is in one piece, for 24 hours, or on to the hour after now or bedtime. Logged sleeps are
/// solid, predictions dashed. Positions follow the clock, so a time change moves nothing.
public struct SleepPlanStrip: Sendable, Equatable {
    /// The clock minute (0..<1440) at the left edge.
    public let startMinute: Int
    public let length: Int
    /// Now, in minutes from the start.
    public let now: Int
    public let blocks: [DayBlock]

    public init(
        sleeps: [SleepInterval], day: BabyDay, prediction: SleepPrediction?, now: Date,
        nightWindow: NightWindow = .default, zone: TimeZone = AppTimeZone.current
    ) {
        let start = Self.wallMinute(day.start, zone) / 60 * 60
        let bedtime = prediction?.projectedBedtime?.pointEstimate
        let length = [now, bedtime].compactMap { $0 }
            .map { (Self.wallMinute($0, zone) / 60 + 1) * 60 - start }
            .reduce(1440, max)
        func minute(_ date: Date) -> Int { min(length, max(0, Self.wallMinute(date, zone) - start)) }

        var blocks: [DayBlock] = []
        func add(_ from: Int, _ to: Int, _ kind: SleepKind, predicted: Bool) {
            // The hour that repeats in autumn can end a sleep on an earlier clock time.
            blocks.append(DayBlock(startMinute: from, endMinute: max(from, to), kind: kind, predicted: predicted))
        }
        for sleep in sleeps where day.contains(sleep.start) && sleep.start < now {
            let kind = NightSleepRule.kind(
                of: sleep, now: now, predicted: prediction?.state, window: nightWindow, zone: zone)
            add(minute(sleep.start), minute(min(sleep.end ?? now, now)), kind, predicted: false)
        }
        if let prediction {
            // Awake in the night too: it goes on until the morning wake.
            if let wake = prediction.expectedWake?.pointEstimate, wake > now {
                add(minute(now), minute(wake), prediction.state == .asleep ? .nap : .night, predicted: true)
            }
            for nap in [prediction.nextNap].compactMap({ $0 }) + prediction.remainingNaps {
                let end = nap.pointEstimate.addingTimeInterval(Double(nap.usualMinutes) * 60)
                if end > now { add(minute(max(now, nap.pointEstimate)), minute(end), .nap, predicted: true) }
            }
            if let bedtime { add(minute(max(now, bedtime)), length, .night, predicted: true) }
        }
        startMinute = start % 1440
        self.length = length
        self.now = minute(now)
        self.blocks = blocks.sorted { ($0.startMinute, $0.predicted ? 1 : 0) < ($1.startMinute, $1.predicted ? 1 : 0) }
    }

    /// A clock label every 6 hours: its place on the strip and the clock minute it shows.
    public var labels: [(minute: Int, clock: Int)] {
        stride(from: 0, through: length, by: 360).map { ($0, (startMinute + $0) % 1440) }
    }

    /// The block that reads "Night": the widest piece of logged night sleep.
    public var nightLabelIndex: Int? {
        blocks.indices.filter { blocks[$0].kind == .night && !blocks[$0].predicted }
            .max { width(blocks[$0]) < width(blocks[$1]) }
    }

    private func width(_ block: DayBlock) -> Int { block.endMinute - block.startMinute }

    /// Minutes on `zone`'s clock since 1 Jan 2001.
    private static func wallMinute(_ date: Date, _ zone: TimeZone) -> Int {
        Int(((date.timeIntervalSinceReferenceDate + Double(zone.secondsFromGMT(for: date))) / 60).rounded(.down))
    }
}

/// What the rest of the day looks like if the running nap ends at `now + offset` (SWF-72 D7).
public struct SleepWhatIf: Sendable, Equatable {
    public let wakes: Date
    public let napMinutes: Int
    public let nextNap: PredictedNap?
    public let bedtime: PredictedTimeWindow?
    /// New bedtime minus the current plan's, in minutes; 0 is "unchanged".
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
        offsetMinutes: Int, overrides: SleepPlanOverrides, nightWindow: NightWindow = .default,
        zone: TimeZone = AppTimeZone.current
    ) -> SleepWhatIf? {
        guard current.state == .asleep,
            let running = sleeps.filter({ $0.end == nil && $0.start <= now }).max(by: { $0.start < $1.start })
        else { return nil }
        let wakes = now.addingTimeInterval(Double(offsetMinutes) * 60)
        let ended = sleeps.map { $0 == running ? SleepInterval(start: $0.start, end: wakes, kind: $0.kind) : $0 }
        let after = SleepPredictionEngine.predict(
            birthDate: birthDate, dueDate: dueDate, sleeps: ended, now: wakes, zone: zone, overrides: overrides,
            nightWindow: nightWindow)
        var shift: Int?
        if let new = after.projectedBedtime?.pointEstimate, let old = current.projectedBedtime?.pointEstimate {
            shift = Int((new.timeIntervalSince(old) / 60).rounded())
        }
        return SleepWhatIf(
            wakes: wakes, napMinutes: Int((wakes.timeIntervalSince(running.start) / 60).rounded()),
            nextNap: after.nextNap, bedtime: after.projectedBedtime,
            bedtimeShiftMinutes: shift)
    }
}
