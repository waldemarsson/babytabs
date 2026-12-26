import Foundation

/// Which side to start the next feed on, and the true reason to show with it.
public struct BreastSuggestion: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// The last feed was on the other side only.
        case otherSideOnly
        /// Both sides were fed on, this one for less time.
        case shorter
        /// Both sides equally long, starting on the other one.
        case otherSideStarted
    }

    public var side: BreastSide
    public var reason: Reason

    public init(side: BreastSide, reason: Reason) {
        self.side = side
        self.reason = reason
    }
}

/// Port of `backend/BabyTabs.Domain/Events/BreastRecommendation.cs`.
public enum BreastRecommendation {
    /// Recommends which side to start on next based on the last completed breastfeeding session's
    /// closed segments: side with less total duration, or opposite of `segments[0].side` on a tie.
    public static func recommend(segments: [BreastSegment]?) -> BreastSuggestion? {
        guard let segments, !segments.isEmpty else { return nil }
        let leftSeconds = totalClosedSeconds(segments, side: .left)
        let rightSeconds = totalClosedSeconds(segments, side: .right)
        let isTie = leftSeconds == rightSeconds
        let side: BreastSide =
            if isTie { segments[0].side == .left ? .right : .left } else { leftSeconds < rightSeconds ? .left : .right }
        let usedBoth = segments.contains { $0.side == side }
        return BreastSuggestion(side: side, reason: !usedBoth ? .otherSideOnly : isTie ? .otherSideStarted : .shorter)
    }

    private static func totalClosedSeconds(_ segments: [BreastSegment], side: BreastSide) -> TimeInterval {
        segments
            .filter { $0.side == side }
            .compactMap { segment in segment.endedAt.map { $0.timeIntervalSince(segment.startedAt) } }
            .reduce(0, +)
    }
}
