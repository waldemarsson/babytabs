namespace BabyTabs.Domain.Events;

/// <summary>One Stockholm calendar day's total completed breastfeeding duration, for the Growth
/// history chart. <see cref="TotalMinutes"/> is zero for a day with no completed breastfeed
/// segments — <see cref="IEventService.GetBreastfeedingHistoryAsync"/> always returns one row per
/// day in the requested range, never a sparse list.</summary>
/// <param name="Date">The Stockholm calendar day this total covers.</param>
/// <param name="TotalMinutes">Sum of the parts of closed breastfeed segments that fall inside
/// <paramref name="Date"/> (a segment crossing midnight is split between the two days), rounded once
/// to the nearest whole minute.</param>
public sealed record BreastfeedingDay(DateOnly Date, int TotalMinutes);
