import Foundation

/// The one place that decides whether a sleep is night sleep or a nap. The prediction engine,
/// Today's totals and the sleep confirmations all ask it, so a later rule change lands everywhere.
public enum NightSleepRule {
    /// Night when the sleep overlaps 22:00–05:00 in `zone` (the app's zone). A sleep that only touches an edge
    /// (21:00–22:00, or 05:00–06:00) is a nap. A parent's `kind` overrides it (SWF-71).
    public static func isNight(
        start: Date, end: Date, kind: SleepKind? = nil, zone: TimeZone = AppTimeZone.current
    ) -> Bool {
        nightOnset(
            start: SleepPredictionEngine.hours(start), end: SleepPredictionEngine.hours(end), kind: kind, zone: zone)
            != nil
    }

    /// What the Night sleep switch shows (SWF-71): the parent's call, else for a running sleep the
    /// prediction's (`predicted`, what Today's line says), else the rule on `start`…`end`.
    public static func effectiveKind(
        start: Date, end: Date, kind: SleepKind?, predicted: SleepPredictionState? = nil,
        zone: TimeZone = AppTimeZone.current
    ) -> SleepKind {
        if let kind { return kind }
        switch predicted {
        case .nightSleep: return .night
        case .asleep: return .nap
        default: return isNight(start: start, end: end, zone: zone) ? .night : .nap
        }
    }

    /// The 22:00 (engine hours) opening the night the sleep overlaps, or nil for a nap. The engine
    /// groups a night's pieces by it. A sleep marked night outside 22:00–05:00 joins the night that
    /// opens on the evening it started in (before noon: the evening before); one marked nap never
    /// is a night piece.
    static func nightOnset(start: Double, end: Double, kind: SleepKind? = nil, zone: TimeZone) -> Double? {
        if kind == .nap { return nil }
        for offset in [-1.0, 0] {
            let ten = SleepPredictionEngine.clock(22 * 60 + offset * 1440, dayOf: start, in: zone)
            let five = SleepPredictionEngine.clock(29 * 60 + offset * 1440, dayOf: start, in: zone)
            if start < five && end > ten { return ten }
        }
        guard kind == .night else { return nil }
        let evening = SleepPredictionEngine.minuteOfDay(start, in: zone) < 720 ? -1440.0 : 0
        return SleepPredictionEngine.clock(22 * 60 + evening, dayOf: start, in: zone)
    }
}
