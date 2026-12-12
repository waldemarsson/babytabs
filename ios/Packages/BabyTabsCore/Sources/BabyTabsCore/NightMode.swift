import Foundation

/// Ultra-Dim Night Mode's per-iPhone settings (SWF-68): on by hand, or inside a Stockholm window.
public struct NightModeSettings: Equatable, Sendable {
    public var manual: Bool
    public var scheduled: Bool
    /// Minutes after Stockholm midnight; the window may cross midnight (22:00–06:00).
    public var fromMinute: Int
    public var toMinute: Int

    public static let defaultFrom = 22 * 60
    public static let defaultTo = 6 * 60

    public init(
        manual: Bool = false, scheduled: Bool = false, fromMinute: Int = defaultFrom, toMinute: Int = defaultTo
    ) {
        self.manual = manual
        self.scheduled = scheduled
        self.fromMinute = fromMinute
        self.toMinute = toMinute
    }

    /// Whether the dim palette shows at `now`.
    public func isActive(at now: Date, zone: TimeZone = AppTimeZone.current) -> Bool {
        if manual { return true }
        guard scheduled, fromMinute != toMinute else { return false }
        let minute = Int(SleepPredictionEngine.minuteOfDay(SleepPredictionEngine.hours(now), in: zone))
        return fromMinute < toMinute
            ? minute >= fromMinute && minute < toMinute
            : minute >= fromMinute || minute < toMinute
    }
}
