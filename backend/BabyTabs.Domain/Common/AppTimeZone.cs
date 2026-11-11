namespace BabyTabs.Domain.Common;

/// <summary>
/// The single calendar timezone BabyTabs resolves days in. The household is two people in Sweden,
/// so "today" means the Stockholm calendar day everywhere — not the UTC day, and not the day of
/// whatever host the process happens to run on.
/// </summary>
/// <remarks>
/// Event instants stay UTC in storage and over the wire; this type only decides which calendar day
/// an instant belongs to, and which UTC instants bound a calendar day.
/// </remarks>
public static class AppTimeZone
{
    /// <summary>The IANA id of the app's calendar zone — the one place this literal appears in backend code.</summary>
    public const string Id = "Europe/Stockholm";

    /// <summary>The resolved zone, looked up once and cached.</summary>
    /// <exception cref="TimeZoneNotFoundException">The host has no timezone database entry for <see cref="Id"/>.</exception>
    public static TimeZoneInfo Zone { get; } = TimeZoneInfo.FindSystemTimeZoneById(Id);

    /// <summary>The Stockholm calendar date an instant falls on.</summary>
    /// <param name="instant">Any instant, in any offset.</param>
    /// <returns>The date shown by a Stockholm wall clock at that instant.</returns>
    public static DateOnly ToAppDate(DateTimeOffset instant) =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(instant, Zone).DateTime);

    /// <summary>
    /// The half-open UTC instant range covering a Stockholm calendar date: callers compare
    /// <c>&gt;= Start &amp;&amp; &lt; End</c>.
    /// </summary>
    /// <param name="date">A Stockholm calendar date.</param>
    /// <returns>Stockholm local midnight and the next Stockholm local midnight, as UTC instants.</returns>
    /// <remarks>
    /// Both bounds are converted independently. A Stockholm day holds 23, 24, or 25 hours, so
    /// deriving the end by adding 24 hours to the start is wrong on both DST transition days.
    /// </remarks>
    public static (DateTimeOffset Start, DateTimeOffset End) DayRange(DateOnly date) =>
        (StartOfDay(date), StartOfDay(date.AddDays(1)));

    /// <summary>
    /// How much of the half-open interval <c>[start, end)</c> falls inside a Stockholm calendar
    /// date — the interval clipped to <see cref="DayRange"/>.
    /// </summary>
    /// <param name="date">A Stockholm calendar date.</param>
    /// <param name="start">Interval start instant.</param>
    /// <param name="end">Interval end instant.</param>
    /// <returns>The overlapping duration; <see cref="TimeSpan.Zero"/> when the interval misses the
    /// day, only touches one of its bounds, or ends before it starts. Never negative.</returns>
    public static TimeSpan OverlapWithDay(DateOnly date, DateTimeOffset start, DateTimeOffset end)
    {
        var (dayStart, dayEnd) = DayRange(date);
        var clippedStart = start > dayStart ? start : dayStart;
        var clippedEnd = end < dayEnd ? end : dayEnd;
        return clippedEnd > clippedStart ? clippedEnd - clippedStart : TimeSpan.Zero;
    }

    /// <summary>
    /// Splits the half-open interval <c>[start, end)</c> at every Stockholm midnight it crosses,
    /// so each part can be counted on the calendar day it actually happened on.
    /// </summary>
    /// <param name="start">Interval start instant.</param>
    /// <param name="end">Interval end instant.</param>
    /// <returns>One entry per Stockholm date the interval overlaps by a non-zero duration, oldest
    /// first; empty when <paramref name="end"/> is not after <paramref name="start"/>.</returns>
    public static IReadOnlyList<(DateOnly Date, TimeSpan Duration)> SplitByDay(DateTimeOffset start, DateTimeOffset end)
    {
        var parts = new List<(DateOnly Date, TimeSpan Duration)>();
        if (end <= start)
        {
            return parts;
        }

        for (var date = ToAppDate(start); date <= ToAppDate(end); date = date.AddDays(1))
        {
            var overlap = OverlapWithDay(date, start, end);
            if (overlap > TimeSpan.Zero)
            {
                parts.Add((date, overlap));
            }
        }

        return parts;
    }

    /// <summary>
    /// Forces the zone lookup so a host without a timezone database fails at startup with a clear
    /// error, rather than serving wrong days or failing on the first request that resolves one.
    /// </summary>
    public static void EnsureAvailable() => _ = Zone;

    private static DateTimeOffset StartOfDay(DateOnly date) =>
        new(TimeZoneInfo.ConvertTimeToUtc(date.ToDateTime(TimeOnly.MinValue), Zone));
}
