namespace BabyTabs.Domain.Events;

/// <summary>
/// The "Better MVP rule" breast-recommendation algorithm (mvp.md §8.4). Pure and side-effect-free
/// so both the Today summary (R2) and the dedicated recommendation endpoint (R6) can share the one
/// implementation instead of duplicating it.
/// </summary>
public static class BreastRecommendation
{
    /// <summary>
    /// Recommends which side to start on next, based on the last <em>completed</em> breastfeeding
    /// session. Active sessions must not be passed in — per §8.4, only completed sessions inform
    /// the recommendation.
    /// </summary>
    /// <param name="lastCompletedSession">The most recent completed breastfeeding session's data,
    /// or <see langword="null"/> if none exists yet.</param>
    /// <returns><c>"left"</c>, <c>"right"</c>, or <see langword="null"/> when there is no previous
    /// session to base a recommendation on.</returns>
    public static string? Recommend(BreastFeedData? lastCompletedSession)
    {
        if (lastCompletedSession is null || lastCompletedSession.Segments.Count == 0)
        {
            return null;
        }

        var leftMs = TotalDurationMs(lastCompletedSession.Segments, "left");
        var rightMs = TotalDurationMs(lastCompletedSession.Segments, "right");

        if (leftMs < rightMs)
        {
            return "left";
        }

        if (rightMs < leftMs)
        {
            return "right";
        }

        var firstSide = lastCompletedSession.Segments[0].Side;
        return firstSide == "left" ? "right" : "left";
    }

    private static double TotalDurationMs(IReadOnlyList<BreastSegment> segments, string side) =>
        segments
            .Where(segment => segment.Side == side && segment.EndedAt is not null)
            .Sum(segment => (segment.EndedAt!.Value - segment.StartedAt).TotalMilliseconds);
}
