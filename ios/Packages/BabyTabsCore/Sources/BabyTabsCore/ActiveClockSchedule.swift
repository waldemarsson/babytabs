import Foundation

/// When the foreground screens re-read the clock (SWF-113): only when a label can change, instead
/// of every second. Each instant is a little past its boundary, so a sleep that wakes a few
/// milliseconds early still lands after it and the loop never spins.
public enum ActiveClockSchedule {
    static let margin: TimeInterval = 0.05

    /// Today's next tick: the next wall-clock minute, or just past `recomputeAt` when that comes
    /// first. A `recomputeAt` already passed was handled and is ignored.
    public static func nextTodayTick(after now: Date, recomputeAt: Date?) -> Date {
        let minute = Date(
            timeIntervalSinceReferenceDate: ((now.timeIntervalSinceReferenceDate / 60).rounded(.down) + 1) * 60
                + margin)
        guard let recomputeAt, recomputeAt >= now else { return minute }
        return min(minute, recomputeAt.addingTimeInterval(1))
    }

    /// The next instant an elapsed time since `anchor`, rounded to the minute, changes:
    /// `anchor + 30 s + k min`.
    public static func nextMinuteFlip(after now: Date, anchor: Date) -> Date {
        let flips = max(0, ((now.timeIntervalSince(anchor) - 30) / 60).rounded(.down) + 1)
        return anchor.addingTimeInterval(30 + flips * 60 + margin)
    }
}
