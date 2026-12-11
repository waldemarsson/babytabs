import Foundation

/// The breastfeeding and sleep bar charts' axes (PWA `lib/daily-duration-chart.ts`) in data space:
/// one bar per day on a categorical x-axis, a zero-anchored y-axis and thinned date labels.
public struct DailyDurationChartScale: Equatable, Sendable {
    /// How the y-axis picks its step: `minutes` 1/2/5 × 10ⁿ ("20 min"), `hours` whole hours
    /// ("4h"), half an hour for short naps.
    public enum YAxis: Sendable { case minutes, hours }

    public struct Bar: Equatable, Sendable, Identifiable {
        public let date: String
        public let totalMinutes: Int
        public let label: String
        public var id: String { date }

        public init(date: String, totalMinutes: Int, label: String) {
            self.date = date
            self.totalMinutes = totalMinutes
            self.label = label
        }
    }

    /// The y-axis top when every day is zero, so the axis stays legible.
    private static let minYMaxMinutes = 30.0
    /// Headroom above the tallest bar.
    private static let paddingFraction = 0.15
    private static let maxXTicks = 6
    /// `hours` steps in minutes, smallest first; past the last, whole multiples of it.
    private static let hourStepsMinutes: [Double] = [30, 60, 120, 180, 240, 360, 480, 720]

    public private(set) var bars: [Bar] = []
    public private(set) var yTicks: [Double] = []
    /// The labelled bars, a subset of `bars`.
    public private(set) var xTicks: [Bar] = []
    public private(set) var yMax: Double = 0

    public init(days: [DailyDuration], language: String, yAxis: YAxis = .minutes) {
        guard let maxTotal = days.map(\.totalMinutes).max() else { return }

        let target = maxTotal <= 0 ? Self.minYMaxMinutes : Double(maxTotal) * (1 + Self.paddingFraction)
        let step =
            yAxis == .hours ? Self.hourStep(target) : WeightChartScale.niceStep(target, fallback: Self.minYMaxMinutes)
        yMax = (target / step).rounded(.up) * step
        var value = 0.0
        while value <= yMax + step / 1000 {
            yTicks.append(value)
            value += step
        }

        bars = days.map {
            Bar(date: $0.date, totalMinutes: $0.totalMinutes, label: ChartDate.short($0.date, language: language))
        }
        // Every day up to a week; past that, the same thinning as the weight chart.
        xTicks = WeightChartScale.thinned(bars.count, max: bars.count <= 7 ? 7 : Self.maxXTicks).map { bars[$0] }
    }

    /// The smallest whole-hour step covering a quarter of the range.
    private static func hourStep(_ range: Double) -> Double {
        let rough = range / 4
        let largest = hourStepsMinutes.last!
        return hourStepsMinutes.first { $0 >= rough } ?? (rough / largest).rounded(.up) * largest
    }
}
