namespace BabyTabs.Domain.Events;

/// <summary>
/// Read-model projection of a single logged weight. Carries no time component — <see
/// cref="MeasuredOn"/> is a calendar date, not a timestamp — because the growth screen must never
/// display a time for a weight entry.
/// </summary>
/// <param name="Id">Event id.</param>
/// <param name="MeasuredOn">The calendar date the weight was measured on.</param>
/// <param name="Grams">The measured weight in grams.</param>
/// <param name="Notes">Optional free-text note.</param>
/// <param name="LoggedByName">Display name of the user who logged this weight, when available.</param>
public sealed record WeightRecord(Guid Id, DateOnly MeasuredOn, int Grams, string? Notes, string? LoggedByName);
