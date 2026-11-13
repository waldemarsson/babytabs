namespace BabyTabs.Domain.Events;

/// <summary>One Stockholm calendar day's total completed sleep, for the Charts sleep history.
/// <see cref="TotalMinutes"/> is zero for a day with no completed sleep —
/// <see cref="IEventService.GetSleepHistoryAsync"/> always returns one row per day in the requested
/// range, never a sparse list.</summary>
/// <param name="Date">The Stockholm calendar day this total covers.</param>
/// <param name="TotalMinutes">Sum of the parts of completed sleeps that fall inside
/// <paramref name="Date"/> (a sleep crossing midnight is split between the days), rounded once to
/// the nearest whole minute.</param>
public sealed record SleepDay(DateOnly Date, int TotalMinutes);
