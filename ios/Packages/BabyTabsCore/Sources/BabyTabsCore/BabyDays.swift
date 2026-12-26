import Foundation

/// One of a baby's days (SWF-187): the calendar day, 00:00–24:00 in the app's zone.
public struct BabyDay: Equatable, Sendable {
    public let date: String
    public let start: Date
    public let end: Date

    /// Throws for anything but a `YYYY-MM-DD` date.
    public init(_ date: String, zone: TimeZone = AppTimeZone.current) throws {
        let range = try AppTimeZone.dayRange(date, in: zone)
        self.date = date
        start = range.start
        end = range.end
    }

    public init(containing at: Date, zone: TimeZone = AppTimeZone.current) {
        // `appDateString` only writes dates `dayRange` reads.
        try! self.init(AppTimeZone.appDateString(at: at, in: zone), zone: zone)
    }

    /// The part of a sleep that is on this day, a running one up to `now`; nil when it has none. One that
    /// ends exactly at midnight isn't on the day that starts there.
    public func part(of sleep: SleepInterval, now: Date) -> DateInterval? {
        let reachesDay = sleep.start >= start || sleep.end.map { $0 > start } ?? (now >= start)
        guard sleep.start < end, reachesDay else { return nil }
        let from = max(sleep.start, start)
        return DateInterval(start: from, end: max(from, min(sleep.end ?? now, end)))
    }
}

/// The one place that decides how sleeps count on a baby's days: a sleep that crosses midnight is split,
/// and each day counts its own part. Night or nap is decided on the whole sleep. Feeds and diapers count,
/// whole, on the day they start.
public struct BabyDays: Sendable {
    /// Oldest first, none that starts after `now`.
    public let sleeps: [SleepInterval]
    public let now: Date
    private let predicted: SleepPredictionState?
    let window: NightWindow
    let zone: TimeZone

    /// `sleeps` must hold every sleep with time in the days asked about. `predicted` is the prediction's
    /// state while a sleep runs.
    public init(
        sleeps: [SleepInterval], now: Date, predicted: SleepPredictionState? = nil,
        window: NightWindow = .default, zone: TimeZone = AppTimeZone.current
    ) {
        self.sleeps = sleeps.filter { $0.start <= now }.sorted { $0.start < $1.start }
        self.now = now
        self.predicted = predicted
        self.window = window
        self.zone = zone
    }

    /// The day it is now.
    public var current: BabyDay { BabyDay(containing: now, zone: zone) }

    public func isNight(_ sleep: SleepInterval) -> Bool {
        NightSleepRule.kind(of: sleep, now: now, predicted: predicted, window: window, zone: zone) == .night
    }

    public func sleepTotals(_ day: BabyDay) -> SleepTotals {
        SleepTotals(sleeps, on: day, now: now, isNight: isNight)
    }
}

/// A day's sleep in figures, the same on every screen: raw lengths are summed, then each figure is
/// rounded once, and the total is what is shown for night plus naps.
public struct SleepTotals: Equatable, Sendable {
    public private(set) var nightMinutes = 0
    public private(set) var napMinutes = 0
    public private(set) var nightCount = 0
    public private(set) var napCount = 0
    public var minutes: Int { nightMinutes + napMinutes }

    /// Only the parts on `day` count, a running sleep's up to `now`.
    public init(_ sleeps: [SleepInterval], on day: BabyDay, now: Date, isNight: (SleepInterval) -> Bool) {
        var night: TimeInterval = 0
        var nap: TimeInterval = 0
        for sleep in sleeps {
            guard let part = day.part(of: sleep, now: now) else { continue }
            if isNight(sleep) {
                night += part.duration
                nightCount += 1
            } else {
                nap += part.duration
                napCount += 1
            }
        }
        nightMinutes = night.wholeMinutes
        napMinutes = nap.wholeMinutes
    }
}

extension TimeInterval {
    var wholeMinutes: Int { Int((self / 60).rounded()) }
}
