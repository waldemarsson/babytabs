namespace BabyTabs.Domain.Events;

/// <summary>Read-model projection for the Today screen (mvp.md §13, §16).</summary>
/// <param name="LastSleep">The latest sleep event, completed or active; <see langword="null"/> if none.</param>
/// <param name="LastFeed">The latest feed event (bottle or breastfeed), completed or active; <see langword="null"/> if none.</param>
/// <param name="LastDiaper">The latest diaper event; <see langword="null"/> if none.</param>
/// <param name="SuggestedNextBreastSide">The recommended next breastfeeding side, per §8.4; <see langword="null"/> if no prior completed session exists.</param>
/// <param name="DiaperCounts">Today's diaper tallies (§16.4) — always present, zero when nothing logged today.</param>
/// <param name="VitaminD">The requested Stockholm date's vitamin D dose; <see langword="null"/>
/// means no non-deleted dose exists for that date.</param>
public sealed record TodaySummary(
    SleepSummary? LastSleep,
    FeedSummary? LastFeed,
    DiaperSummary? LastDiaper,
    string? SuggestedNextBreastSide,
    DiaperCounts DiaperCounts,
    VitaminDSummary? VitaminD);

/// <summary>Read-model projection of the latest sleep event.</summary>
/// <param name="EventId">The event id for the latest sleep row, used by clients that need to mutate the active session.</param>
/// <param name="IsActive">Whether the sleep session is still ongoing (<c>EndTime</c> is null).</param>
/// <param name="StartedAt">Sleep start timestamp.</param>
/// <param name="EndedAt">Sleep end timestamp, or <see langword="null"/> while active.</param>
/// <param name="DurationMinutes">Elapsed/total minutes; <see langword="null"/> while active (frontend renders live elapsed time from <see cref="StartedAt"/> instead).</param>
public sealed record SleepSummary(Guid? EventId, bool IsActive, DateTimeOffset StartedAt, DateTimeOffset? EndedAt, int? DurationMinutes);

/// <summary>Read-model projection of the latest diaper event.</summary>
/// <param name="DiaperType">One of <c>"pee"</c>, <c>"poop"</c>, <c>"both"</c>, <c>"empty"</c>.</param>
/// <param name="Size">The content amount, or <see langword="null"/> for an empty diaper.</param>
/// <param name="At">When the diaper was changed.</param>
public sealed record DiaperSummary(string DiaperType, DiaperSize? Size, DateTimeOffset At);

/// <summary>Today's diaper tallies (mvp.md §16.4). "Both" increments both <see cref="Pee"/> and
/// <see cref="Poop"/>; <see cref="Empty"/> counts only diapers where neither was true.</summary>
/// <param name="Total">All diaper events logged today.</param>
/// <param name="Pee">Diapers where pee was true (includes "both").</param>
/// <param name="Poop">Diapers where poop was true (includes "both").</param>
/// <param name="Empty">Diapers where neither pee nor poop was true.</param>
public sealed record DiaperCounts(int Total, int Pee, int Poop, int Empty);

/// <summary>Read-model projection of the requested Stockholm date's vitamin D dose. Present only
/// when a non-deleted dose exists on that date (mvp.md §11, vitamin-d-and-home-tiles spec).</summary>
/// <param name="EventId">The event id, so a client can target it for deletion (correction path).</param>
/// <param name="At">When the dose was given.</param>
/// <param name="LoggedByName">Display name of the household member who logged it, when available.</param>
public sealed record VitaminDSummary(Guid EventId, DateTimeOffset At, string? LoggedByName);

/// <summary>Base type for the latest feed event, discriminated by concrete subtype (bottle vs. breastfeed).</summary>
/// <param name="At">When the feed ended, so "last feed" is measured from the end of a session
/// rather than its start; falls back to the start timestamp while the feed is still active.</param>
public abstract record FeedSummary(DateTimeOffset At);

/// <summary>A completed bottle feed.</summary>
/// <param name="At">Feed timestamp (instant event — start and end are the same).</param>
/// <param name="AmountMl">Bottle amount in milliliters.</param>
public sealed record BottleFeedSummary(DateTimeOffset At, int AmountMl) : FeedSummary(At);

/// <summary>A breastfeeding session, completed or active.</summary>
/// <param name="EventId">The event id for this breastfeed session, used by clients that need to
/// switch/finish an active session.</param>
/// <param name="At">When the session ended; falls back to its start timestamp while it is still
/// active (which is every summary the start/switch/pause/resume endpoints return).</param>
/// <param name="IsActive">Whether the session is still ongoing.</param>
/// <param name="LeftMinutes">Total minutes on the left side across closed segments so far.</param>
/// <param name="RightMinutes">Total minutes on the right side across closed segments so far.</param>
/// <param name="CurrentSide">The side the session is on whenever <paramref name="IsActive"/> is
/// <see langword="true"/> — the open segment's side while running, the last closed segment's side
/// while paused; still <see langword="null"/> when not active.</param>
/// <param name="CurrentSideStartedAt">When the currently open segment started, so the frontend can
/// render live elapsed time; <see langword="null"/> while paused or when not active — this is what
/// freezes the client timer during a pause.</param>
/// <param name="IsPaused">Whether the session is active but has no open segment (mvp.md pause/resume).
/// <see langword="false"/> when not active.</param>
public sealed record BreastFeedSummary(
    Guid? EventId,
    DateTimeOffset At,
    bool IsActive,
    int LeftMinutes,
    int RightMinutes,
    string? CurrentSide,
    DateTimeOffset? CurrentSideStartedAt,
    bool IsPaused) : FeedSummary(At);
