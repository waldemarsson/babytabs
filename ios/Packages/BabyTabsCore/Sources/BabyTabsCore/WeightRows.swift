import Foundation

/// One row of the weight list (PWA `lib/weight-list.ts`).
public struct WeightRow: Equatable, Sendable, Identifiable {
    public let weight: Weight
    /// Grams since the measurement before it; `nil` for the oldest.
    public let deltaGrams: Int?

    public var id: String { weight.id }

    /// Pairs each weight with its change since the previous one and flips the list newest first.
    /// Sequence is the backend's order (oldest first), not `measuredOn`: two readings on one date
    /// are only told apart by that order.
    public static func build(_ weights: [Weight]) -> [WeightRow] {
        weights.indices.map { index in
            WeightRow(
                weight: weights[index], deltaGrams: index > 0 ? weights[index].grams - weights[index - 1].grams : nil)
        }
        .reversed()
    }

    public init(weight: Weight, deltaGrams: Int?) {
        self.weight = weight
        self.deltaGrams = deltaGrams
    }
}

/// The latest weight against the one before it, for Trends' sentence.
public struct WeightChange: Equatable, Sendable {
    public let deltaGrams: Int
    /// Calendar days between the two, at least 1.
    public let days: Int

    /// `nil` for a single weight, or two on one date.
    public init?(_ weights: [Weight]) {
        guard weights.count > 1, let latest = weights.last,
            let days = LeapSchedule.daysBetween(weights[weights.count - 2].measuredOn, latest.measuredOn), days > 0
        else { return nil }
        deltaGrams = latest.grams - weights[weights.count - 2].grams
        self.days = days
    }

    /// Whole weeks, from two weeks on; below that the change is told in days.
    public var weeks: Int? { days >= 14 ? days / 7 : nil }

    /// The size of the change per week to 10 g, from the exact days; `nil` under two weeks, or when it rounds to 0.
    public var gramsPerWeek: Int? {
        guard weeks != nil else { return nil }
        let rate = Int((Double(abs(deltaGrams)) * 7 / Double(days) / 10).rounded()) * 10
        return rate > 0 ? rate : nil
    }
}
