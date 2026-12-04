namespace BabyTabs.Domain.Events;

/// <summary>
/// Shape stored in <see cref="BabyEvent.Data"/> for a <see cref="EventType.Breast"/> event
/// (mvp.md §8.2, §8.5-§8.7). Switching sides closes the current segment and opens a new one on the
/// same event; finishing closes the current segment and pulls <see cref="BabyEvent.StartTime"/> and
/// <see cref="BabyEvent.EndTime"/> onto the first and last segment, so the window never keeps a
/// pause as padding at either end. A
/// pause is represented as the absence of an open segment on an event that is still active
/// (<see cref="BabyEvent.EndTime"/> still <see langword="null"/>): pausing closes the open segment
/// without setting <c>EndTime</c>, and resuming appends a new open segment on the same side as the
/// last closed one. The gap between the closed segment's <see cref="BreastSegment.EndedAt"/> and the
/// next segment's <see cref="BreastSegment.StartedAt"/> is the paused duration, and it is excluded
/// from side totals for free because those totals only ever sum segments, never the gaps between
/// them. No dedicated "paused" field exists on this shape.
/// </summary>
/// <param name="Segments">Ordered list of side segments, oldest first. The last entry with a
/// <see langword="null"/> <see cref="BreastSegment.EndedAt"/> is the active segment; when the
/// session is paused, no entry has a <see langword="null"/> <see cref="BreastSegment.EndedAt"/>.</param>
/// <param name="RecommendedStartSide">The side recommended at the time this session started, if any.</param>
public sealed record BreastFeedData(IReadOnlyList<BreastSegment> Segments, string? RecommendedStartSide = null)
    : IWellFormedEventData
{
    /// <inheritdoc />
    /// <remarks>
    /// <c>{}</c>, <c>{"segments":null}</c> and <c>{"segments":[null]}</c> all deserialize, but
    /// every reader of <see cref="Segments"/> walks the list and its entries.
    /// </remarks>
    public bool IsWellFormed() => Segments is not null && Segments.All(segment => segment is not null);
}
