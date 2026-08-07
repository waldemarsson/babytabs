namespace BabyTabs.Domain.Events;

/// <summary>
/// Shape stored in <see cref="BabyEvent.Data"/> for a <see cref="EventType.Bottle"/> event
/// (mvp.md §9.2) — an instant event, <c>StartTime == EndTime</c>.
/// </summary>
/// <param name="AmountMl">Bottle amount in milliliters.</param>
public sealed record BottleFeedData(int AmountMl);
