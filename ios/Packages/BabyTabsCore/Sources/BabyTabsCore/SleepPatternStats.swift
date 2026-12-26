import Foundation

/// Trends' Sleep page: the pattern's rows and each day's night/nap minutes, a trailing 7-day average,
/// the range's averages, how its nights compare with those before, and the age-typical 24h range.
public struct SleepPatternStats: Equatable, Sendable {
    /// One sleep's part of a day, in wall-clock hours since that day's midnight.
    public struct Block: Equatable, Sendable {
        public let startHour: Double
        public let endHour: Double
        public let isNight: Bool

        public init(startHour: Double, endHour: Double, isNight: Bool) {
            self.startHour = startHour
            self.endHour = endHour
            self.isNight = isNight
        }
    }

    public struct Day: Equatable, Sendable, Identifiable {
        public let date: String
        public var blocks: [Block] = []
        public var nightMinutes = 0
        public var napMinutes = 0
        public var napCount = 0
        public var sleepCount = 0
        public var averageMinutes: Double?
        public var id: String { date }
        public var totalMinutes: Int { nightMinutes + napMinutes }
        public var isLogged: Bool { totalMinutes > 0 }

        public init(
            date: String, blocks: [Block] = [], nightMinutes: Int = 0, napMinutes: Int = 0, napCount: Int = 0,
            sleepCount: Int = 0, averageMinutes: Double? = nil
        ) {
            self.date = date
            self.blocks = blocks
            self.nightMinutes = nightMinutes
            self.napMinutes = napMinutes
            self.napCount = napCount
            self.sleepCount = sleepCount
            self.averageMinutes = averageMinutes
        }
    }

    /// The range's whole nights: each is all its pieces, also those before midnight, on the morning it ends.
    /// It counts once it is over and that date has passed. A day without a night is left out: it was
    /// forgotten, not short.
    public struct NightSummary: Equatable, Sendable {
        public let count: Int
        public let averageMinutes: Int
        /// Against the same number of days before the range; `nil` with too few nights in either.
        public let change: PeriodChange?
        public let wakingsPerNight: Double
        public let longestStretchMinutes: Int
        /// Minutes after Stockholm midnight.
        public let medianBedtimeMinute: Int
        public let medianWakeMinute: Int
    }

    /// Night plus naps is the total, as shown; the night's share is of that total.
    public struct Summary: Equatable, Sendable {
        /// Over every logged finished day.
        public let averageNapMinutes: Int
        /// `nil` when no finished day has a night.
        public let nights: NightSummary?

        public var averageTotalMinutes: Int? { nights.map { $0.averageMinutes + averageNapMinutes } }
        public var nightSharePercent: Int? {
            nights.map {
                Int((Double($0.averageMinutes) / Double($0.averageMinutes + averageNapMinutes) * 100).rounded())
            }
        }
    }

    public struct TypicalRange: Equatable, Sendable {
        public let low: Int
        public let high: Int

        public init(low: Int, high: Int) {
            self.low = low
            self.high = high
        }
    }

    public private(set) var days: [Day] = []
    /// The hours every pattern row shows, on the scale of `Block`.
    public static let axis = 0.0...24.0
    public private(set) var summary: Summary?
    public let typical: TypicalRange

    /// Whether any night sleep is logged in the range, today's included.
    public var hasNights: Bool { days.contains { $0.nightMinutes > 0 } }

    /// The last `dayCount` calendar days, today last. `rule` should cover twice as many and the day before
    /// them, for the comparison and its first night. A running sleep counts up to now.
    public init(rule: BabyDays, days dayCount: Int, ageDays: Int) {
        typical = Self.typicalRange(ageDays: ageDays)
        let today = rule.current.date
        let averageWindow = 7
        let calendarDays = (0..<dayCount * 2).compactMap {
            try? BabyDay(AppTimeZone.addDays($0 - (dayCount * 2 - 1), to: today), zone: rule.zone)
        }
        var all = calendarDays.map { Day(date: $0.date) }
        let index = Dictionary(uniqueKeysWithValues: calendarDays.enumerated().map { ($1.date, $0) })
        var sleepsByDay = [[SleepInterval]](repeating: [], count: all.count)

        for sleep in rule.sleeps where sleep.end.map({ $0 > sleep.start }) ?? true {
            let isNight = rule.isNight(sleep)
            // A sleep from before the range can still reach into it.
            var i = index[AppTimeZone.appDateString(at: sleep.start, in: rule.zone)] ?? 0
            while i < all.count, let part = calendarDays[i].part(of: sleep, now: rule.now) {
                sleepsByDay[i].append(sleep)
                let startHour = Self.hour(part.start, since: all[i].date, rule.zone)
                // Wall-clock positions: when the clocks go back a sleep can end "before" it starts.
                let endHour = max(startHour, Self.hour(part.end, since: all[i].date, rule.zone))
                all[i].blocks.append(Block(startHour: startHour, endHour: endHour, isNight: isNight))
                i += 1
            }
        }
        for i in all.indices {
            let totals = SleepTotals(sleepsByDay[i], on: calendarDays[i], now: rule.now, isNight: rule.isNight)
            all[i].nightMinutes = totals.nightMinutes
            all[i].napMinutes = totals.napMinutes
            all[i].napCount = totals.napCount
            all[i].sleepCount = totals.nightCount + totals.napCount
        }
        // Today is partial and unlogged days are gaps, not zeros.
        let full = all.map { $0.date < today && $0.isLogged }
        let range = all.indices.suffix(dayCount)
        for i in range {
            let window = (max(0, i - averageWindow + 1)...i).filter { full[$0] }
            if !window.isEmpty {
                all[i].averageMinutes = Double(window.reduce(0) { $0 + all[$1].totalMinutes }) / Double(window.count)
            }
        }
        days = Array(all[range])

        let counted = days.filter { $0.date < today && $0.isLogged }
        let finished = Self.nights(rule).filter { $0.date < today && index[$0.date] != nil }
        let firstDate = all[range.lowerBound].date
        let nights = finished.filter { $0.date >= firstDate }
        guard !counted.isEmpty || !nights.isEmpty else { return }
        let nightMinutes = nights.map(\.minutes)
        summary = Summary(
            averageNapMinutes: counted.map(\.napMinutes).mean,
            nights: nights.isEmpty
                ? nil
                : NightSummary(
                    count: nights.count,
                    averageMinutes: nightMinutes.mean,
                    change: PeriodChange(
                        minutes: nightMinutes, before: finished.filter { $0.date < firstDate }.map(\.minutes),
                        days: dayCount),
                    wakingsPerNight: Double(nights.reduce(0) { $0 + $1.pieces - 1 }) / Double(nights.count),
                    longestStretchMinutes: nights.map(\.longestMinutes).mean,
                    medianBedtimeMinute: nights.map(\.bedtimeMinute).median % 1440,
                    medianWakeMinute: nights.map(\.wakeMinute).median % 1440))
    }

    /// A whole night that is over.
    private struct Night {
        /// The morning it ends.
        let date: String
        let pieces: Int
        let minutes: Int
        let longestMinutes: Int
        /// Minutes since the midnight that starts its evening, so 00:15 sorts after 23:30.
        let bedtimeMinute: Int
        let wakeMinute: Int
    }

    /// The night pieces by the evening their night opens on. A night with a piece still running, or ending
    /// after now, isn't over.
    private static func nights(_ rule: BabyDays) -> [Night] {
        var byEvening: [String: [DateInterval]] = [:]
        var goingOn: Set<String> = []
        for sleep in rule.sleeps where rule.isNight(sleep) {
            let end = sleep.end ?? rule.now
            guard
                let onset = NightSleepRule.nightOnset(
                    start: SleepPredictionEngine.hours(sleep.start), end: SleepPredictionEngine.hours(end),
                    kind: .night, window: rule.window, zone: rule.zone)
            else { continue }
            let evening = AppTimeZone.appDateString(at: SleepPredictionEngine.date(onset), in: rule.zone)
            if sleep.end == nil || end > rule.now { goingOn.insert(evening) }
            // Oldest first, so the first piece is bedtime.
            if end > sleep.start { byEvening[evening, default: []].append(DateInterval(start: sleep.start, end: end)) }
        }
        return byEvening.compactMap { evening, pieces in
            guard !goingOn.contains(evening), let morning = try? AppTimeZone.nextDateString(evening) else { return nil }
            let wake = pieces.map(\.end).max()!
            let lengths = pieces.map(\.duration)
            return Night(
                // The rest of a night that ends before midnight wasn't logged; it is still the morning's.
                date: max(morning, AppTimeZone.appDateString(at: wake, in: rule.zone)), pieces: pieces.count,
                minutes: lengths.reduce(0, +).wholeMinutes, longestMinutes: lengths.max()!.wholeMinutes,
                bedtimeMinute: Int((hour(pieces[0].start, since: evening, rule.zone) * 60).rounded()),
                wakeMinute: Int((hour(wake, since: evening, rule.zone) * 60).rounded()))
        }
    }

    /// National Sleep Foundation recommended 24h sleep (Hirshkowitz et al., Sleep Health 2015):
    /// 0–3 months 14–17h, 4–11 months 12–15h, 1–2 years 11–14h; older children keep the last band.
    public static func typicalRange(ageDays: Int) -> TypicalRange {
        switch ageDays {
        case ..<122: TypicalRange(low: 14, high: 17)
        case ..<365: TypicalRange(low: 12, high: 15)
        default: TypicalRange(low: 11, high: 14)
        }
    }

    /// Wall-clock hours since the midnight that starts `date`.
    private static func hour(_ at: Date, since date: String, _ zone: TimeZone) -> Double {
        let midnight = AppTimeZone.utcMidnight(date)?.timeIntervalSinceReferenceDate ?? 0
        return (at.timeIntervalSinceReferenceDate + Double(zone.secondsFromGMT(for: at)) - midnight) / 3600
    }
}
