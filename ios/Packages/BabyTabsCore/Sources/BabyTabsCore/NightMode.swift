import Foundation

/// Ultra-Dim Night Mode's per-iPhone settings (SWF-68): on by hand, or on a schedule that follows
/// the selected baby's night window unless this phone set its own times (SWF-114).
public struct NightModeSettings: Equatable, Sendable {
    public var manual: Bool
    public var scheduled: Bool
    /// This phone's own From/To instead of the baby's night window.
    public var usesCustomSchedule: Bool
    /// Minutes after Stockholm midnight; the window may cross midnight (22:00–06:00).
    public var fromMinute: Int
    public var toMinute: Int

    public static let defaultFrom = 22 * 60
    public static let defaultTo = 6 * 60

    public init(
        manual: Bool = false, scheduled: Bool = false, usesCustomSchedule: Bool = false, fromMinute: Int = defaultFrom,
        toMinute: Int = defaultTo
    ) {
        self.manual = manual
        self.scheduled = scheduled
        self.usesCustomSchedule = usesCustomSchedule
        self.fromMinute = fromMinute
        self.toMinute = toMinute
    }

    /// The one choice Settings shows (SWF-183).
    public enum Mode: CaseIterable, Sendable {
        case off, always, atNight
    }

    /// Read from the two switches older versions saved, so nothing is migrated and going back works.
    /// `manual` wins when both are on, as in `isActive`.
    public var mode: Mode {
        get { manual ? .always : scheduled ? .atNight : .off }
        set {
            manual = newValue == .always
            scheduled = newValue == .atNight
        }
    }

    /// Whether times saved before SWF-114 (or `nil`: none saved) were a schedule someone chose. The
    /// old code saved 22:00–06:00 on any toggle, so only other times count as custom.
    public static func savedTimesAreCustom(fromMinute: Int?, toMinute: Int?) -> Bool {
        guard let fromMinute, let toMinute else { return false }
        return (fromMinute, toMinute) != (defaultFrom, defaultTo)
    }

    /// The scheduled window in effect: this phone's times, or the baby's night.
    public func schedule(following window: NightWindow) -> (fromMinute: Int, toMinute: Int) {
        usesCustomSchedule ? (fromMinute, toMinute) : (window.startMinute, window.endMinute)
    }

    /// Whether the dim palette shows at `now`; `window` is the selected baby's night.
    public func isActive(at now: Date, window: NightWindow = .default, zone: TimeZone = AppTimeZone.current) -> Bool {
        if manual { return true }
        let (fromMinute, toMinute) = schedule(following: window)
        guard scheduled, fromMinute != toMinute else { return false }
        let minute = Int(SleepPredictionEngine.minuteOfDay(SleepPredictionEngine.hours(now), in: zone))
        return fromMinute < toMinute
            ? minute >= fromMinute && minute < toMinute
            : minute >= fromMinute || minute < toMinute
    }
}
