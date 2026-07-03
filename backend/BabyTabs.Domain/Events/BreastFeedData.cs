namespace BabyTabs.Domain.Events;

/// <summary>
/// Shape stored in <see cref="BabyEvent.Data"/> for a breastfeeding <see cref="EventType.Feed"/> event
/// (mvp.md §8.2, §8.5-§8.7). Switching sides closes the current segment and opens a new one on the
/// same event; finishing closes the current segment and sets <see cref="BabyEvent.EndTime"/>.
/// </summary>
/// <param name="Segments">Ordered list of side segments, oldest first. The last entry with a
/// <see langword="null"/> <see cref="BreastSegment.EndedAt"/> is the active segment.</param>
/// <param name="RecommendedStartSide">The side recommended at the time this session started, if any.</param>
public sealed record BreastFeedData(IReadOnlyList<BreastSegment> Segments, string? RecommendedStartSide = null)
{
    /// <summary>Discriminator distinguishing breast from bottle feeds within <c>type = feed</c>.</summary>
    public string FeedType { get; init; } = "breast";
}
