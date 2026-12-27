import Foundation

/// What the current stretch runs toward (SWF-78).
public enum SleepTrackTarget: Sendable, Equatable {
    case wake, nap, bedtime
}

public enum SleepTrackPhase: Sendable, Equatable {
    case beforeWindow, windowOpen, pastWindow
}

/// The Sleep card's timeline (SWF-78): the current stretch from its start to the end of the
/// predicted window.
public struct SleepTrack: Sendable, Equatable {
    public let start: Date
    public let now: Date
    public let windowStart: Date
    public let windowEnd: Date
    /// The prediction's single best time inside the window.
    public let point: Date
    public let target: SleepTrackTarget
    /// A sleep runs, day or night.
    public let asleep: Bool

    public init(
        start: Date, now: Date, windowStart: Date, windowEnd: Date, point: Date? = nil, target: SleepTrackTarget,
        asleep: Bool
    ) {
        self.start = start
        self.now = now
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.point = point ?? windowStart
        self.target = target
        self.asleep = asleep
    }

    /// `nil` (no track) without a usable prediction: none, insufficient data, `noSleepSince`, or
    /// no window to aim at. The engine's `stretchStart` wins so the track matches its prediction.
    public static func make(_ prediction: SleepPrediction?, runningSince: Date?, awakeSince: Date?, now: Date)
        -> SleepTrack?
    {
        guard let prediction, prediction.state != .insufficientData, prediction.noSleepSince == nil,
            let start = prediction.stretchStart ?? runningSince ?? awakeSince
        else { return nil }
        let target: (SleepTrackTarget, PredictedTimeWindow)?
        switch prediction.state {
        case .asleep, .nightSleep:
            target = prediction.expectedWake.map { (.wake, $0) }
        case .awake:
            if let nap = prediction.nextNap {
                target = (
                    .nap,
                    PredictedTimeWindow(
                        windowStart: nap.windowStart, pointEstimate: nap.pointEstimate, windowEnd: nap.windowEnd)
                )
            } else if let bed = prediction.projectedBedtime {
                target = (.bedtime, bed)
            } else {
                target = prediction.expectedWake.map { (.wake, $0) }
            }
        case .insufficientData:
            target = nil
        }
        guard let (kind, window) = target else { return nil }
        return SleepTrack(
            start: start, now: now, windowStart: window.windowStart, windowEnd: window.windowEnd,
            point: window.pointEstimate, target: kind, asleep: prediction.state != .awake)
    }

    /// The Sleep card's track. It starts where the card says the stretch does ("since 00:50"), not where the
    /// engine joined a short waking to it, and a nap or bedtime more than the prediction's grace past its
    /// window is gone at once, without waiting for the next prediction.
    public static func forCard(_ prediction: SleepPrediction?, runningSince: Date?, awakeSince: Date?, now: Date)
        -> SleepTrack?
    {
        guard let track = make(prediction, runningSince: runningSince, awakeSince: awakeSince, now: now) else {
            return nil
        }
        if track.target != .wake,
            now > track.windowEnd.addingTimeInterval(SleepPredictionEngine.pastWindowGrace)
        {
            return nil
        }
        return SleepTrack(
            start: runningSince ?? awakeSince ?? track.start, now: now, windowStart: track.windowStart,
            windowEnd: track.windowEnd, point: track.point, target: track.target, asleep: track.asleep)
    }

    /// Where `now` falls between the start and the window's end; a span that isn't positive is full.
    public var nowFraction: Double {
        let span = windowEnd.timeIntervalSince(start)
        guard span > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(start) / span))
    }

    public var phase: SleepTrackPhase {
        now < windowStart ? .beforeWindow : now <= windowEnd ? .windowOpen : .pastWindow
    }
}
