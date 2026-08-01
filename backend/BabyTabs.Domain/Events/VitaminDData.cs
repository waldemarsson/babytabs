namespace BabyTabs.Domain.Events;

/// <summary>
/// Shape stored in <see cref="BabyEvent.Data"/> for <see cref="EventType.VitaminD"/> events — the
/// fixed daily dose given to Swedish newborns. There is no configurable dose (out of scope per the
/// vitamin-d-and-home-tiles spec); every write uses <see cref="DailyDrops"/>.
/// </summary>
/// <param name="Drops">The number of drops given.</param>
public sealed record VitaminDData(int Drops)
{
    /// <summary>The fixed daily dose. The only place this literal appears in production code —
    /// every write path constructs <see cref="VitaminDData"/> with this constant.</summary>
    public const int DailyDrops = 5;
}
