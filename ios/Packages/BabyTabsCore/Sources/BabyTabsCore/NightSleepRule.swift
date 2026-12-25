import Foundation

/// A baby's night: wall-clock minutes after midnight in the app's zone, from an evening start to a
/// morning end (SWF-114). Shared across caregivers through CloudKit. Every valid window crosses
/// midnight and keeps clear of noon, the split the engine and charts use between morning and evening.
public struct NightWindow: Equatable, Hashable, Sendable {
    public let startMinute: Int
    public let endMinute: Int

    /// 22:00–06:00: what a baby nobody has edited uses.
    public static let `default` = NightWindow(checked: 22 * 60, 6 * 60)
    public static let startRange = (17 * 60)...(23 * 60 + 45)
    public static let endRange = (3 * 60)...(11 * 60)
    public static let durationRange = (4 * 60)...(16 * 60)
    public static let step = 15

    /// `nil` when either edge or the length is out of bounds.
    public init?(startMinute: Int, endMinute: Int) {
        guard Self.startRange.contains(startMinute), Self.endRange.contains(endMinute),
            Self.durationRange.contains(endMinute + 1440 - startMinute)
        else { return nil }
        self.init(checked: startMinute, endMinute)
    }

    private init(checked start: Int, _ end: Int) {
        startMinute = start
        endMinute = end
    }

    /// A stored pair: `nil`, partial or invalid falls back to `.default`, so an old or corrupt
    /// record still shows its baby.
    public static func resolve(startMinute: Int?, endMinute: Int?) -> NightWindow {
        guard let startMinute, let endMinute else { return .default }
        return NightWindow(startMinute: startMinute, endMinute: endMinute) ?? .default
    }

    /// The 15-minute starts the Settings picker offers with this end, so the length stays 4–16 h.
    public func startOptions() -> [Int] {
        Self.startRange.filter { $0 % Self.step == 0 && NightWindow(startMinute: $0, endMinute: endMinute) != nil }
    }

    /// The 15-minute ends the Settings picker offers with this start.
    public func endOptions() -> [Int] {
        Self.endRange.filter { $0 % Self.step == 0 && NightWindow(startMinute: startMinute, endMinute: $0) != nil }
    }

    /// Whether a minute of the day (0..<1440) falls inside the window.
    public func contains(minute: Double) -> Bool {
        minute >= Double(startMinute) || minute < Double(endMinute)
    }

    /// The next time the window opens and the next time it ends, after `now`.
    func nextEdges(after now: Date, in zone: TimeZone) -> [Date] {
        let hours = SleepPredictionEngine.hours(now)
        return [startMinute, endMinute].compactMap { minute in
            [0.0, 1440].map {
                SleepPredictionEngine.date(
                    SleepPredictionEngine.clock(Double(minute) + $0, dayOf: hours, in: zone))
            }
            .first { $0 > now }
        }
    }
}

/// The one place that decides whether a sleep is night sleep or a nap. The prediction engine,
/// Today's totals and the sleep confirmations all ask it, so a later rule change lands everywhere.
public enum NightSleepRule {
    /// Night when the sleep overlaps the baby's `window` in `zone` (the app's zone). A sleep that only
    /// touches an edge (21:00–22:00, or 06:00–07:00 under the default) is a nap. A parent's `kind`
    /// overrides it (SWF-71).
    public static func isNight(
        start: Date, end: Date, kind: SleepKind? = nil, window: NightWindow = .default,
        zone: TimeZone = AppTimeZone.current
    ) -> Bool {
        nightOnset(
            start: SleepPredictionEngine.hours(start), end: SleepPredictionEngine.hours(end), kind: kind,
            window: window, zone: zone) != nil
    }

    /// What the Night sleep switch shows (SWF-71): the parent's call, else for a running sleep the
    /// prediction's (`predicted`, what Today's line says), else the rule on `start`…`end`.
    public static func effectiveKind(
        start: Date, end: Date, kind: SleepKind?, predicted: SleepPredictionState? = nil,
        window: NightWindow = .default, zone: TimeZone = AppTimeZone.current
    ) -> SleepKind {
        if let kind { return kind }
        switch predicted {
        case .nightSleep: return .night
        case .asleep: return .nap
        default: return isNight(start: start, end: end, window: window, zone: zone) ? .night : .nap
        }
    }

    /// `effectiveKind` for a logged sleep as of `now`; `predicted` applies only while it runs.
    public static func kind(
        of sleep: SleepInterval, now: Date, predicted: SleepPredictionState?, window: NightWindow = .default,
        zone: TimeZone = AppTimeZone.current
    ) -> SleepKind {
        effectiveKind(
            start: sleep.start, end: sleep.end ?? max(now, sleep.start), kind: sleep.kind,
            predicted: sleep.end == nil ? predicted : nil, window: window, zone: zone)
    }

    /// The window's start (engine hours) opening the night the sleep overlaps, or nil for a nap. The
    /// engine groups a night's pieces by it. A sleep marked night outside the window joins the night
    /// that opens on the evening it started in (before noon: the evening before); one marked nap
    /// never is a night piece.
    static func nightOnset(
        start: Double, end: Double, kind: SleepKind? = nil, window: NightWindow = .default, zone: TimeZone
    ) -> Double? {
        if kind == .nap { return nil }
        let from = Double(window.startMinute)
        for offset in [-1.0, 0] {
            let open = SleepPredictionEngine.clock(from + offset * 1440, dayOf: start, in: zone)
            let close = SleepPredictionEngine.clock(
                Double(window.endMinute) + 1440 + offset * 1440, dayOf: start, in: zone)
            if start < close && end > open { return open }
        }
        guard kind == .night else { return nil }
        let evening = SleepPredictionEngine.minuteOfDay(start, in: zone) < 720 ? -1440.0 : 0
        return SleepPredictionEngine.clock(from + evening, dayOf: start, in: zone)
    }
}
