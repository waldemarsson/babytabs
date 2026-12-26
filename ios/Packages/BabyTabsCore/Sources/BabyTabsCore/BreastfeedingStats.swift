import Foundation

/// A finished breastfeed: its length per side, pauses excluded.
public struct FinishedBreastfeed: Equatable, Sendable {
    public let startedAt: Date
    public let leftSeconds: TimeInterval
    public let rightSeconds: TimeInterval
    public var seconds: TimeInterval { leftSeconds + rightSeconds }

    public init(startedAt: Date, leftSeconds: TimeInterval, rightSeconds: TimeInterval) {
        self.startedAt = startedAt
        self.leftSeconds = leftSeconds
        self.rightSeconds = rightSeconds
    }

    public init(startedAt: Date, segments: [BreastSegment]) {
        func seconds(_ side: BreastSide) -> TimeInterval {
            segments.filter { $0.side == side }
                .reduce(0) { $0 + ($1.endedAt?.timeIntervalSince($1.startedAt) ?? 0) }
        }
        self.init(startedAt: startedAt, leftSeconds: seconds(.left), rightSeconds: seconds(.right))
    }
}

/// Trends' Breastfeeding page: minutes per day, and averages over the finished days with a feed.
public struct BreastfeedingStats: Equatable, Sendable {
    public struct Summary: Equatable, Sendable {
        public let averageMinutes: Int
        /// `averageMinutes` as "about": to 5 minutes, or to the minute under 10.
        public var aboutMinutes: Int {
            averageMinutes < 10 ? max(1, averageMinutes) : averageMinutes.rounded(toMultipleOf: 5)
        }
        /// Against the same number of days before the range; `nil` with too few logged days in either.
        public let change: PeriodChange?
        public let feedsPerDay: Int
        public let medianFeedMinutes: Int
        /// Share of the minutes; the right side has the rest.
        public let leftPercent: Int
    }

    public let days: [DailyDuration]
    /// `nil` when no finished day in the range has a feed.
    public let summary: Summary?

    /// The last `dayCount` calendar days, today last; a feed counts, whole, on the day it starts. `feeds`
    /// should cover twice as many.
    public init(
        feeds: [FinishedBreastfeed], now: Date, days dayCount: Int, zone: TimeZone = AppTimeZone.current
    ) {
        let today = AppTimeZone.appDateString(at: now, in: zone)
        let dates = (0..<dayCount * 2).compactMap { try? AppTimeZone.addDays($0 - (dayCount * 2 - 1), to: today) }
        let byDate = Dictionary(grouping: feeds.filter { $0.seconds > 0 }) {
            AppTimeZone.appDateString(at: $0.startedAt, in: zone)
        }
        func minutes(_ date: String) -> Int {
            Int(((byDate[date] ?? []).reduce(0) { $0 + $1.seconds } / 60).rounded())
        }
        let range = dates.suffix(dayCount)
        days = range.map { DailyDuration(date: $0, totalMinutes: minutes($0)) }

        let logged = range.filter { $0 < today && byDate[$0] != nil }
        guard !logged.isEmpty else {
            summary = nil
            return
        }
        let counted = logged.flatMap { byDate[$0] ?? [] }
        let left = counted.reduce(0) { $0 + $1.leftSeconds }
        let total = counted.reduce(0) { $0 + $1.seconds }
        let dailyMinutes = logged.map(minutes)
        summary = Summary(
            averageMinutes: dailyMinutes.mean,
            change: PeriodChange(
                minutes: dailyMinutes, before: dates.prefix(dayCount).filter { byDate[$0] != nil }.map(minutes),
                days: dayCount),
            feedsPerDay: Int((Double(counted.count) / Double(logged.count)).rounded()),
            medianFeedMinutes: Int((Double(counted.map { Int($0.seconds.rounded()) }.median) / 60).rounded()),
            leftPercent: Int((left / total * 100).rounded()))
    }
}
