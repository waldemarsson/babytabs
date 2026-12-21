import Foundation

/// The Sleep tab's numbers (SWF-70): per-day raster blocks and night/nap minutes, a trailing
/// 7-day average, the "Last N days" KPIs and the age-typical 24h range.
public struct SleepPatternStats: Equatable, Sendable {
    /// One piece of a sleep on one Stockholm day, in wall-clock hours 0–24.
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

    /// `sleeps` should cover the range plus 6 days before it (for the average) and a day of
    /// lookback. A running sleep is neither drawn nor counted, but keeps its night out of the KPIs;
    /// night vs nap is `NightSleepRule`'s call under the baby's `nightWindow`.
    public init(
        sleeps: [SleepInterval], endDate: String, days dayCount: Int, now: Date, ageDays: Int,
        nightWindow: NightWindow = .default, zone: TimeZone = AppTimeZone.current
    ) {
        typical = Self.typicalRange(ageDays: ageDays)
        let today = AppTimeZone.appDateString(at: now, in: zone)
        let averageWindow = 7
        let dates = (0..<(dayCount + averageWindow - 1)).compactMap {
            try? AppTimeZone.addDays($0 - (dayCount + averageWindow - 2), to: endDate)
        }
        var all = dates.map { Day(date: $0) }
        let index = Dictionary(uniqueKeysWithValues: dates.enumerated().map { ($1, $0) })
        // Once per day, not once per sleep piece.
        let bounds = dates.map { try? AppTimeZone.dayRange($0, in: zone) }
        var nightSeconds = [Double](repeating: 0, count: all.count)
        var napSeconds = [Double](repeating: 0, count: all.count)

        let completed = sleeps.compactMap { s in
            s.end.flatMap { $0 > s.start ? (start: s.start, end: $0, kind: s.kind) : nil }
        }
        for sleep in completed {
            let night = NightSleepRule.isNight(
                start: sleep.start, end: sleep.end, kind: sleep.kind, window: nightWindow, zone: zone)
            for (date, seconds) in AppTimeZone.splitByDay(start: sleep.start, end: sleep.end, in: zone) {
                guard let i = index[date], let (dayStart, dayEnd) = bounds[i] else { continue }
                if night { nightSeconds[i] += seconds } else { napSeconds[i] += seconds }
                // Wall-clock position: on a fall-back day a block can end "before" it starts.
                let startHour = sleep.start <= dayStart ? 0 : Self.wallHour(sleep.start, zone)
                let endHour = sleep.end >= dayEnd ? 24 : max(startHour, Self.wallHour(sleep.end, zone))
                all[i].blocks.append(Block(startHour: startHour, endHour: endHour, isNight: night))
                all[i].sleepCount += 1
                if !night { all[i].napCount += 1 }
            }
        }
        for i in all.indices {
            all[i].nightMinutes = Int((nightSeconds[i] / 60).rounded())
            all[i].napMinutes = Int((napSeconds[i] / 60).rounded())
            all[i].blocks.sort { $0.startHour < $1.startHour }
        }
        // Today is partial and unlogged days are gaps, not zeros.
        let full = all.map { $0.date < today && $0.isLogged }
        for i in all.indices.dropFirst(averageWindow - 1) {
            let window = (i - averageWindow + 1...i).filter { full[$0] }
            if !window.isEmpty {
                all[i].averageMinutes = Double(window.reduce(0) { $0 + all[$1].totalMinutes }) / Double(window.count)
            }
        }
        self.days = Array(all.suffix(dayCount))

        let counted = self.days.filter { $0.date < today && $0.isLogged }
        guard !counted.isEmpty else { return }
        let completedDates = Set(self.days.map(\.date).filter { $0 < today })
        let running = sleeps.filter { $0.end == nil }
        let nights = Self.nights(completed, running: running, now: now, window: nightWindow, zone: zone).filter {
            completedDates.contains(AppTimeZone.appDateString(at: $0.last!.end, in: zone))
        }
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
                            let minute = Self.wallMinute(pieces[0].start, zone)
                            return minute < 720 ? minute + 1440 : minute
                        }) % 1440,
                    medianWakeMinute: Self.median(nights.map { Self.wallMinute($0.last!.end, zone) })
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

    /// Completed night pieces grouped by the window start that opens their night (as the engine does),
    /// oldest first. A night still going on at `now` is left out: one whose pieces end after `now`,
    /// or whose onset a running sleep (`running` starts) shares.
    private static func nights(
        _ sleeps: [(start: Date, end: Date, kind: SleepKind?)], running: [SleepInterval], now: Date,
        window: NightWindow, zone: TimeZone
    ) -> [[(start: Date, end: Date)]] {
        var nights: [(onset: Double, pieces: [(start: Date, end: Date)])] = []
        for sleep in sleeps.sorted(by: { $0.start < $1.start }) {
            guard
                let onset = NightSleepRule.nightOnset(
                    start: SleepPredictionEngine.hours(sleep.start), end: SleepPredictionEngine.hours(sleep.end),
                    kind: sleep.kind, window: window, zone: zone)
            else { continue }
            if nights.last?.onset == onset {
                nights[nights.count - 1].pieces.append((sleep.start, sleep.end))
            } else {
                nights.append((onset, [(sleep.start, sleep.end)]))
            }
        }
        let runningOnsets = Set(
            running.compactMap {
                NightSleepRule.nightOnset(
                    start: SleepPredictionEngine.hours($0.start), end: SleepPredictionEngine.hours(max($0.start, now)),
                    kind: $0.kind, window: window, zone: zone)
            })
        return nights.filter { !runningOnsets.contains($0.onset) }.map(\.pieces)
            .filter { $0.allSatisfy { $0.end <= now } }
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
