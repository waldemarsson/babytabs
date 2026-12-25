import Foundation

/// The Sleep tab's numbers (SWF-70): the pattern's blocks and each day's night/nap minutes, a trailing
/// 7-day average, the "Last N days" KPIs and the age-typical 24h range.
public struct SleepPatternStats: Equatable, Sendable {
    /// One piece of a sleep on one calendar day, in wall-clock hours 0–24.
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

    public struct NightSummary: Equatable, Sendable {
        public let count: Int
        public let wakingsPerNight: Double
        public let longestStretchMinutes: Int
        /// Minutes after Stockholm midnight.
        public let medianBedtimeMinute: Int
        public let medianWakeMinute: Int
    }

    public struct Summary: Equatable, Sendable {
        public let loggedDays: Int
        public let averageTotalMinutes: Int
        public let averageNightMinutes: Int
        public let averageNapMinutes: Int
        public let nightSharePercent: Int
        /// `nil` when no complete night ended on a counted day.
        public let nights: NightSummary?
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
    public private(set) var summary: Summary?
    public let typical: TypicalRange
    /// The day going on, when it is the last of `days`.
    public let currentDay: BabyDay?

    /// The last `dayCount` of the baby's days: the current one last, or the calendar's when that is
    /// earlier. `rule` should cover them plus the 6 days before (for the average). Minutes follow the
    /// day rule; the blocks stay on the calendar day they are drawn on. A running sleep is neither
    /// drawn nor counted.
    public init(rule: BabyDays, days dayCount: Int, ageDays: Int) {
        typical = Self.typicalRange(ageDays: ageDays)
        let current = rule.current
        let endDate = rule.lastChartDate
        currentDay = current.date == endDate ? current : nil
        let averageWindow = 7
        let dates = (0..<(dayCount + averageWindow - 1)).compactMap {
            try? AppTimeZone.addDays($0 - (dayCount + averageWindow - 2), to: endDate)
        }
        var all = dates.map { Day(date: $0) }
        let index = Dictionary(uniqueKeysWithValues: dates.enumerated().map { ($1, $0) })
        // Once per day, not once per sleep piece.
        let bounds = dates.map { try? AppTimeZone.dayRange($0, in: rule.zone) }
        var sleepsByDay = [[SleepInterval]](repeating: [], count: all.count)

        for sleep in rule.sleeps {
            guard let end = sleep.end, end > sleep.start else { continue }
            if let i = index[rule.date(of: sleep.start)] { sleepsByDay[i].append(sleep) }
            for (date, _) in AppTimeZone.splitByDay(start: sleep.start, end: end, in: rule.zone) {
                guard let i = index[date], let (dayStart, dayEnd) = bounds[i] else { continue }
                // Wall-clock position: on a fall-back day a block can end "before" it starts.
                let startHour = sleep.start <= dayStart ? 0 : Self.wallHour(sleep.start, rule.zone)
                let endHour = end >= dayEnd ? 24 : max(startHour, Self.wallHour(end, rule.zone))
                all[i].blocks.append(Block(startHour: startHour, endHour: endHour, isNight: rule.isNight(sleep)))
            }
        }
        for i in all.indices {
            let totals = SleepTotals(sleepsByDay[i], now: rule.now, isNight: rule.isNight)
            all[i].nightMinutes = totals.nightMinutes
            all[i].napMinutes = totals.napMinutes
            all[i].napCount = totals.napCount
            all[i].sleepCount = totals.nightCount + totals.napCount
            all[i].blocks.sort { $0.startHour < $1.startHour }
        }
        // The current day is partial and unlogged days are gaps, not zeros.
        let full = all.map { $0.date < current.date && $0.isLogged }
        for i in all.indices.dropFirst(averageWindow - 1) {
            let window = (i - averageWindow + 1...i).filter { full[$0] }
            if !window.isEmpty {
                all[i].averageMinutes = Double(window.reduce(0) { $0 + all[$1].totalMinutes }) / Double(window.count)
            }
        }
        self.days = Array(all.suffix(dayCount))

        let counted = self.days.filter { $0.date < current.date && $0.isLogged }
        guard !counted.isEmpty else { return }
        // A finished day's night is over, so each is whole.
        let nights = zip(all, sleepsByDay).suffix(dayCount).filter { $0.0.date < current.date }
            .map { $0.1.filter(rule.isNight).compactMap { s in s.end.map { (start: s.start, end: $0) } } }
            .filter { !$0.isEmpty }
        let total = counted.reduce(0) { $0 + $1.totalMinutes }
        let night = counted.reduce(0) { $0 + $1.nightMinutes }
        summary = Summary(
            loggedDays: counted.count,
            averageTotalMinutes: Self.mean(total, counted.count),
            averageNightMinutes: Self.mean(night, counted.count),
            averageNapMinutes: Self.mean(total - night, counted.count),
            nightSharePercent: Self.mean(night * 100, total),
            nights: nights.isEmpty
                ? nil
                : NightSummary(
                    count: nights.count,
                    wakingsPerNight: Double(nights.reduce(0) { $0 + $1.count - 1 }) / Double(nights.count),
                    longestStretchMinutes: Self.mean(
                        nights.reduce(0) { sum, pieces in
                            sum + Int((pieces.map { $0.end.timeIntervalSince($0.start) }.max()! / 60).rounded())
                        }, nights.count),
                    // Bedtimes before noon belong to the evening before, so 00:15 sorts after 23:30.
                    medianBedtimeMinute: Self.median(
                        nights.map { pieces in
                            let minute = Self.wallMinute(pieces[0].start, rule.zone)
                            return minute < 720 ? minute + 1440 : minute
                        }) % 1440,
                    medianWakeMinute: Self.median(nights.map { Self.wallMinute($0.last!.end, rule.zone) })
                )
        )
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

    private static func wallMinute(_ date: Date, _ zone: TimeZone) -> Int {
        Int(SleepPredictionEngine.minuteOfDay(SleepPredictionEngine.hours(date), in: zone).rounded()) % 1440
    }

    private static func wallHour(_ date: Date, _ zone: TimeZone) -> Double {
        SleepPredictionEngine.minuteOfDay(SleepPredictionEngine.hours(date), in: zone) / 60
    }

    private static func mean(_ sum: Int, _ count: Int) -> Int {
        count == 0 ? 0 : Int((Double(sum) / Double(count)).rounded())
    }

    private static func median(_ values: [Int]) -> Int {
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }
}
