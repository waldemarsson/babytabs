import Foundation

/// Predicted times on 5-minute marks (SWF-180). The rounded time is the time: every screen, reminder and
/// widget reads it, and what "In 35 min" and "Window open" say follows from it. The engine, its
/// accuracy figure and the back-test keep the exact times (`predictExact`).
extension SleepPrediction {
    /// Each time to the nearest mark, as of `generatedAt`. The start of a window that is already open
    /// rounds down, so it stays open (the engine moves a passed start to now, so rounding it up would
    /// say "In 2 min" over and over), and the expected wake is never earlier than now.
    func onFiveMinutes() -> SleepPrediction {
        let now = generatedAt
        var out = self
        // Where a start that rounds up opens before its mark: predicting again then opens the window.
        var opens: [Date] = []
        func start(_ exact: Date) -> Date {
            let mark = FiveMinutes.nearest(exact)
            // The engine counts in hours, so an instant comes back a fraction of a second off.
            if exact.timeIntervalSince(now) < 0.001 { return FiveMinutes.down(exact.addingTimeInterval(0.001)) }
            if mark > exact { opens.append(exact) }
            return mark
        }
        func window(_ exact: PredictedTimeWindow) -> PredictedTimeWindow {
            PredictedTimeWindow(
                windowStart: start(exact.windowStart), pointEstimate: FiveMinutes.nearest(exact.pointEstimate),
                windowEnd: FiveMinutes.nearest(exact.windowEnd))
        }
        func nap(_ exact: PredictedNap) -> PredictedNap {
            PredictedNap(
                windowStart: start(exact.windowStart), pointEstimate: FiveMinutes.nearest(exact.pointEstimate),
                windowEnd: FiveMinutes.nearest(exact.windowEnd), durationMinMinutes: exact.durationMinMinutes,
                durationMedianMinutes: exact.durationMedianMinutes, durationMaxMinutes: exact.durationMaxMinutes)
        }
        out.nextNap = nextNap.map(nap)
        out.remainingNaps = remainingNaps.map(nap)
        out.projectedBedtime = projectedBedtime.map(window)
        out.expectedWake = expectedWake.map { exact in
            let rounded = window(exact)
            let point = rounded.pointEstimate < now ? FiveMinutes.up(now) : rounded.pointEstimate
            return PredictedTimeWindow(
                windowStart: rounded.windowStart, pointEstimate: point, windowEnd: max(point, rounded.windowEnd))
        }
        out.recomputeAt = (opens + [recomputeAt].compactMap { $0 }).min()
        return out
    }

    /// When Today predicts again: at `recomputeAt`, or once the expected wake has passed, since the
    /// baby sleeps on and the wake is never shown as earlier than now.
    public var refreshAt: Date? {
        [recomputeAt, expectedWake?.pointEstimate].compactMap { $0 }.min()
    }
}

extension PredictedNap {
    /// How long the nap usually is, to 5 minutes.
    public var usualMinutes: Int { max(5, Int((Double(durationMedianMinutes) / 5).rounded()) * 5) }
}

/// Clock marks 5 minutes apart. Every zone's offset is a multiple of 15 minutes, so they are the same
/// instants everywhere.
private enum FiveMinutes {
    static func nearest(_ date: Date) -> Date { round(date, .toNearestOrAwayFromZero) }
    static func down(_ date: Date) -> Date { round(date, .down) }
    static func up(_ date: Date) -> Date { round(date, .up) }

    private static func round(_ date: Date, _ rule: FloatingPointRoundingRule) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 300).rounded(rule) * 300)
    }
}
