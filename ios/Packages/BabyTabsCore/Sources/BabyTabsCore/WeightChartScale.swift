import Foundation

/// The weight chart's axes (PWA `lib/weight-chart.ts`) in data space: Swift Charts lays out, this
/// decides the domains, ticks and labels so both clients draw the same chart for the same data.
public struct WeightChartScale: Equatable, Sendable {
    public struct Point: Equatable, Sendable, Identifiable {
        public let id: String
        public let grams: Int
        public let measuredOn: String
        public let date: Date

        public init(id: String, grams: Int, measuredOn: String, date: Date) {
            self.id = id
            self.grams = grams
            self.measuredOn = measuredOn
            self.date = date
        }
    }

    public struct XTick: Equatable, Sendable {
        public let date: Date
        public let label: String

        public init(date: Date, label: String) {
            self.date = date
            self.label = label
        }
    }

    /// The smallest y span (g), so a near-flat trend doesn't read as a climb.
    private static let minSpanGrams = 200.0
    /// Breathing room added to the (floored) span before rounding out to a tick.
    private static let paddingFraction = 0.2
    /// A single reading's window: the larger of ±5 % or ±100 g.
    private static let singlePointFraction = 0.05
    private static let maxXTicks = 6
    /// Share of the plot width held back at each end, so the outer readings sit inside it.
    private static let xInsetFraction = 0.06

    public private(set) var points: [Point] = []
    public private(set) var yTicks: [Double] = []
    public private(set) var xTicks: [XTick] = []
    public private(set) var yMin: Double = 0
    public private(set) var yMax: Double = 0
    /// The x-scale domain, wider than the data by the inset; one day either side of a single date.
    public private(set) var xDomain: ClosedRange<Date> = Date(timeIntervalSince1970: 0)...Date(timeIntervalSince1970: 0)

    public init(weights: [Weight], language: String) {
        let dated = weights.compactMap { weight in ChartDate.date(weight.measuredOn).map { (weight, $0) } }
        guard let timeMin = dated.map(\.1).min(), let timeMax = dated.map(\.1).max() else { return }

        let grams = dated.map { Double($0.0.grams) }
        (yMin, yMax) = Self.yDomain(dataMin: grams.min()!, dataMax: grams.max()!)
        let step = Self.niceStep(yMax - yMin)
        var value = yMin
        while value <= yMax + step / 1000 {
            yTicks.append(value)
            value += step
        }

        points = dated.map { Point(id: $0.0.id, grams: $0.0.grams, measuredOn: $0.0.measuredOn, date: $0.1) }

        let span = timeMax.timeIntervalSince(timeMin)
        let pad = span == 0 ? 86_400 : span * Self.xInsetFraction / (1 - 2 * Self.xInsetFraction)
        xDomain = timeMin.addingTimeInterval(-pad)...timeMax.addingTimeInterval(pad)

        var seen = Set<String>()
        let unique = dated.filter { seen.insert($0.0.measuredOn).inserted }
        xTicks = Self.thinned(unique.count, max: Self.maxXTicks).map { index in
            XTick(date: unique[index].1, label: ChartDate.short(unique[index].0.measuredOn, language: language))
        }
    }

    /// Where `date` falls across the plot, 0 at the left edge and 1 at the right.
    public func xFraction(_ date: Date) -> Double {
        date.timeIntervalSince(xDomain.lowerBound) / xDomain.upperBound.timeIntervalSince(xDomain.lowerBound)
    }

    /// Where `grams` falls up the plot, 0 at the bottom and 1 at the top.
    public func yFraction(_ grams: Double) -> Double {
        yMax > yMin ? (grams - yMin) / (yMax - yMin) : 0.5
    }

    /// `[min, max]` padded out to round ticks with a 200 g floor, or a synthesized window when the
    /// readings carry no span. Never zero-anchored.
    private static func yDomain(dataMin: Double, dataMax: Double) -> (Double, Double) {
        let center = (dataMin + dataMax) / 2
        let halfSpan =
            dataMax == dataMin
            ? max(dataMin * singlePointFraction, minSpanGrams / 2)
            : max(dataMax - dataMin, minSpanGrams) / 2 * (1 + paddingFraction)
        let step = niceStep(2 * halfSpan)
        let low = ((center - halfSpan) / step).rounded(.down) * step
        var high = ((center + halfSpan) / step).rounded(.up) * step
        if high <= low { high = low + step }
        return (low, high)
    }

    /// 1/2/5 × 10ⁿ, aiming at four gridlines.
    static func niceStep(_ range: Double, fallback: Double = minSpanGrams) -> Double {
        let rough = range / 4
        guard rough > 0 else { return fallback }
        let magnitude = pow(10, (log10(rough)).rounded(.down))
        let normalized = rough / magnitude
        let nice: Double = normalized <= 1 ? 1 : normalized <= 2 ? 2 : normalized <= 5 ? 5 : 10
        return nice * magnitude
    }

    /// The indices to label out of `count`: all of them up to `max`, else `max` evenly spaced ones
    /// keeping the first and last.
    public static func thinned(_ count: Int, max: Int) -> [Int] {
        guard count > max else { return Array(0..<count) }
        let step = Double(count - 1) / Double(max - 1)
        var used: [Int] = []
        for i in 0..<max {
            // JS `Math.round`: halves round up.
            let index = Int((Double(i) * step + 0.5).rounded(.down))
            if !used.contains(index) { used.append(index) }
        }
        return used
    }
}
