namespace BabyTabs.Domain.Events;

using BabyTabs.Domain.Common;

/// <summary>Service contract for the event log — Today summary, day timeline, and the per-type
/// write endpoints (added incrementally: diaper in R3, bottle in R4, sleep in R5, breastfeed in
/// R6), all scoped to the caller's household membership.</summary>
public interface IEventService
{
    /// <summary>Computes the Today summary for a baby (mvp.md §16).</summary>
    /// <param name="userId">The caller, for household authorization.</param>
    /// <param name="babyId">The baby to summarize.</param>
    /// <param name="forDate">
    /// The Stockholm calendar date the day-scoped part of the summary (<c>DiaperCounts</c>) covers.
    /// Callers that also render a timeline should pass the same date they requested from
    /// <see cref="GetEventsForDateAsync"/>, so the count and the rows beneath it can never describe
    /// different days. <see langword="null"/> falls back to the server's own Stockholm today.
    /// </param>
    /// <param name="ct">Cancellation token.</param>
    public Task<Result<TodaySummary>> GetTodayAsync(
        Guid userId,
        Guid babyId,
        DateOnly? forDate = null,
        CancellationToken ct = default);

    /// <summary>Returns the reverse-chronological event timeline for a Stockholm calendar day: every
    /// timeline event overlapping <c>[dayStart, dayEnd)</c>. Instant kinds appear on the day they
    /// happened; a sleep or breastfeed crossing midnight (finished or still running) appears on
    /// every day it overlaps, with <see cref="EventRecord.DayMinutes"/> carrying just that day's
    /// share. Sessions that started more than 24 hours before the day's start are not carried over
    /// onto it.</summary>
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
        DiaperSize? size,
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

    /// <summary>Soft-deletes an event by id (sets <c>DeletedAt</c>), making it disappear from all
    /// read paths.</summary>
    public Task<Result<bool>> DeleteEventAsync(Guid userId, Guid eventId, CancellationToken ct = default);

    /// <summary>Edits mutable event fields by id. Any <see langword="null"/> parameter leaves that
    /// field unchanged; <paramref name="notes"/> explicitly clears when set to
    /// <see cref="string.Empty"/>.</summary>
    /// <remarks><c>segments</c> replaces a completed breastfeed session's segment list wholesale,
    /// and re-derives the event's <c>StartTime</c> from the first segment's <c>StartedAt</c> and its
    /// <c>EndTime</c> from the last segment's <c>EndedAt</c>. The segment list is the only editing
    /// surface for a breastfeed's timing — <c>startTime</c> and <c>endTime</c> stay rejected for
    /// every feed, so the window and the segments it spans can never be moved independently into
    /// disagreement. Legal only for a completed breastfeed: a bottle feed, an active session, and
    /// every non-feed type reject it.</remarks>
    public Task<Result<EventRecord>> EditEventAsync(
        Guid userId,
        Guid eventId,
        DateTimeOffset? startTime,
        DateTimeOffset? endTime,
        string? notes,
        bool? pee,
        bool? poop,
        int? amountMl,
        DateOnly? measuredOn,
        int? grams,
        IReadOnlyList<BreastSegment>? segments,
        CancellationToken ct = default);

    /// <summary>Edits mutable event fields by id, including the size of a diaper's contents.</summary>
    public Task<Result<EventRecord>> EditEventAsync(
        Guid userId,
        Guid eventId,
        DateTimeOffset? startTime,
        DateTimeOffset? endTime,
        string? notes,
        bool? pee,
        bool? poop,
        int? amountMl,
        DateOnly? measuredOn,
        int? grams,
        IReadOnlyList<BreastSegment>? segments,
        DiaperSize? diaperSize,
        CancellationToken ct = default);

    /// <summary>Logs a weight measurement (growth tracking). <paramref name="measuredOn"/> must
    /// fall between the baby's birth date and today (inclusive); <paramref name="grams"/> must
    /// fall within the 200–30000 g validation range.</summary>
    public Task<Result<WeightRecord>> LogWeightAsync(
        Guid userId,
        Guid babyId,
        DateOnly measuredOn,
        int grams,
        string? notes,
        CancellationToken ct = default);

    /// <summary>Returns all non-deleted weights for a baby, ordered oldest first (by
    /// <see cref="BabyEvent.StartTime"/>, then <see cref="BabyEvent.CreatedAt"/>, then
    /// <see cref="BabyEvent.Id"/> to keep the order stable across refetches).</summary>
    public Task<Result<IReadOnlyList<WeightRecord>>> GetWeightsAsync(
        Guid userId,
        Guid babyId,
        CancellationToken ct = default);

    /// <summary>Returns the recommended next breastfeeding side (<c>"left"</c>/<c>"right"</c>),
    /// or <see langword="null"/> when no completed breastfeed sessions exist.</summary>
    public Task<Result<BreastRecommendationResult>> GetBreastRecommendationAsync(
        Guid userId,
        Guid babyId,
        CancellationToken ct = default);

    /// <summary>Starts a breastfeeding session on the requested side.</summary>
    public Task<Result<BreastFeedSummary>> StartBreastAsync(
        Guid userId,
        Guid babyId,
        string side,
        CancellationToken ct = default);

    /// <summary>Switches an active breastfeeding session to the opposite side.</summary>
    public Task<Result<BreastFeedSummary>> SwitchBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default);

    /// <summary>Pauses an active breastfeeding session by closing its open segment; the event
    /// stays active (<c>EndTime</c> remains <see langword="null"/>) so a later resume or finish
    /// still applies. Returns a conflict when the session has no open segment (already paused).</summary>
    public Task<Result<BreastFeedSummary>> PauseBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default);

    /// <summary>Resumes a paused breastfeeding session by appending a new open segment on the same
    /// side as the last closed segment. Returns a conflict when the session already has an open
    /// segment (not paused) or has no segment to resume on.</summary>
    public Task<Result<BreastFeedSummary>> ResumeBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default);

    /// <summary>Finishes an active breastfeeding session, closing its open segment (if any) and
    /// tightening the event's <c>StartTime</c>/<c>EndTime</c> window onto the first and last
    /// segment — so finishing from a paused state leaves no trailing pause inside the window.</summary>
    public Task<Result<EventRecord>> FinishBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default);

    /// <summary>Returns one <see cref="BreastfeedingDay"/> per Stockholm calendar day in the
    /// inclusive range <c>[endDate - (days - 1), endDate]</c>, oldest first. Every day in the range
    /// is present, including days with no completed breastfeed segments (<c>TotalMinutes = 0</c>).
    /// Each segment of a completed session is split at Stockholm midnight and every part counted on
    /// the day it fell on, so a session crossing midnight contributes to both days and its pauses to
    /// neither. Sessions that started up to 24 hours before the range still contribute their
    /// in-range part. Active, deleted, and non-breastfeed feed events never contribute.</summary>
    /// <param name="userId">The caller, for household authorization.</param>
    /// <param name="babyId">The baby to summarize.</param>
    /// <param name="endDate">The last (most recent) Stockholm calendar day in the range.</param>
    /// <param name="days">The number of trailing days to return; the caller validates this against
    /// the endpoint's supported set (7/30/90) before calling.</param>
    /// <param name="ct">Cancellation token.</param>
    public Task<Result<IReadOnlyList<BreastfeedingDay>>> GetBreastfeedingHistoryAsync(
        Guid userId,
        Guid babyId,
        DateOnly endDate,
        int days,
        CancellationToken ct = default);

    /// <summary>Returns one <see cref="SleepDay"/> per Stockholm calendar day in the inclusive
    /// range <c>[endDate - (days - 1), endDate]</c>, oldest first. Every day in the range is
    /// present, including days with no completed sleep (<c>TotalMinutes = 0</c>). Each completed
    /// sleep is split at every Stockholm midnight it crosses and every part counted on the day it
    /// fell on, so an overnight sleep contributes to both days. Sleeps that started up to 24 hours
    /// before the range still contribute their in-range part. Running (unstopped) and deleted
    /// sleeps never contribute.</summary>
    /// <param name="userId">The caller, for household authorization.</param>
    /// <param name="babyId">The baby to summarize.</param>
    /// <param name="endDate">The last (most recent) Stockholm calendar day in the range.</param>
    /// <param name="days">The number of trailing days to return; the caller validates this against
    /// the endpoint's supported set (7/30/90) before calling.</param>
    /// <param name="ct">Cancellation token.</param>
    public Task<Result<IReadOnlyList<SleepDay>>> GetSleepHistoryAsync(
        Guid userId,
        Guid babyId,
        DateOnly endDate,
        int days,
        CancellationToken ct = default);

    /// <summary>Logs the shared once-per-Stockholm-day vitamin D dose (fixed
    /// <see cref="VitaminDData.DailyDrops"/> drops), timestamped at server time. Returns a conflict
    /// when a non-deleted dose already exists for this baby on the current Stockholm date
    /// (<c>AppTimeZone.DayRange(AppTimeZone.ToAppDate(now))</c>) — the same day the diaper counts
    /// use.</summary>
    public Task<Result<EventRecord>> LogVitaminDAsync(Guid userId, Guid babyId, CancellationToken ct = default);
}
