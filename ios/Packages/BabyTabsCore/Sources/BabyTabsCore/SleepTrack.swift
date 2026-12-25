import Foundation

/// What the Sleep card's track runs toward (SWF-78).
public enum SleepTrackTarget: Sendable, Equatable {
    case wake, nap, bedtime
}

/// A pressable section of the track: the stretch so far, the wait before the window, the window.
public enum SleepTrackSection: Sendable, Equatable, CaseIterable {
    case done, wait, window
}

public enum SleepTrackPhase: Sendable, Equatable {
    case beforeWindow, windowOpen, pastWindow
}

/// The Sleep card's timeline (SWF-78): the current stretch from its start to the end of the
/// predicted window. Positions are fractions of that span, clamped to 0…1.
public struct SleepTrack: Sendable, Equatable {
    public let start: Date
    public let now: Date
    public let windowStart: Date
    public let windowEnd: Date
    /// The prediction's single best time inside the window.
    public let point: Date
    public let target: SleepTrackTarget
    /// A sleep runs: the passed section reads "Slept", not "Awake".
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

    /// The Sleep card's bar. It starts where the card says the stretch does ("since 00:50"), not where the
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

    /// Where `date` falls between the start and the window's end; a span that isn't positive is full.
    public func fraction(_ date: Date) -> Double {
        let span = windowEnd.timeIntervalSince(start)
        guard span > 0 else { return 1 }
        return min(1, max(0, date.timeIntervalSince(start) / span))
    }

    public var nowFraction: Double { fraction(now) }
    public var windowStartFraction: Double { fraction(windowStart) }

    public var phase: SleepTrackPhase {
        now < windowStart ? .beforeWindow : now <= windowEnd ? .windowOpen : .pastWindow
    }

    public var activeSections: [SleepTrackSection] {
        SleepTrackSection.allCases.filter { section in
            switch section {
            case .done: true
            case .wait: now < windowStart
            case .window: windowEnd > windowStart
            }
        }
    }

    /// The span a pressed section outlines; the window keeps its whole range once open or passed.
    public func outline(_ section: SleepTrackSection) -> ClosedRange<Double> {
        switch section {
        case .done: 0...nowFraction
        case .wait: nowFraction...max(nowFraction, windowStartFraction)
        case .window: windowStartFraction...1
        }
    }

    /// Where a pressed section's 18 pt outline sits on a track `width` points wide: at least 12 pt
    /// plus a 3 pt halo each side, kept inside the track's halo `-3...width + 3` so a narrow window
    /// at the right edge doesn't poke past the capsule. `nil` before the track has a width.
    public func outlineFrame(_ section: SleepTrackSection, width: Double) -> (x: Double, width: Double)? {
        guard width > 0 else { return nil }
        let span = outline(section)
        let from = width * span.lowerBound
        let outlineWidth = min(max(12, width * span.upperBound - from) + 6, width + 6)
        return (min(max(from - 3, -3), width - outlineWidth + 3), outlineWidth)
    }

    /// The section under a finger at `x` on a track `width` points wide. Each active section gets at
    /// least `minimumBand` points (less when the track can't fit them all), taken from the wider
    /// ones, so a few minutes of a long night stays pressable.
    public func section(atX x: Double, width: Double, minimumBand: Double = 36) -> SleepTrackSection? {
        let sections = activeSections
        guard width > 0 else { return sections.first }
        // Hit-test edges: inside or past the window, the passed part ends where the window begins.
        let bounds: [Double] = sections.map { section in
            switch section {
            case .done: phase == .pastWindow ? windowStartFraction : nowFraction
            case .wait: windowStartFraction
            case .window: 1
            }
        }
        var widths = zip(bounds, [0] + bounds.dropLast()).map { max(0, $0 - $1) * width }
        let band = min(minimumBand, width / Double(sections.count))
        let deficit = widths.reduce(0) { $0 + max(0, band - $1) }
        let excess = widths.reduce(0) { $0 + max(0, $1 - band) }
        if deficit > 0, excess > 0 {
            widths = widths.map { $0 < band ? band : band + ($0 - band) * (1 - deficit / excess) }
        }
        var edge = 0.0
        for (section, w) in zip(sections, widths) {
            edge += w
            if x < edge { return section }
        }
        return sections.last
    }
}
