import Foundation

/// Port of `backend/BabyTabs.Domain/Events/BreastRecommendation.cs`.
public enum BreastRecommendation {
    /// Recommends which side to start on next based on the last completed breastfeeding session's
    /// closed segments: side with less total duration, or opposite of `segments[0].side` on a tie.
    public static func recommend(segments: [BreastSegment]?) -> BreastSide? {
        guard let segments, !segments.isEmpty else { return nil }
        let leftSeconds = totalClosedSeconds(segments, side: .left)
        let rightSeconds = totalClosedSeconds(segments, side: .right)
        if leftSeconds < rightSeconds { return .left }
        if rightSeconds < leftSeconds { return .right }
        return segments[0].side == .left ? .right : .left
    }

    private static func totalClosedSeconds(_ segments: [BreastSegment], side: BreastSide) -> TimeInterval {
        segments
            .filter { $0.side == side }
            .compactMap { segment in segment.endedAt.map { $0.timeIntervalSince(segment.startedAt) } }
            .reduce(0, +)
    }
}
