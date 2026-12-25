import Foundation

/// One of a baby's days (SWF-173): from bedtime to the next bedtime, so a night is never split. It has
/// the date of the morning it contains: 20 Nov starts at bedtime on the evening of 19 Nov.
public struct BabyDay: Equatable, Sendable {
    public let date: String
    /// Bedtime, or the start of the night window when no night sleep was logged (`hasBedtime`).
    public let start: Date
    /// Where the next day starts; nil while that is still open.
    public let end: Date?
    public let hasBedtime: Bool
    /// The current day while its night goes on: a night sleep runs, or the baby is awake after one
    /// and the night window hasn't ended.
    public let isTonight: Bool

    public init(date: String, start: Date, end: Date? = nil, hasBedtime: Bool = true, isTonight: Bool = false) {
        self.date = date
        self.start = start
        self.end = end
        self.hasBedtime = hasBedtime
        self.isTonight = isTonight
    }

    /// Whether something that starts at `at` belongs to this day.
    public func contains(_ at: Date) -> Bool { start <= at && at < end ?? .distantFuture }
}

/// The one place that decides which day an event belongs to and which day it is now (SWF-173). Today,
/// the Sleep plan, Trends, the widgets and the Live Activity all ask it. An event belongs, whole, to
/// the day its start falls in.
public struct BabyDays: Sendable {
    /// Oldest first, none that starts after `now`.
    public let sleeps: [SleepInterval]
    public let now: Date
    private let predicted: SleepPredictionState?
    private let waitsForBedtime: Bool
    private let window: NightWindow
    let zone: TimeZone
    /// The first night sleep's start, by the evening its night opens on.
    private let bedtimes: [Int: Date]

    /// How far before now, or before the running sleep, `current` needs the sleeps.
    public static let currentDayLookback: TimeInterval = 3 * 24 * 3600

    /// `sleeps` must reach back to the evening before the first day asked about, and for `current`
    /// `currentDayLookback`. `predicted` is the prediction's state while a
    /// sleep runs. `waitsForBedtime` is false with Sleep tracking off: the day then changes when the
    /// night window opens.
    public init(
        sleeps: [SleepInterval], now: Date, predicted: SleepPredictionState? = nil, waitsForBedtime: Bool = true,
        window: NightWindow = .default, zone: TimeZone = AppTimeZone.current
    ) {
        self.sleeps = sleeps.filter { $0.start <= now }.sorted { $0.start < $1.start }
        self.now = now
        self.predicted = predicted
        self.waitsForBedtime = waitsForBedtime
        self.window = window
        self.zone = zone
        var bedtimes: [Int: Date] = [:]
        for sleep in self.sleeps
        where NightSleepRule.kind(of: sleep, now: now, predicted: predicted, window: window, zone: zone) == .night {
            guard
                let onset = NightSleepRule.nightOnset(
                    start: SleepPredictionEngine.hours(sleep.start),
                    end: SleepPredictionEngine.hours(sleep.end ?? now), kind: .night, window: window,
                    zone: zone)
            else { continue }
            let evening = Self.dayNumber(SleepPredictionEngine.date(onset), zone)
            // Oldest first, so the first piece found is bedtime.
            if bedtimes[evening] == nil { bedtimes[evening] = sleep.start }
        }
        self.bedtimes = bedtimes
    }

    /// The sleep running now: the latest one, when it has no end.
    public var running: SleepInterval? { sleeps.last.flatMap { $0.end == nil ? $0 : nil } }

    /// The day it is now. While a sleep runs, the one that sleep belongs to.
    public var current: BabyDay { day(number: number(of: running?.start ?? now), isCurrent: true) }

    /// The last day a chart shows: during the evening the current day already has tomorrow's date.
    public var lastChartDate: String { min(current.date, AppTimeZone.appDateString(at: now, in: zone)) }

    /// The date of the day `at` belongs to.
    public func date(of at: Date) -> String { Self.dateString(number(of: at)) }

    /// A past day by its date; `current` is the one going on.
    public func day(_ date: String) -> BabyDay? {
        AppTimeZone.utcMidnight(date).map {
            day(number: Int($0.timeIntervalSinceReferenceDate / 86400), isCurrent: false)
        }
    }

    public func isNight(_ sleep: SleepInterval) -> Bool {
        NightSleepRule.kind(of: sleep, now: now, predicted: predicted, window: window, zone: zone) == .night
    }

    public func sleepTotals(_ day: BabyDay) -> SleepTotals {
        SleepTotals(sleeps.filter { day.contains($0.start) }, now: now, isNight: isNight)
    }

    // MARK: Days as numbers

    // Days since 1 Jan 2001. The day numbered n starts on the evening of n - 1.

    private func day(number: Int, isCurrent: Bool) -> BabyDay {
        let evening = number - 1
        let hasBedtime = bedtimes[evening] != nil
        let isTonight =
            isCurrent
            && (running.map(isNight) ?? (hasBedtime && now < windowEdge(evening, end: true)))
        return BabyDay(
            date: Self.dateString(number), start: start(evening) ?? windowEdge(evening, end: false),
            end: start(evening + 1), hasBedtime: hasBedtime, isTonight: isTonight)
    }

    private func number(of at: Date) -> Int {
        let today = Self.dayNumber(at, zone)
        if let next = start(today), next <= at { return today + 1 }
        // Bedtime can be after midnight.
        if let this = start(today - 1), this <= at { return today }
        return today - 1
    }

    /// Where the day after `evening` starts; nil while the baby hasn't gone to bed and still may.
    private func start(_ evening: Int) -> Date? {
        guard let start = ownStart(evening) else { return nil }
        // Overlapping sleeps from two iPhones never put a day before the one it follows.
        return max(start, ownStart(evening - 1) ?? start)
    }

    private func ownStart(_ evening: Int) -> Date? {
        if let bedtime = bedtimes[evening] { return bedtime }
        if waitsForBedtime, now < windowEdge(evening, end: true) { return nil }
        return windowEdge(evening, end: false)
    }

    /// The night window that opens on `evening`: its start, or its end the next morning.
    private func windowEdge(_ evening: Int, end: Bool) -> Date {
        let noon = Double(evening) * 24 + 12 - Double(zone.secondsFromGMT(for: now)) / 3600
        let edge = SleepPredictionEngine.clock(
            Double(end ? window.endMinute + 1440 : window.startMinute), dayOf: noon, in: zone)
        // Hours don't hold every second exactly, and an event right on the edge must land after it.
        return Date(timeIntervalSinceReferenceDate: (edge * 3600).rounded())
    }

    private static func dayNumber(_ at: Date, _ zone: TimeZone) -> Int {
        let local = at.timeIntervalSinceReferenceDate + Double(zone.secondsFromGMT(for: at))
        return Int((local / 86400).rounded(.down))
    }

    private static func dateString(_ number: Int) -> String {
        AppTimeZone.appDateString(at: Date(timeIntervalSinceReferenceDate: Double(number) * 86400), in: .gmt)
    }
}

/// A day's sleep in figures, the same on every screen: raw lengths are summed, then each figure is
/// rounded once, and the total is what is shown for night plus naps.
public struct SleepTotals: Equatable, Sendable {
    public private(set) var nightMinutes = 0
    public private(set) var napMinutes = 0
    public private(set) var nightCount = 0
    public private(set) var napCount = 0
    public private(set) var longestStretchMinutes = 0
    public var minutes: Int { nightMinutes + napMinutes }

    /// A running sleep counts up to `now`.
    public init(_ sleeps: [SleepInterval], now: Date, isNight: (SleepInterval) -> Bool) {
        var night: TimeInterval = 0
        var nap: TimeInterval = 0
        var longest: TimeInterval = 0
        for sleep in sleeps {
            let length = max(0, (sleep.end ?? now).timeIntervalSince(sleep.start))
            if isNight(sleep) {
                night += length
                nightCount += 1
                longest = max(longest, length)
            } else {
                nap += length
                napCount += 1
            }
        }
        nightMinutes = Self.minutes(night)
        napMinutes = Self.minutes(nap)
        longestStretchMinutes = Self.minutes(longest)
    }

    private static func minutes(_ seconds: TimeInterval) -> Int { Int((seconds / 60).rounded()) }
}
