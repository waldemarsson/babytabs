namespace BabyTabs.Domain.Events;

/// <summary>
/// The single named classification of every <see cref="EventType"/> member: what the Today day
/// timeline shows, and what is deliberately kept off it. Every new <see cref="EventType"/> member
/// must be added to exactly one of these two sets — an exhaustiveness test over
/// <see cref="Enum.GetValues{TEnum}"/> in <c>BabyTabs.Domain.Tests</c> fails until it is, so a
/// future kind cannot reach (or fail to reach) the timeline by omission.
/// </summary>
public static class EventTypeSets
{
    /// <summary>Event kinds the Today day timeline (<c>EfEventService.GetEventsForDateAsync</c>)
    /// shows: sleep, bottle, breast, diaper, vitamin D. Backed by an array (not a set) so EF Core
    /// translates <c>TimelineKinds.Contains(ev.Type)</c> to a SQL <c>IN</c> clause rather than
    /// silently evaluating client-side.</summary>
    public static IReadOnlyList<EventType> TimelineKinds { get; } =
        [EventType.Sleep, EventType.Bottle, EventType.Breast, EventType.Diaper, EventType.VitaminD];

    /// <summary>Event kinds deliberately excluded from the Today day timeline: weight. Growth
    /// data has its own home on <c>/growth</c> and must never reach Today.</summary>
    public static IReadOnlyList<EventType> HiddenFromTimelineKinds { get; } = [EventType.Weight];
}
