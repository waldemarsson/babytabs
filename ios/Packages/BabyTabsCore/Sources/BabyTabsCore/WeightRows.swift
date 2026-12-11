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
