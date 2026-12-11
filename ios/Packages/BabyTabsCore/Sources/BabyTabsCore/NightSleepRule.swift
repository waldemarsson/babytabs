import Foundation

/// The one place that decides whether a sleep is night sleep or a nap. The prediction engine,
/// Today's totals and the sleep confirmations all ask it, so a later rule change lands everywhere.
public enum NightSleepRule {
    /// Night when the sleep overlaps 22:00–05:00 Stockholm. A sleep that only touches an edge
    /// (21:00–22:00, or 05:00–06:00) is a nap.
    public static func isNight(start: Date, end: Date) -> Bool {
        nightOnset(start: SleepPredictionEngine.hours(start), end: SleepPredictionEngine.hours(end)) != nil
    }

    /// The 22:00 (engine hours) opening the night the sleep overlaps, or nil for a nap. The engine
    /// groups a night's pieces by it.
    static func nightOnset(start: Double, end: Double) -> Double? {
        for offset in [-1.0, 0] {
            let ten = SleepPredictionEngine.clock(22 * 60 + offset * 1440, dayOf: start)
            let five = SleepPredictionEngine.clock(29 * 60 + offset * 1440, dayOf: start)
            if start < five && end > ten { return ten }
        }
        return nil
    }
}
