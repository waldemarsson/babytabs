import Foundation

/// Trends' Sleep page: the pattern's rows and each day's night/nap minutes, a trailing 7-day average,
/// the range's averages, how its nights compare with those before, and the age-typical 24h range.
public struct SleepPatternStats: Equatable, Sendable {
    /// One sleep on the row of the day it belongs to, in wall-clock hours since the midnight that starts
    /// the evening before: bedtime at 19:30 is 19.5 and waking at 06:30 is 30.5.
    public struct Block: Equatable, Sendable {
        public let startHour: Double
        public let endHour: Double
        public let isNight: Bool

        public init(startHour: Double, endHour: Double, isNight: Bool) {
            self.startHour = startHour
            self.endHour = endHour
            self.isNight = isNight
        }

        /// The part inside `hours`; `nil` when there is none.
        func clipped(to hours: ClosedRange<Double>) -> Block? {
            let start = max(startHour, hours.lowerBound)
            let end = min(endHour, hours.upperBound)
            return start < end ? Block(startHour: start, endHour: end, isNight: isNight) : nil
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

    /// The finished days with a night logged. A day with naps only is left out: its night was forgotten,
    /// not short.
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
    public private(set) var axis: ClosedRange<Double>
    public private(set) var summary: Summary?
    public let typical: TypicalRange
    /// The day going on, when it is the last of `days`.
    public let currentDay: BabyDay?

    /// Whether any night is logged in the range, the current day's included.
    public var hasNights: Bool { days.contains { $0.nightMinutes > 0 } }

    /// The last `dayCount` of the baby's days: the current one last, or the calendar's when that is
    /// earlier. `rule` should cover twice as many, for the comparison. A sleep counts, whole, on the day
    /// it belongs to. A running sleep is neither drawn nor counted.
    public init(rule: BabyDays, days dayCount: Int, ageDays: Int) {
        typical = Self.typicalRange(ageDays: ageDays)
        let current = rule.current
        let endDate = rule.lastChartDate
        currentDay = current.date == endDate ? current : nil
        let averageWindow = 7
        let dates = (0..<dayCount * 2).compactMap { try? AppTimeZone.addDays($0 - (dayCount * 2 - 1), to: endDate) }
        var all = dates.map { Day(date: $0) }
        let index = Dictionary(uniqueKeysWithValues: dates.enumerated().map { ($1, $0) })
        var sleepsByDay = [[SleepInterval]](repeating: [], count: all.count)
        /// Each day's night pieces on the scale of `Block`, oldest first.
        var nightsByDay = [[Block]](repeating: [], count: all.count)

        for sleep in rule.sleeps {
            guard let end = sleep.end, end > sleep.start, let i = index[rule.date(of: sleep.start)] else { continue }
            sleepsByDay[i].append(sleep)
            let startHour = Self.rowHour(sleep.start, of: dates[i], rule.zone)
            // Wall-clock positions: when the clocks go back a sleep can end "before" it starts.
            let block = Block(
                startHour: startHour, endHour: max(startHour, Self.rowHour(end, of: dates[i], rule.zone)),
                isNight: rule.isNight(sleep))
            all[i].blocks.append(block)
            if block.isNight { nightsByDay[i].append(block) }
        }
        let totals = sleepsByDay.map { SleepTotals($0, now: rule.now, isNight: rule.isNight) }
        for i in all.indices {
            all[i].nightMinutes = totals[i].nightMinutes
            all[i].napMinutes = totals[i].napMinutes
            all[i].napCount = totals[i].napCount
            all[i].sleepCount = totals[i].nightCount + totals[i].napCount
        }
        // The current day is partial and unlogged days are gaps, not zeros.
        let full = all.map { $0.date < current.date && $0.isLogged }
        for i in all.indices.suffix(dayCount) {
            let window = (max(0, i - averageWindow + 1)...i).filter { full[$0] }
            if !window.isEmpty {
                all[i].averageMinutes = Double(window.reduce(0) { $0 + all[$1].totalMinutes }) / Double(window.count)
            }
        }

        let range = all.indices.suffix(dayCount)
        // A finished day's night is over, so each is whole.
        let nights = range.filter { full[$0] && all[$0].nightMinutes > 0 }
        let bedtime = nights.map { Int((nightsByDay[$0][0].startHour * 60).rounded()) }.median
        axis = Self.axis(
            blocks: range.flatMap { all[$0].blocks }, bedtimes: range.compactMap { nightsByDay[$0].first?.startHour },
            usualBedtime: nights.isEmpty ? nil : Double(bedtime) / 60, window: rule.window)
        for i in range { all[i].blocks = all[i].blocks.compactMap { $0.clipped(to: axis) } }
        days = Array(all[range])

        let counted = range.filter { full[$0] }
        guard !counted.isEmpty else { return }
        let nightMinutes = nights.map { all[$0].nightMinutes }
        summary = Summary(
            averageNapMinutes: counted.map { all[$0].napMinutes }.mean,
            nights: nights.isEmpty
                ? nil
                : NightSummary(
                    count: nights.count,
                    averageMinutes: nightMinutes.mean,
                    change: PeriodChange(
                        minutes: nightMinutes, before: all.prefix(dayCount).map(\.nightMinutes).filter { $0 > 0 },
                        days: dayCount),
                    wakingsPerNight: Double(nights.reduce(0) { $0 + nightsByDay[$1].count - 1 }) / Double(nights.count),
                    longestStretchMinutes: nights.map { totals[$0].longestStretchMinutes }.mean,
                    medianBedtimeMinute: bedtime % 1440,
                    medianWakeMinute: nights.map { Int((nightsByDay[$0].last!.endHour * 60).rounded()) }.median % 1440))
    }

    /// From the whole hour at or before the earliest bedtime, but at most 2 hours before the usual one so
    /// one early night doesn't squeeze the others. 24 hours long, or up to 30 when a sleep ends later.
    private static func axis(
        blocks: [Block], bedtimes: [Double], usualBedtime: Double?, window: NightWindow
    ) -> ClosedRange<Double> {
        let start =
            bedtimes.min().map { earliest in
                max(earliest.rounded(.down), usualBedtime.map { ($0 - 2).rounded(.up) } ?? 0)
            } ?? Double(window.startMinute / 60)
        let latest = blocks.map(\.endHour).max()?.rounded(.up) ?? 0
        return start...min(max(start + 24, latest), start + 30)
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

    /// Wall-clock hours since the midnight that starts the evening before `date`.
    private static func rowHour(_ at: Date, of date: String, _ zone: TimeZone) -> Double {
        let evening = (AppTimeZone.utcMidnight(date)?.timeIntervalSinceReferenceDate ?? 0) - 86400
        return (at.timeIntervalSinceReferenceDate + Double(zone.secondsFromGMT(for: at)) - evening) / 3600
    }
}
