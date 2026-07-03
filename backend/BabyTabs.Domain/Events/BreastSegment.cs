namespace BabyTabs.Domain.Events;

/// <summary>One side/segment within a breastfeeding session's <see cref="BreastFeedData.Segments"/>.</summary>
/// <param name="Side">Which side was used — <c>"left"</c> or <c>"right"</c>.</param>
/// <param name="StartedAt">Segment start timestamp.</param>
/// <param name="EndedAt">Segment end timestamp; <see langword="null"/> while this is the active segment.</param>
public sealed record BreastSegment(string Side, DateTimeOffset StartedAt, DateTimeOffset? EndedAt = null);
