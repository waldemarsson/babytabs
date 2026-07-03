namespace BabyTabs.Domain.Events;

using BabyTabs.Domain.Common;

/// <summary>Service contract for the event log — Today summary, day timeline, and the per-type
/// write endpoints (added incrementally: diaper in R3, bottle in R4, sleep in R5, breastfeed in
/// R6), all scoped to the caller's household membership.</summary>
public interface IEventService
{
    /// <summary>Computes the Today summary for a baby (mvp.md §16).</summary>
    public Task<Result<TodaySummary>> GetTodayAsync(Guid userId, Guid babyId, CancellationToken ct = default);

    /// <summary>Returns the reverse-chronological event timeline for a UTC calendar day.</summary>
    public Task<Result<IReadOnlyList<EventRecord>>> GetEventsForDateAsync(
        Guid userId,
        Guid babyId,
        DateOnly forDate,
        CancellationToken ct = default);

    /// <summary>Logs a diaper change (mvp.md §10, §15.6). Defaults <paramref name="changedAt"/> to
    /// the server's current time when not supplied.</summary>
    public Task<Result<EventRecord>> LogDiaperAsync(
        Guid userId,
        Guid babyId,
        bool pee,
        bool poop,
        DateTimeOffset? changedAt,
        string? notes,
        CancellationToken ct = default);

    /// <summary>Logs a bottle feed (mvp.md §9.2, §15.5). Defaults <paramref name="fedAt"/> to
    /// the server's current time when not supplied.</summary>
    public Task<Result<EventRecord>> LogBottleAsync(
        Guid userId,
        Guid babyId,
        int amountMl,
        DateTimeOffset? fedAt,
        string? notes,
        CancellationToken ct = default);

    /// <summary>Starts a sleep session (mvp.md §6.1), creating an open sleep event.</summary>
    public Task<Result<EventRecord>> StartSleepAsync(Guid userId, Guid babyId, CancellationToken ct = default);

    /// <summary>Stops an active sleep session by id, setting its end timestamp to server time.</summary>
    public Task<Result<EventRecord>> StopSleepAsync(Guid userId, Guid eventId, CancellationToken ct = default);
}
