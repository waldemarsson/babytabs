namespace BabyTabs.Domain.Events;

/// <summary>
/// Shape stored in <see cref="BabyEvent.Data"/> for a bottle <see cref="EventType.Feed"/> event
/// (mvp.md §9.2) — an instant event, <c>StartTime == EndTime</c>.
/// </summary>
/// <param name="AmountMl">Bottle amount in milliliters.</param>
public sealed record BottleFeedData(int AmountMl)
{
    /// <summary>Discriminator distinguishing bottle from breast feeds within <c>type = feed</c>.</summary>
    public string FeedType { get; init; } = "bottle";
}
