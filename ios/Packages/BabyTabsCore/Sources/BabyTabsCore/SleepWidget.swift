import Foundation

/// Where the current stretch stands relative to its predicted window, matching `SleepTrackPhase`.
public enum SleepWidgetPhase: Sendable, Equatable {
    case beforeWindow
    case windowOpen
    case pastWindow
}

/// What the widget's predicted window aims at.
public enum SleepWidgetTarget: Sendable, Equatable {
    case nap
    case bedtime
    case wake
}

/// Current sleep status for the resolved baby.
public enum SleepWidgetStatus: Sendable, Equatable {
    case asleep(eventId: UUID, startedAt: Date, kind: SleepKind)
    case awake(since: Date, isNightWaking: Bool)
    case notYet
}

/// One baby's input snapshot for `SleepWidgetTimelineBuilder`.
public struct SleepWidgetBabyInput: Sendable, Equatable {
    public let id: UUID
    public let name: String
    public let birthDate: String
    public let dueDate: String?
    public let overrides: SleepPlanOverrides
    /// 60-day prediction window plus any currently running sleep.
    public let sleeps: [SleepInterval]
    /// Event ID of the currently running sleep (`end == nil`), if any.
    public let activeSleepEventId: UUID?
    /// The baby's night (SWF-114).
    public let nightWindow: NightWindow

    public init(
        id: UUID,
        name: String,
        birthDate: String,
        dueDate: String? = nil,
        overrides: SleepPlanOverrides = .auto,
        sleeps: [SleepInterval],
        activeSleepEventId: UUID? = nil,
        nightWindow: NightWindow = .default
    ) {
        self.id = id
        self.name = name
        self.birthDate = birthDate
        self.dueDate = dueDate
        self.overrides = overrides
        self.sleeps = sleeps
        self.activeSleepEventId = activeSleepEventId
        self.nightWindow = nightWindow
    }
}

/// Fully resolved state for a single timeline entry's view rendering.
public struct SleepWidgetSnapshot: Sendable, Equatable {
    public let babyId: UUID
    public let babyName: String
    /// `true` when pinned to a specific baby or when the household has multiple babies.
    public let showBabyName: Bool
    public let status: SleepWidgetStatus
    public let showsNapPrediction: Bool
    public let target: SleepWidgetTarget?
    public let window: PredictedTimeWindow?
    public let phase: SleepWidgetPhase?
    public let track: SleepTrack?
    public let noSleepSince: Date?
    /// Total sleep minutes on the local day of `date` in `timeZone` (including running sleep up to `date`).
    public let todaySleepMinutes: Int
    public let timeZone: TimeZone
    public let date: Date

    public init(
        babyId: UUID,
        babyName: String,
        showBabyName: Bool,
        status: SleepWidgetStatus,
        showsNapPrediction: Bool,
        target: SleepWidgetTarget?,
        window: PredictedTimeWindow?,
        phase: SleepWidgetPhase?,
        track: SleepTrack?,
        noSleepSince: Date?,
        todaySleepMinutes: Int,
        timeZone: TimeZone,
        date: Date
    ) {
        self.babyId = babyId
        self.babyName = babyName
        self.showBabyName = showBabyName
        self.status = status
        self.showsNapPrediction = showsNapPrediction
        self.target = target
        self.window = window
        self.phase = phase
        self.track = track
        self.noSleepSince = noSleepSince
        self.todaySleepMinutes = todaySleepMinutes
        self.timeZone = timeZone
        self.date = date
    }

    public var isAsleep: Bool {
        if case .asleep = status { return true }
        return false
    }

    /// Parameter for `ToggleSleepWidgetIntent`: `nil` starts sleep, non-nil stops that exact event.
    public var stopEventId: UUID? {
        if case .asleep(let eventId, _, _) = status { return eventId }
        return nil
    }
}

/// Top-level content state rendered by `SleepStatusWidget`.
public enum SleepWidgetContent: Sendable, Equatable {
    case ready(SleepWidgetSnapshot)
    case sleepTrackingOff(babyName: String)
    case needsSetup
}

/// One pre-computed point in the widget's timeline.
public struct SleepWidgetTimelineEntry: Sendable, Equatable {
    public let date: Date
    public let content: SleepWidgetContent

    public init(date: Date, content: SleepWidgetContent) {
        self.date = date
        self.content = content
    }
}

/// Builds bounded, prediction-boundary-aware timelines for `SleepStatusWidget` (SWF-75).
/// Pure and deterministic so every transition is tested on macOS under `TZ=Pacific/Auckland`.
public enum SleepWidgetTimelineBuilder {
    public static let maxEntries = 72
    public static let maxRecomputations = 6
    public static let horizon: TimeInterval = 3 * 3600
    public static let fineTickInterval: TimeInterval = 60
    public static let fineTickHorizon: TimeInterval = 30 * 60
    public static let coarseTickInterval: TimeInterval = 5 * 60

    /// Resolves which baby to display: pinned baby if still present, otherwise selected baby,
    /// otherwise the newest baby (`babies.last`, matching `TodayStore`).
    public static func resolveBaby(
        babies: [SleepWidgetBabyInput],
        configuredBabyId: UUID?,
        selectedBabyId: UUID?
    ) -> (baby: SleepWidgetBabyInput, isPinned: Bool)? {
        if let configuredBabyId, let pinned = babies.first(where: { $0.id == configuredBabyId }) {
            return (pinned, true)
        }
        if let selectedBabyId, let selected = babies.first(where: { $0.id == selectedBabyId }) {
            return (selected, false)
        }
        return babies.last.map { ($0, false) }
    }

    public static func buildTimeline(
        tracksSleep: Bool,
        babies: [SleepWidgetBabyInput],
        configuredBabyId: UUID?,
        selectedBabyId: UUID?,
        showsNapPrediction: Bool,
        now: Date,
        zone: TimeZone
    ) -> [SleepWidgetTimelineEntry] {
        guard
            let (baby, isPinned) = resolveBaby(
                babies: babies, configuredBabyId: configuredBabyId, selectedBabyId: selectedBabyId)
        else {
            return [SleepWidgetTimelineEntry(date: now, content: .needsSetup)]
        }
        guard tracksSleep else {
            return [SleepWidgetTimelineEntry(date: now, content: .sleepTrackingOff(babyName: baby.name))]
        }

        let showBabyName = isPinned || babies.count > 1
        let horizonEnd = now.addingTimeInterval(horizon)

        // Step 1: compute predictions only at `now` and when crossing recompute/wake boundaries.
        let segments: [(start: Date, prediction: SleepPrediction?)]
        if showsNapPrediction {
            segments = buildPredictionSegments(baby: baby, now: now, horizonEnd: horizonEnd, zone: zone)
        } else {
            segments = [(start: now, prediction: nil)]
        }

        // Step 2: collect exact boundary instants and periodic ticks.
        var boundaries: [Date] = [now]
        if let midnight = nextMidnight(after: now, in: zone), midnight <= horizonEnd {
            boundaries.append(midnight)
        }
        for segment in segments {
            if segment.start > now && segment.start <= horizonEnd {
                boundaries.append(segment.start)
            }
            guard let prediction = segment.prediction else { continue }
            if let (_, window) = activeWindow(for: prediction) {
                if window.windowStart >= now && window.windowStart <= horizonEnd {
                    boundaries.append(window.windowStart)
                }
                let past = window.windowEnd.addingTimeInterval(1)
                if past >= now && past <= horizonEnd {
                    boundaries.append(past)
                }
            }
            if let recompute = prediction.recomputeAt?.addingTimeInterval(1),
                recompute >= now && recompute <= horizonEnd
            {
                boundaries.append(recompute)
            }
        }

        var ticks: [Date] = []
        var tick = now.addingTimeInterval(fineTickInterval)
        let fineEnd = min(horizonEnd, now.addingTimeInterval(fineTickHorizon))
        while tick <= fineEnd {
            ticks.append(tick)
            tick = tick.addingTimeInterval(fineTickInterval)
        }
        var coarse = now.addingTimeInterval(fineTickHorizon + coarseTickInterval)
        while coarse <= horizonEnd {
            ticks.append(coarse)
            coarse = coarse.addingTimeInterval(coarseTickInterval)
        }

        let dates = mergeDates(boundaries: boundaries, ticks: ticks, limit: maxEntries)

        // Step 3: materialize snapshots reusing the active prediction segment for each timestamp.
        var segmentIndex = 0
        return dates.map { date in
            while segmentIndex + 1 < segments.count && segments[segmentIndex + 1].start <= date {
                segmentIndex += 1
            }
            let prediction = segments[segmentIndex].prediction
            let snapshot = makeSnapshot(
                baby: baby,
                showBabyName: showBabyName,
                showsNapPrediction: showsNapPrediction,
                prediction: prediction,
                at: date,
                zone: zone
            )
            return SleepWidgetTimelineEntry(date: date, content: .ready(snapshot))
        }
    }

    static func buildPredictionSegments(
        baby: SleepWidgetBabyInput,
        now: Date,
        horizonEnd: Date,
        zone: TimeZone
    ) -> [(start: Date, prediction: SleepPrediction?)] {
        var segments: [(start: Date, prediction: SleepPrediction?)] = []
        var cursor = now
        var count = 0
        while count < maxRecomputations && cursor <= horizonEnd {
            let prediction = SleepPredictionEngine.predict(
                birthDate: baby.birthDate,
                dueDate: baby.dueDate,
                sleeps: baby.sleeps,
                now: cursor,
                zone: zone,
                overrides: baby.overrides,
                nightWindow: baby.nightWindow
            )
            segments.append((start: cursor, prediction: prediction))
            count += 1

            let minNext = cursor.addingTimeInterval(0.5)
            var candidates: [Date] = []
            if let recompute = prediction.recomputeAt?.addingTimeInterval(1), recompute > minNext {
                candidates.append(recompute)
            }
            if prediction.state == .asleep || prediction.state == .nightSleep, let wake = prediction.expectedWake {
                if wake.windowStart > minNext {
                    candidates.append(wake.windowStart)
                }
                let wakePast = wake.windowEnd.addingTimeInterval(1)
                if wakePast > minNext {
                    candidates.append(wakePast)
                }
            }
            guard let next = candidates.min(), next <= horizonEnd else { break }
            cursor = next
        }
        return segments
    }

    private static func makeSnapshot(
        baby: SleepWidgetBabyInput,
        showBabyName: Bool,
        showsNapPrediction: Bool,
        prediction: SleepPrediction?,
        at date: Date,
        zone: TimeZone
    ) -> SleepWidgetSnapshot {
        let activeInterval = baby.sleeps
            .filter { $0.end == nil && $0.start <= date }
            .max(by: { $0.start < $1.start })
        let lastCompletedEnd = baby.sleeps
            .compactMap { sleep -> Date? in
                guard let end = sleep.end, end <= date else { return nil }
                return end
            }
            .max()

        let status: SleepWidgetStatus
        let runningSince: Date?
        let awakeSince: Date?
        if let eventId = baby.activeSleepEventId, let active = activeInterval {
            let kind = NightSleepRule.effectiveKind(
                start: active.start,
                end: max(date, active.start),
                kind: active.kind,
                predicted: prediction?.state,
                window: baby.nightWindow,
                zone: zone
            )
            status = .asleep(eventId: eventId, startedAt: active.start, kind: kind)
            runningSince = active.start
            awakeSince = nil
        } else if let wake = lastCompletedEnd {
            let isNightWaking = prediction?.adjustmentReasons.contains(.nightWaking) ?? false
            status = .awake(since: wake, isNightWaking: isNightWaking)
            runningSince = nil
            awakeSince = wake
        } else {
            status = .notYet
            runningSince = nil
            awakeSince = nil
        }

        let target: SleepWidgetTarget?
        let window: PredictedTimeWindow?
        let phase: SleepWidgetPhase?
        let track: SleepTrack?
        let noSleepSince: Date?

        if showsNapPrediction, let prediction, prediction.state != .insufficientData {
            noSleepSince = prediction.noSleepSince
            if prediction.noSleepSince == nil, let resolved = activeWindow(for: prediction) {
                target = resolved.target
                window = resolved.window
                phase =
                    date < resolved.window.windowStart
                    ? .beforeWindow
                    : date <= resolved.window.windowEnd ? .windowOpen : .pastWindow
                track = SleepTrack.make(prediction, runningSince: runningSince, awakeSince: awakeSince, now: date)
            } else {
                target = nil
                window = nil
                phase = nil
                track = nil
            }
        } else {
            target = nil
            window = nil
            phase = nil
            track = nil
            noSleepSince = nil
        }

        return SleepWidgetSnapshot(
            babyId: baby.id,
            babyName: baby.name,
            showBabyName: showBabyName,
            status: status,
            showsNapPrediction: showsNapPrediction,
            target: target,
            window: window,
            phase: phase,
            track: track,
            noSleepSince: noSleepSince,
            todaySleepMinutes: todaySleepMinutes(sleeps: baby.sleeps, at: date, zone: zone),
            timeZone: zone,
            date: date
        )
    }

    static func activeWindow(for prediction: SleepPrediction) -> (
        target: SleepWidgetTarget, window: PredictedTimeWindow
    )? {
        guard prediction.state != .insufficientData, prediction.noSleepSince == nil else { return nil }
        switch prediction.state {
        case .asleep, .nightSleep:
            return prediction.expectedWake.map { (.wake, $0) }
        case .awake:
            if let nap = prediction.nextNap {
                return (
                    .nap,
                    PredictedTimeWindow(
                        windowStart: nap.windowStart, pointEstimate: nap.pointEstimate, windowEnd: nap.windowEnd)
                )
            }
            if let bed = prediction.projectedBedtime {
                return (.bedtime, bed)
            }
            return prediction.expectedWake.map { (.wake, $0) }
        case .insufficientData:
            return nil
        }
    }

    static func todaySleepMinutes(sleeps: [SleepInterval], at date: Date, zone: TimeZone) -> Int {
        let day = AppTimeZone.appDateString(at: date, in: zone)
        var totalMinutes = 0
        for sleep in sleeps {
            guard sleep.start <= date else { continue }
            let end = sleep.end ?? date
            guard end > sleep.start,
                let overlap = try? AppTimeZone.overlapWithDay(day, start: sleep.start, end: end, in: zone),
                overlap > 0
            else { continue }
            totalMinutes += Int((overlap / 60).rounded())
        }
        return totalMinutes
    }

    static func nextMidnight(after date: Date, in zone: TimeZone) -> Date? {
        let day = AppTimeZone.appDateString(at: date, in: zone)
        guard let nextDay = try? AppTimeZone.nextDateString(day),
            let (start, _) = try? AppTimeZone.dayRange(nextDay, in: zone),
            start > date
        else { return nil }
        return start
    }

    /// Prioritizes exact boundaries over periodic ticks so the `limit` cap never drops a transition.
    private static func mergeDates(boundaries: [Date], ticks: [Date], limit: Int) -> [Date] {
        var keptBoundaries: [Date] = []
        for date in boundaries.sorted() {
            if let last = keptBoundaries.last, date.timeIntervalSince(last) < 0.5 { continue }
            keptBoundaries.append(date)
        }
        if keptBoundaries.count >= limit {
            return Array(keptBoundaries.prefix(limit))
        }
        var kept = keptBoundaries
        for tick in ticks.sorted() {
            if kept.count >= limit { break }
            if kept.contains(where: { abs($0.timeIntervalSince(tick)) < 0.5 }) { continue }
            kept.append(tick)
        }
        return kept.sorted()
    }
}
