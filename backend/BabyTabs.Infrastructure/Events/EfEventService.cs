namespace BabyTabs.Infrastructure.Events;

using System.Text.Json;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

/// <summary>EF Core-backed implementation of <see cref="IEventService"/>.</summary>
internal sealed class EfEventService(AppDbContext db, TimeProvider timeProvider, ILogger<EfEventService> logger)
    : IEventService
{
    /// <summary>How many recent completed breastfeeds to fetch when only the newest is wanted. This
    /// is tolerance for malformed <c>data</c>, not a lookback window: the query already filters to
    /// breastfeeds in SQL, so unrelated bottle feeds can never consume the budget, and losing the
    /// recommendation would take this many consecutive corrupt rows.</summary>
    private const int BreastRecommendationCandidates = 5;

    /// <summary>Minimum accepted weight, in grams — rejects an obvious typo (e.g. <c>42</c>).
    /// Input validation only; unrelated to the growth chart's y-axis scale (see
    /// <c>weight-chart.ts</c> on the frontend).</summary>
    private const int MinGrams = 200;

    /// <summary>Maximum accepted weight, in grams — rejects an obvious typo (e.g. <c>420000</c>).</summary>
    private const int MaxGrams = 30000;

    /// <summary>How far before a day's start a sleep or breastfeed may have begun and still be
    /// listed on that day (see <see cref="GetEventsForDateAsync"/>,
    /// <see cref="GetBreastfeedingHistoryAsync"/> and <see cref="GetSleepHistoryAsync"/>). A fixed
    /// span on instants, not a calendar-day boundary — it only bounds the index range scan.</summary>
    private static readonly TimeSpan DayOverlapLookback = TimeSpan.FromHours(24);

    /// <inheritdoc />
    public async Task<Result<TodaySummary>> GetTodayAsync(
        Guid userId,
        Guid babyId,
        DateOnly? forDate = null,
        CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        // Four round trips folded into one UNION ALL of single-row subqueries. Each operand is an
        // index seek on IX_Events_BabyId_Type_StartTime, so this costs the same as the cheapest of
        // the four did on its own — the saving is the three eliminated ~36ms network hops. Bottle
        // and breast are fetched separately (each is an ordinary indexed Type match) and the newer
        // of the two is picked in memory below — the UNION ALL guarantees no row order, so "latest
        // feed" can't be assumed from position.
        var latestEvents = await LatestOfTypeQuery(babyId, EventType.Sleep)
            .Concat(LatestOfTypeQuery(babyId, EventType.Bottle))
            .Concat(LatestOfTypeQuery(babyId, EventType.Breast))
            .Concat(LatestOfTypeQuery(babyId, EventType.Diaper))
            .ToListAsync(ct);

        // Likewise for the two remaining reads, now three-wide with vitamin D's date-scoped row
        // (which needs its logger's name, unlike the other two). A UNION ALL guarantees no row
        // order, so the halves are separated by Type — never by position. Diaper counts are
        // order-independent tallies; the breast candidates re-sort themselves in
        // PickLastCompletedBreastData, which is where "newest" is actually decided.
        var appDate = forDate ?? AppTimeZone.ToAppDate(timeProvider.GetUtcNow());
        var supportingEvents = await LastCompletedBreastFeedsQuery(babyId)
            .Concat(DiapersOnDateQuery(babyId, appDate))
            .Concat(VitaminDOnDateQuery(babyId, appDate))
            .ToListAsync(ct);

        var lastCompletedBreastData = PickLastCompletedBreastData(supportingEvents.Where(row => row.Type == EventType.Breast));
        var diaperCounts = ComputeDiaperCounts(supportingEvents.Where(row => row.Type == EventType.Diaper));
        var vitaminDRow = supportingEvents
            .Where(row => row.Type == EventType.VitaminD)
            .OrderByDescending(row => row.StartTime)
            .FirstOrDefault();

        var latestFeedEvent = latestEvents
            .Where(e => e.Type is EventType.Bottle or EventType.Breast)
            .OrderByDescending(e => e.StartTime)
            .FirstOrDefault();

        return new TodaySummary(
            MapSleep(latestEvents.Find(e => e.Type == EventType.Sleep)),
            MapFeed(latestFeedEvent),
            MapDiaper(latestEvents.Find(e => e.Type == EventType.Diaper)),
            BreastRecommendation.Recommend(lastCompletedBreastData),
            diaperCounts,
            vitaminDRow is null ? null : new VitaminDSummary(vitaminDRow.Id, vitaminDRow.StartTime, vitaminDRow.LoggedByName));
    }

    /// <summary>The single most recent non-deleted event of one type, as a composable subquery so
    /// several types can be fetched in one round trip via <see cref="Queryable.Concat"/>.</summary>
    private IQueryable<BabyEvent> LatestOfTypeQuery(Guid babyId, EventType type) => db.Events
        .AsNoTracking()
        .Where(e => e.BabyId == babyId && e.Type == type && e.DeletedAt == null)
        .OrderByDescending(e => e.StartTime)
        .Take(1);

    /// <inheritdoc />
    public async Task<Result<IReadOnlyList<EventRecord>>> GetEventsForDateAsync(
        Guid userId,
        Guid babyId,
        DateOnly forDate,
        CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var (dayStart, dayEnd) = AppTimeZone.DayRange(forDate);

        // Every timeline event overlapping [dayStart, dayEnd): instants that started in the day, plus
        // sleeps and breastfeeds carried over from before midnight that end after it (or are still
        // running). The carry-over is bounded by a fixed lookback rather than an EndTime predicate,
        // so the whole filter stays a StartTime range seek on IX_Events_BabyId_StartTime; a session
        // older than the lookback is deliberately absent from later days, which also keeps an
        // orphaned never-finished breastfeed from showing up on every day after it.
        var lookbackStart = dayStart - DayOverlapLookback;
        var eventsWithLoggedByNames = await (
            from ev in db.Events.AsNoTracking()
            where ev.BabyId == babyId && ev.DeletedAt == null
                && EventTypeSets.TimelineKinds.Contains(ev.Type)
                && ev.StartTime >= lookbackStart && ev.StartTime < dayEnd
                && (ev.StartTime >= dayStart
                    || ((ev.Type == EventType.Sleep || ev.Type == EventType.Breast)
                        && (ev.EndTime == null || ev.EndTime > dayStart)))
            join user in db.Users on ev.CreatedByUserId equals user.Id into users
            from user in users.DefaultIfEmpty()
            orderby ev.StartTime descending
            select new { Event = ev, user.Name })
            .ToListAsync(ct);

        var now = timeProvider.GetUtcNow();
        return eventsWithLoggedByNames
            .Select(e => MapEventRecord(e.Event, now, e.Name))
            .Select(record => record with { DayMinutes = ComputeDayMinutes(record, forDate, now) })
            .ToList();
    }

    /// <summary>A session's minutes inside <paramref name="date"/> — see
    /// <see cref="EventRecord.DayMinutes"/>. Sleep rounds its clipped span once. Breastfeed sums
    /// each side's clipped segments and rounds per side, exactly like
    /// <see cref="BreastfeedDetailRecord.DurationMinutes"/>, so a session wholly inside the day reads
    /// the same on both; pauses between segments count on neither day. Open intervals run to
    /// <paramref name="now"/>, and clipping keeps a day that starts after now at zero.</summary>
    private static int? ComputeDayMinutes(EventRecord record, DateOnly date, DateTimeOffset now) => record.Detail switch
    {
        SleepDetailRecord => (int)Math.Round(AppTimeZone.OverlapWithDay(date, record.StartTime, record.EndTime ?? now).TotalMinutes),
        BreastfeedDetailRecord breast =>
            SideDayMinutes(breast.Segments, "left", date, now) + SideDayMinutes(breast.Segments, "right", date, now),
        _ => null
    };

    private static int SideDayMinutes(IReadOnlyList<BreastSegment> segments, string side, DateOnly date, DateTimeOffset now) =>
        (int)Math.Round(segments
            .Where(s => s.Side == side)
            .Sum(s => AppTimeZone.OverlapWithDay(date, s.StartedAt, s.EndedAt ?? now).TotalMinutes));

    /// <inheritdoc />
    public async Task<Result<EventRecord>> LogDiaperAsync(
        Guid userId,
        Guid babyId,
        bool pee,
        bool poop,
        DiaperSize? size,
        DateTimeOffset? changedAt,
        string? notes,
        CancellationToken ct = default)
    {
        var diaperValidationError = ValidateDiaperData(pee, poop, size);
        if (diaperValidationError is not null)
        {
            return diaperValidationError;
        }

        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out var baby, out var authError))
        {
            return authError;
        }

        if (changedAt is { } at && ValidateWithinBabysDays("changedAt", at, baby.BirthDate) is { } changedAtError)
        {
            return changedAtError;
        }

        var timestamp = changedAt ?? timeProvider.GetUtcNow();
        var diaperEvent = new BabyEvent
        {
            BabyId = babyId,
            Type = EventType.Diaper,
            StartTime = timestamp,
            EndTime = timestamp,
            CreatedByUserId = userId,
            Notes = notes,
            Data = JsonSerializer.Serialize(new DiaperData(pee, poop, size), JsonSerializerOptions.Web)
        };
        _ = db.Events.Add(diaperEvent);
        _ = await db.SaveChangesAsync(ct);

        return await MapEventRecordWithLoggedByNameAsync(diaperEvent, timeProvider.GetUtcNow(), ct);
    }

    /// <inheritdoc />
    public async Task<Result<EventRecord>> LogBottleAsync(
        Guid userId,
        Guid babyId,
        int amountMl,
        DateTimeOffset? fedAt,
        string? notes,
        CancellationToken ct = default)
    {
        if (amountMl <= 0)
        {
            return ValidationException.ForField("amountMl", "amountMl must be greater than 0.");
        }

        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out var baby, out var authError))
        {
            return authError;
        }

        if (fedAt is { } at && ValidateWithinBabysDays("fedAt", at, baby.BirthDate) is { } fedAtError)
        {
            return fedAtError;
        }

        var timestamp = fedAt ?? timeProvider.GetUtcNow();
        var bottleEvent = new BabyEvent
        {
            BabyId = babyId,
            Type = EventType.Bottle,
            StartTime = timestamp,
            EndTime = timestamp,
            CreatedByUserId = userId,
            Notes = notes,
            Data = JsonSerializer.Serialize(new BottleFeedData(amountMl), JsonSerializerOptions.Web)
        };
        _ = db.Events.Add(bottleEvent);
        _ = await db.SaveChangesAsync(ct);

        return await MapEventRecordWithLoggedByNameAsync(bottleEvent, timeProvider.GetUtcNow(), ct);
    }

    /// <inheritdoc />
    public async Task<Result<WeightRecord>> LogWeightAsync(
        Guid userId,
        Guid babyId,
        DateOnly measuredOn,
        int grams,
        string? notes,
        CancellationToken ct = default)
    {
        if (grams is < MinGrams or > MaxGrams)
        {
            return ValidationException.ForField("grams", $"grams must be between {MinGrams} and {MaxGrams}.");
        }

        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out var baby, out var authError))
        {
            return authError;
        }

        var today = AppTimeZone.ToAppDate(timeProvider.GetUtcNow());
        if (measuredOn > today || measuredOn < baby.BirthDate)
        {
            return ValidationException.ForField("measuredOn", "measuredOn must be between the baby's birth date and today.");
        }

        var weightEvent = new BabyEvent
        {
            BabyId = babyId,
            Type = EventType.Weight,
            StartTime = UtcMidnight(measuredOn),
            EndTime = null,
            CreatedByUserId = userId,
            Notes = notes,
            Data = JsonSerializer.Serialize(new WeightData(grams), JsonSerializerOptions.Web)
        };
        _ = db.Events.Add(weightEvent);
        _ = await db.SaveChangesAsync(ct);

        return await MapWeightRecordWithLoggedByNameAsync(weightEvent, ct);
    }

    /// <inheritdoc />
    public async Task<Result<IReadOnlyList<WeightRecord>>> GetWeightsAsync(Guid userId, Guid babyId, CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var weightsWithLoggedByNames = await (
            from ev in db.Events.AsNoTracking()
            where ev.BabyId == babyId && ev.Type == EventType.Weight && ev.DeletedAt == null
            join user in db.Users on ev.CreatedByUserId equals user.Id into users
            from user in users.DefaultIfEmpty()
            orderby ev.StartTime, ev.CreatedAt, ev.Id
            select new { Event = ev, user.Name })
            .ToListAsync(ct);

        return weightsWithLoggedByNames
            .Select(e => MapWeightRecord(e.Event, e.Name))
            .ToList();
    }

    /// <inheritdoc />
    public async Task<Result<EventRecord>> StartSleepAsync(Guid userId, Guid babyId, CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var startedAt = timeProvider.GetUtcNow();
        var sleepEvent = new BabyEvent
        {
            BabyId = babyId,
            Type = EventType.Sleep,
            StartTime = startedAt,
            CreatedByUserId = userId,
            Data = "{}"
        };
        _ = db.Events.Add(sleepEvent);

        try
        {
            _ = await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException exception) when (IsActiveSleepUniqueViolation(exception))
        {
            return new ConflictException("An active sleep session already exists for this baby.");
        }

        return await MapEventRecordWithLoggedByNameAsync(sleepEvent, timeProvider.GetUtcNow(), ct);
    }

    /// <inheritdoc />
    public async Task<Result<EventRecord>> StopSleepAsync(Guid userId, Guid eventId, CancellationToken ct = default)
    {
        var sleepEvent = await db.Events.SingleOrDefaultAsync(ev => ev.Id == eventId && ev.DeletedAt == null, ct);
        if (sleepEvent is null)
        {
            return new NotFoundException($"Sleep event '{eventId}' was not found.");
        }

        var authorized = await ResolveAuthorizedBabyAsync(userId, sleepEvent.BabyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        if (sleepEvent.Type != EventType.Sleep)
        {
            return new NotFoundException($"Sleep event '{eventId}' was not found.");
        }

        if (sleepEvent.EndTime is not null)
        {
            return new ConflictException("Sleep session is already stopped.");
        }

        var endedAt = timeProvider.GetUtcNow();
        db.Entry(sleepEvent).Property(ev => ev.EndTime).CurrentValue = endedAt;
        db.Entry(sleepEvent).Property(ev => ev.UpdatedAt).CurrentValue = endedAt;
        _ = await db.SaveChangesAsync(ct);

        return await MapEventRecordWithLoggedByNameAsync(sleepEvent, timeProvider.GetUtcNow(), ct);
    }

    /// <inheritdoc />
    public async Task<Result<bool>> DeleteEventAsync(Guid userId, Guid eventId, CancellationToken ct = default)
    {
        var existingEvent = await db.Events.SingleOrDefaultAsync(ev => ev.Id == eventId && ev.DeletedAt == null, ct);
        if (existingEvent is null)
        {
            return new NotFoundException($"Event '{eventId}' was not found.");
        }

        var authorized = await ResolveAuthorizedBabyAsync(userId, existingEvent.BabyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var deletedAt = timeProvider.GetUtcNow();
        db.Entry(existingEvent).Property(ev => ev.DeletedAt).CurrentValue = deletedAt;
        db.Entry(existingEvent).Property(ev => ev.UpdatedAt).CurrentValue = deletedAt;
        _ = await db.SaveChangesAsync(ct);

        return true;
    }

    /// <inheritdoc />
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
        CancellationToken ct = default) =>
        EditEventAsync(
            userId,
            eventId,
            startTime,
            endTime,
            notes,
            pee,
            poop,
            amountMl,
            measuredOn,
            grams,
            segments,
            diaperSize: null,
            ct);

    /// <inheritdoc />
    public async Task<Result<EventRecord>> EditEventAsync(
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
        CancellationToken ct = default)
    {
        var existingEvent = await db.Events.SingleOrDefaultAsync(ev => ev.Id == eventId && ev.DeletedAt == null, ct);
        if (existingEvent is null)
        {
            return new NotFoundException($"Event '{eventId}' was not found.");
        }

        var authorized = await ResolveAuthorizedBabyAsync(userId, existingEvent.BabyId, ct);
        if (!authorized.TryGetValue(out var baby, out var authError))
        {
            return authError;
        }

        var illegalField = FindIllegalField(
            existingEvent.Type,
            startTime,
            endTime,
            pee,
            poop,
            diaperSize,
            amountMl,
            measuredOn,
            grams,
            segments);
        if (illegalField is not null)
        {
            return ValidationException.ForField(
                illegalField,
                $"{illegalField} is not editable for {existingEvent.Type.ToString().ToLowerInvariant()} events.");
        }

        if (existingEvent.Type == EventType.Bottle)
        {
            if (amountMl is <= 0)
            {
                return ValidationException.ForField("amountMl", "amountMl must be greater than 0.");
            }

            if (amountMl.HasValue)
            {
                db.Entry(existingEvent).Property(ev => ev.Data).CurrentValue =
                    JsonSerializer.Serialize(new BottleFeedData(amountMl.Value), JsonSerializerOptions.Web);
            }
        }

        if (existingEvent.Type == EventType.Breast && segments is not null)
        {
            if (existingEvent.EndTime is null)
            {
                return ValidationException.ForField(
                    "segments",
                    "Active breastfeed sessions must be finished before their segments can be edited.");
            }

            var segmentError = ValidateSegments(segments, baby.BirthDate, timeProvider.GetUtcNow());
            if (segmentError is not null)
            {
                return segmentError;
            }

            var currentData = EventDataParsing.TryDeserialize<BreastFeedData>(existingEvent.Data, logger)
                ?? new BreastFeedData([]);
            db.Entry(existingEvent).Property(ev => ev.Data).CurrentValue =
                JsonSerializer.Serialize(currentData with { Segments = segments }, JsonSerializerOptions.Web);

            // The window is derived, never edited directly: startTime/endTime stay illegal for
            // feeds, so these two assignments are the only way a breastfeed's boundaries move —
            // and they can only ever land on a boundary the caller's own segments describe.
            db.Entry(existingEvent).Property(ev => ev.StartTime).CurrentValue = segments[0].StartedAt;
            db.Entry(existingEvent).Property(ev => ev.EndTime).CurrentValue = segments[^1].EndedAt;
        }

        if (existingEvent.Type == EventType.Diaper && (pee.HasValue || poop.HasValue || diaperSize.HasValue))
        {
            var currentData = EventDataParsing.TryDeserialize<DiaperData>(existingEvent.Data, logger) ?? new DiaperData(false, false);
            var updatedPee = pee ?? currentData.Pee;
            var updatedPoop = poop ?? currentData.Poop;
            if (!updatedPee && !updatedPoop && diaperSize.HasValue)
            {
                return ValidationException.ForField("size", "size must be omitted for an empty diaper.");
            }

            var updatedData = currentData with
            {
                Pee = updatedPee,
                Poop = updatedPoop,
                Size = !updatedPee && !updatedPoop
                    ? null
                    : diaperSize ?? ResolveDiaperSize(currentData)
            };

            var diaperValidationError = ValidateDiaperData(
                updatedData.Pee,
                updatedData.Poop,
                updatedData.Size);
            if (diaperValidationError is not null)
            {
                return diaperValidationError;
            }

            db.Entry(existingEvent).Property(ev => ev.Data).CurrentValue = JsonSerializer.Serialize(updatedData, JsonSerializerOptions.Web);
        }

        if (existingEvent.Type == EventType.Sleep)
        {
            if (existingEvent.EndTime is null && endTime.HasValue)
            {
                return ValidationException.ForField("endTime", "Active sleep sessions must be stopped via stop sleep.");
            }

            if (startTime > timeProvider.GetUtcNow())
            {
                return ValidationException.ForField("startTime", "startTime must not be in the future.");
            }

            // Only the bounds being set are checked, so editing the notes of an older row that
            // predates this rule still works.
            if (startTime is { } newStart && ValidateWithinBabysDays("startTime", newStart, baby.BirthDate) is { } startError)
            {
                return startError;
            }

            if (endTime is { } newEnd && ValidateWithinBabysDays("endTime", newEnd, baby.BirthDate) is { } endError)
            {
                return endError;
            }

            var effectiveStart = startTime ?? existingEvent.StartTime;
            var effectiveEnd = endTime ?? existingEvent.EndTime;
            if (effectiveEnd is not null && effectiveEnd.Value < effectiveStart)
            {
                return ValidationException.ForField("endTime", "endTime must be greater than or equal to startTime.");
            }

            if (startTime.HasValue)
            {
                db.Entry(existingEvent).Property(ev => ev.StartTime).CurrentValue = startTime.Value;
            }

            if (endTime.HasValue)
            {
                db.Entry(existingEvent).Property(ev => ev.EndTime).CurrentValue = endTime.Value;
            }
        }

        if (existingEvent.Type == EventType.Weight)
        {
            var currentData = EventDataParsing.TryDeserialize<WeightData>(existingEvent.Data, logger) ?? new WeightData(0);
            var effectiveGrams = grams ?? currentData.Grams;
            if (effectiveGrams is < MinGrams or > MaxGrams)
            {
                return ValidationException.ForField("grams", $"grams must be between {MinGrams} and {MaxGrams}.");
            }

            if (measuredOn.HasValue)
            {
                var today = AppTimeZone.ToAppDate(timeProvider.GetUtcNow());
                if (measuredOn.Value > today || measuredOn.Value < baby.BirthDate)
                {
                    return ValidationException.ForField("measuredOn", "measuredOn must be between the baby's birth date and today.");
                }
            }

            if (grams.HasValue)
            {
                db.Entry(existingEvent).Property(ev => ev.Data).CurrentValue =
                    JsonSerializer.Serialize(new WeightData(grams.Value), JsonSerializerOptions.Web);
            }

            if (measuredOn.HasValue)
            {
                db.Entry(existingEvent).Property(ev => ev.StartTime).CurrentValue = UtcMidnight(measuredOn.Value);
            }
        }

        if (notes is not null)
        {
            db.Entry(existingEvent).Property(ev => ev.Notes).CurrentValue = notes;
        }

        var updatedAt = timeProvider.GetUtcNow();
        db.Entry(existingEvent).Property(ev => ev.UpdatedAt).CurrentValue = updatedAt;
        _ = await db.SaveChangesAsync(ct);

        return await MapEventRecordWithLoggedByNameAsync(existingEvent, timeProvider.GetUtcNow(), ct);
    }

    /// <inheritdoc />
    public async Task<Result<BreastRecommendationResult>> GetBreastRecommendationAsync(
        Guid userId,
        Guid babyId,
        CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var lastCompletedBreastData = await GetLastCompletedBreastDataAsync(babyId, ct);
        return new BreastRecommendationResult(BreastRecommendation.Recommend(lastCompletedBreastData));
    }

    /// <inheritdoc />
    public async Task<Result<BreastFeedSummary>> StartBreastAsync(
        Guid userId,
        Guid babyId,
        string side,
        CancellationToken ct = default)
    {
        if (!IsBreastSide(side))
        {
            return ValidationException.ForField("side", "side must be 'left' or 'right'.");
        }

        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        // Only the baby's latest breastfeed counts as running: that is the session the Today card
        // offers to switch, pause and finish. An older never-finished row superseded by a later
        // session is shown nowhere, so letting it block every new start would be a dead end.
        var latestBreastfeed = await LatestOfTypeQuery(babyId, EventType.Breast).SingleOrDefaultAsync(ct);
        if (latestBreastfeed is { EndTime: null })
        {
            return new ConflictException("A breastfeed is already running for this baby; finish it first.");
        }

        var startedAt = timeProvider.GetUtcNow();
        var recommendedSide = BreastRecommendation.Recommend(await GetLastCompletedBreastDataAsync(babyId, ct));
        var breastData = new BreastFeedData(
        [
            new BreastSegment(side, startedAt)
        ],
            recommendedSide);

        var breastEvent = new BabyEvent
        {
            BabyId = babyId,
            Type = EventType.Breast,
            StartTime = startedAt,
            CreatedByUserId = userId,
            Data = JsonSerializer.Serialize(breastData, JsonSerializerOptions.Web)
        };
        _ = db.Events.Add(breastEvent);
        _ = await db.SaveChangesAsync(ct);

        return MapBreastFeedSummary(breastEvent, breastData);
    }

    /// <inheritdoc />
    public async Task<Result<BreastFeedSummary>> SwitchBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default)
    {
        var breastEventResult = await ResolveActiveBreastEventAsync(userId, eventId, ct);
        if (!breastEventResult.TryGetValue(out var resolved, out var error))
        {
            return error;
        }

        var switchedAt = timeProvider.GetUtcNow();
        var currentSegmentIndex = FindOpenSegmentIndex(resolved.Data.Segments);
        if (currentSegmentIndex is null)
        {
            return new ConflictException("Breastfeed session has no active segment to switch.");
        }

        var currentSegment = resolved.Data.Segments[currentSegmentIndex.Value];
        var nextSide = currentSegment.Side switch
        {
            "left" => "right",
            "right" => "left",
            _ => null
        };
        if (nextSide is null)
        {
            return new ConflictException("Breastfeed session has an invalid current side.");
        }

        var updatedSegments = resolved.Data.Segments.ToList();
        updatedSegments[currentSegmentIndex.Value] = currentSegment with { EndedAt = switchedAt };
        updatedSegments.Add(new BreastSegment(nextSide, switchedAt));

        var updatedData = resolved.Data with { Segments = updatedSegments };
        db.Entry(resolved.Event).Property(ev => ev.Data).CurrentValue = JsonSerializer.Serialize(updatedData, JsonSerializerOptions.Web);
        db.Entry(resolved.Event).Property(ev => ev.UpdatedAt).CurrentValue = switchedAt;
        _ = await db.SaveChangesAsync(ct);

        return MapBreastFeedSummary(resolved.Event, updatedData);
    }

    /// <inheritdoc />
    public async Task<Result<BreastFeedSummary>> PauseBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default)
    {
        var breastEventResult = await ResolveActiveBreastEventAsync(userId, eventId, ct);
        if (!breastEventResult.TryGetValue(out var resolved, out var error))
        {
            return error;
        }

        var currentSegmentIndex = FindOpenSegmentIndex(resolved.Data.Segments);
        if (currentSegmentIndex is null)
        {
            return resolved.Data.Segments.Count == 0
                ? new ConflictException("Breastfeed session has no segments to pause.")
                : new ConflictException("Breastfeed session is already paused.");
        }

        var pausedAt = timeProvider.GetUtcNow();
        var currentSegment = resolved.Data.Segments[currentSegmentIndex.Value];
        var updatedSegments = resolved.Data.Segments.ToList();
        updatedSegments[currentSegmentIndex.Value] = currentSegment with { EndedAt = pausedAt };
        var updatedData = resolved.Data with { Segments = updatedSegments };

        db.Entry(resolved.Event).Property(ev => ev.Data).CurrentValue = JsonSerializer.Serialize(updatedData, JsonSerializerOptions.Web);
        db.Entry(resolved.Event).Property(ev => ev.UpdatedAt).CurrentValue = pausedAt;
        _ = await db.SaveChangesAsync(ct);

        return MapBreastFeedSummary(resolved.Event, updatedData);
    }

    /// <inheritdoc />
    public async Task<Result<BreastFeedSummary>> ResumeBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default)
    {
        var breastEventResult = await ResolveActiveBreastEventAsync(userId, eventId, ct);
        if (!breastEventResult.TryGetValue(out var resolved, out var error))
        {
            return error;
        }

        var hasOpenSegment = resolved.Data.Segments.Any(segment => segment.EndedAt is null);
        if (hasOpenSegment)
        {
            return new ConflictException("Breastfeed session is not paused.");
        }

        var segments = resolved.Data.Segments;
        var lastSegment = segments.Count > 0 ? segments[^1] : null;
        if (lastSegment is null)
        {
            return new ConflictException("Breastfeed session has no segment to resume.");
        }

        var resumedAt = timeProvider.GetUtcNow();
        var updatedSegments = resolved.Data.Segments.ToList();
        updatedSegments.Add(new BreastSegment(lastSegment.Side, resumedAt));
        var updatedData = resolved.Data with { Segments = updatedSegments };

        db.Entry(resolved.Event).Property(ev => ev.Data).CurrentValue = JsonSerializer.Serialize(updatedData, JsonSerializerOptions.Web);
        db.Entry(resolved.Event).Property(ev => ev.UpdatedAt).CurrentValue = resumedAt;
        _ = await db.SaveChangesAsync(ct);

        return MapBreastFeedSummary(resolved.Event, updatedData);
    }

    /// <inheritdoc />
    public async Task<Result<EventRecord>> FinishBreastAsync(Guid userId, Guid eventId, CancellationToken ct = default)
    {
        var breastEventResult = await ResolveActiveBreastEventAsync(userId, eventId, ct);
        if (!breastEventResult.TryGetValue(out var resolved, out var error))
        {
            return error;
        }

        var endedAt = timeProvider.GetUtcNow();
        var currentSegmentIndex = FindOpenSegmentIndex(resolved.Data.Segments);

        // A paused session (by definition) has no open segment; finishing from a paused state is
        // valid — it simply closes the window without closing a segment that isn't open.
        var updatedData = resolved.Data;
        if (currentSegmentIndex is not null)
        {
            var currentSegment = resolved.Data.Segments[currentSegmentIndex.Value];
            var updatedSegments = resolved.Data.Segments.ToList();
            updatedSegments[currentSegmentIndex.Value] = currentSegment with { EndedAt = endedAt };
            updatedData = resolved.Data with { Segments = updatedSegments };
        }

        // Shrink the window onto the segments rather than onto the clock, the same way the segment
        // editor re-derives both bounds: finishing from a paused state would otherwise leave the
        // pause as padding after the last segment, and a session read as 20:00-20:30 while only
        // 20:00-20:25 was ever a feed. With an open segment just closed at `endedAt` the trim is a
        // no-op on the end; the start only ever moves for data that reached here already untidy.
        var (startTime, endTime) = updatedData.Segments.Count > 0
            ? (updatedData.Segments[0].StartedAt, updatedData.Segments[^1].EndedAt ?? endedAt)
            : (resolved.Event.StartTime, endedAt);

        db.Entry(resolved.Event).Property(ev => ev.Data).CurrentValue = JsonSerializer.Serialize(updatedData, JsonSerializerOptions.Web);
        db.Entry(resolved.Event).Property(ev => ev.StartTime).CurrentValue = startTime;
        db.Entry(resolved.Event).Property(ev => ev.EndTime).CurrentValue = endTime;
        db.Entry(resolved.Event).Property(ev => ev.UpdatedAt).CurrentValue = endedAt;
        _ = await db.SaveChangesAsync(ct);

        return await MapEventRecordWithLoggedByNameAsync(resolved.Event, timeProvider.GetUtcNow(), ct);
    }

    /// <inheritdoc />
    public async Task<Result<IReadOnlyList<BreastfeedingDay>>> GetBreastfeedingHistoryAsync(
        Guid userId,
        Guid babyId,
        DateOnly endDate,
        int days,
        CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var startDate = endDate.AddDays(-(days - 1));
        var (rangeStart, _) = AppTimeZone.DayRange(startDate);
        var (_, rangeEnd) = AppTimeZone.DayRange(endDate);

        // One bounded range query: completed (EndTime set), non-deleted breastfeeds whose event
        // started within the requested window — or up to the shared lookback before it, so a
        // session that crossed into the window's first day still contributes that day's share.
        // The Type column is the sole discriminator — no JSON extraction needed to tell breast
        // feeds from bottle feeds.
        var lookbackStart = rangeStart - DayOverlapLookback;
        var rows = await db.Events
            .AsNoTracking()
            .Where(e => e.BabyId == babyId && e.Type == EventType.Breast && e.EndTime != null && e.DeletedAt == null
                && e.StartTime >= lookbackStart && e.StartTime < rangeEnd)
            .Select(e => new SupportingEventRow { Id = e.Id, Type = e.Type, StartTime = e.StartTime, Data = e.Data, LoggedByName = null })
            .ToListAsync(ct);

        // Raw (unrounded) minutes per Stockholm day. Each closed segment is split at every Stockholm
        // midnight it crosses and each part counted on its own day (pauses between segments are not
        // segments, so they count nowhere). Parts are summed across sessions before rounding once
        // per day — rounding per-session first and summing the rounded values would drift the daily
        // total away from the sum of actual segment durations. Parts outside the window are dropped
        // by the per-day read below.
        var rawMinutesByDate = new Dictionary<DateOnly, double>();
        foreach (var row in rows)
        {
            var data = EventDataParsing.TryDeserialize<BreastFeedData>(row.Data, logger);
            if (data is null)
            {
                continue;
            }

            foreach (var (day, duration) in ClosedSegmentMinutesByDay(data.Segments))
            {
                rawMinutesByDate[day] = rawMinutesByDate.GetValueOrDefault(day) + duration.TotalMinutes;
            }
        }

        var history = new List<BreastfeedingDay>(days);
        for (var date = startDate; date <= endDate; date = date.AddDays(1))
        {
            var rawMinutes = rawMinutesByDate.GetValueOrDefault(date);
            history.Add(new BreastfeedingDay(date, (int)Math.Round(rawMinutes)));
        }

        return history;
    }

    /// <inheritdoc />
    public async Task<Result<IReadOnlyList<SleepDay>>> GetSleepHistoryAsync(
        Guid userId,
        Guid babyId,
        DateOnly endDate,
        int days,
        CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var startDate = endDate.AddDays(-(days - 1));
        var (rangeStart, _) = AppTimeZone.DayRange(startDate);
        var (_, rangeEnd) = AppTimeZone.DayRange(endDate);

        // One bounded range query: completed (EndTime set), non-deleted sleeps that started within
        // the requested window — or up to the shared lookback before it, so an overnight sleep that
        // crossed into the window's first day still contributes that day's share. A sleep's window
        // is its whole duration, so only the two instants are read; the "{}" payload is not.
        var lookbackStart = rangeStart - DayOverlapLookback;
        var sleeps = await db.Events
            .AsNoTracking()
            .Where(e => e.BabyId == babyId && e.Type == EventType.Sleep && e.EndTime != null && e.DeletedAt == null
                && e.StartTime >= lookbackStart && e.StartTime < rangeEnd)
            .Select(e => new { e.StartTime, EndTime = e.EndTime!.Value })
            .ToListAsync(ct);

        // Raw (unrounded) minutes per Stockholm day, split at every Stockholm midnight a sleep
        // crosses and summed across sleeps before rounding once per day — the same rule as
        // GetBreastfeedingHistoryAsync. Parts outside the window are dropped by the per-day read below.
        var rawMinutesByDate = new Dictionary<DateOnly, double>();
        foreach (var sleep in sleeps)
        {
            foreach (var (day, duration) in AppTimeZone.SplitByDay(sleep.StartTime, sleep.EndTime))
            {
                rawMinutesByDate[day] = rawMinutesByDate.GetValueOrDefault(day) + duration.TotalMinutes;
            }
        }

        var history = new List<SleepDay>(days);
        for (var date = startDate; date <= endDate; date = date.AddDays(1))
        {
            var rawMinutes = rawMinutesByDate.GetValueOrDefault(date);
            history.Add(new SleepDay(date, (int)Math.Round(rawMinutes)));
        }

        return history;
    }

    /// <inheritdoc />
    public async Task<Result<EventRecord>> LogVitaminDAsync(Guid userId, Guid babyId, CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var now = timeProvider.GetUtcNow();
        var appDate = AppTimeZone.ToAppDate(now);
        var (dayStart, dayEnd) = AppTimeZone.DayRange(appDate);
        var hasNonDeletedDoseToday = await db.Events
            .AsNoTracking()
            .AnyAsync(
                e => e.BabyId == babyId && e.Type == EventType.VitaminD && e.DeletedAt == null
                    && e.StartTime >= dayStart && e.StartTime < dayEnd,
                ct);
        if (hasNonDeletedDoseToday)
        {
            return new ConflictException("A vitamin D dose has already been logged for this baby today.");
        }

        var vitaminDEvent = new BabyEvent
        {
            BabyId = babyId,
            Type = EventType.VitaminD,
            StartTime = now,
            EndTime = now,
            CreatedByUserId = userId,
            Data = JsonSerializer.Serialize(new VitaminDData(VitaminDData.DailyDrops), JsonSerializerOptions.Web)
        };
        _ = db.Events.Add(vitaminDEvent);
        db.Entry(vitaminDEvent).Property("EventDate").CurrentValue =
            appDate.ToString("O", System.Globalization.CultureInfo.InvariantCulture);

        try
        {
            _ = await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException ex) when (SqliteConstraintErrors.IsUniqueViolation(
            ex,
            "Events.BabyId, Events.Type, Events.EventDate"))
        {
            return new ConflictException("A vitamin D dose has already been logged for this baby today.");
        }

        return await MapEventRecordWithLoggedByNameAsync(vitaminDEvent, timeProvider.GetUtcNow(), ct);
    }

    /// <summary>Index of the last segment whose <see cref="BreastSegment.EndedAt"/> is still
    /// <see langword="null"/> — the currently-open segment — or <see langword="null"/> when no
    /// segment is open (the session is paused, or has no segments at all).</summary>
    private static int? FindOpenSegmentIndex(IReadOnlyList<BreastSegment> segments) => segments
        .Select((segment, index) => new { segment, index })
        .LastOrDefault(item => item.segment.EndedAt is null)?.index;

    /// <summary>UTC midnight on <paramref name="date"/> — where a weight's <c>StartTime</c> is
    /// anchored, since a weight has no time-of-day component (AC1, AC15).</summary>
    /// <remarks>A storage sentinel, not a day boundary. Weights are written and read back through
    /// this exact encoding, so pointing it at <see cref="AppTimeZone"/> would shift every stored
    /// weight date by a day. Day boundaries come from <see cref="AppTimeZone.DayRange"/>.</remarks>
    private static DateTimeOffset UtcMidnight(DateOnly date) => new(date.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);

    /// <summary>Row shape shared by every subquery folded into <c>GetTodayAsync</c>'s second UNION
    /// ALL (breastfeeds, this date's diapers, this date's vitamin D dose) — plain scalars, not the
    /// <see cref="BabyEvent"/> entity itself, because projecting an entity as a nested property
    /// forces EF Core to evaluate that operand's <c>Select</c> client-side, which then fails to
    /// translate the surrounding <see cref="Queryable.Concat"/> into one UNION ALL. Only the
    /// vitamin D subquery ever populates <see cref="LoggedByName"/> — the other two supply a
    /// constant <see langword="null"/> so all three project the same shape.</summary>
    /// <remarks>Projected via object-initializer syntax (<c>new SupportingEventRow { ... }</c>),
    /// never a positional constructor call — EF Core's query translator cannot fold a constructor
    /// invocation into a <see cref="Queryable.Concat"/> operand ("Unable to translate set operation
    /// after client projection has been applied"), but a member-init expression translates fine.</remarks>
    private sealed record SupportingEventRow
    {
        public required Guid Id { get; init; }
        public required EventType Type { get; init; }
        public required DateTimeOffset StartTime { get; init; }
        public required string Data { get; init; }
        public string? LoggedByName { get; init; }
    }

    /// <summary>One Stockholm day's non-deleted diaper events, as a composable subquery.</summary>
    private IQueryable<SupportingEventRow> DiapersOnDateQuery(Guid babyId, DateOnly date)
    {
        var (dayStart, dayEnd) = AppTimeZone.DayRange(date);

        return db.Events
            .AsNoTracking()
            .Where(e => e.BabyId == babyId && e.Type == EventType.Diaper && e.DeletedAt == null
                && e.StartTime >= dayStart && e.StartTime < dayEnd)
            .Select(e => new SupportingEventRow { Id = e.Id, Type = e.Type, StartTime = e.StartTime, Data = e.Data, LoggedByName = null });
    }

    /// <summary>This Stockholm day's non-deleted vitamin D dose (at most one, by the conflict check
    /// in <see cref="LogVitaminDAsync"/>), joined with its logger's name — as a composable subquery
    /// so it folds into the same round trip as the other Today supporting reads.</summary>
    private IQueryable<SupportingEventRow> VitaminDOnDateQuery(Guid babyId, DateOnly date)
    {
        var (dayStart, dayEnd) = AppTimeZone.DayRange(date);

        return (
            from ev in db.Events.AsNoTracking()
            where ev.BabyId == babyId && ev.Type == EventType.VitaminD && ev.DeletedAt == null
                && ev.StartTime >= dayStart && ev.StartTime < dayEnd
            join user in db.Users on ev.CreatedByUserId equals user.Id into users
            from user in users.DefaultIfEmpty()
            orderby ev.StartTime descending
            select new SupportingEventRow { Id = ev.Id, Type = ev.Type, StartTime = ev.StartTime, Data = ev.Data, LoggedByName = user.Name })
            .Take(1);
    }

    private DiaperCounts ComputeDiaperCounts(IEnumerable<SupportingEventRow> diaperEvents)
    {
        var total = 0;
        var pee = 0;
        var poop = 0;
        var empty = 0;
        foreach (var diaperEvent in diaperEvents)
        {
            total++;
            var data = EventDataParsing.TryDeserialize<DiaperData>(diaperEvent.Data, logger) ?? new DiaperData(false, false);
            if (data.Pee)
            {
                pee++;
            }

            if (data.Poop)
            {
                poop++;
            }

            if (!data.Pee && !data.Poop)
            {
                empty++;
            }
        }

        return new DiaperCounts(total, pee, poop, empty);
    }

    /// <summary>Resolves the baby and the caller's membership in one round trip — this runs on every
    /// <see cref="IEventService"/> method, so the correlated EXISTS is worth more than the two
    /// separate queries it replaces. Membership is still evaluated after existence so a baby the
    /// caller cannot see reports 404 before 403, unchanged.</summary>
    private async Task<Result<Baby>> ResolveAuthorizedBabyAsync(Guid userId, Guid babyId, CancellationToken ct)
    {
        var resolved = await db.Babies
            .AsNoTracking()
            .Where(existing => existing.Id == babyId)
            .Select(existing => new
            {
                Baby = existing,
                IsMember = db.HouseholdMembers
                    .Any(member => member.UserId == userId && member.HouseholdId == existing.HouseholdId)
            })
            .SingleOrDefaultAsync(ct);

        if (resolved is null)
        {
            return new NotFoundException($"Baby '{babyId}' was not found.");
        }

        if (!resolved.IsMember)
        {
            return new ForbiddenException("You are not a member of this baby's household.");
        }

        return resolved.Baby;
    }

    private static SleepSummary? MapSleep(BabyEvent? sleepEvent)
    {
        if (sleepEvent is null)
        {
            return null;
        }

        var isActive = sleepEvent.EndTime is null;
        var durationMinutes = isActive
            ? (int?)null
            : (int)Math.Round((sleepEvent.EndTime!.Value - sleepEvent.StartTime).TotalMinutes);
        return new SleepSummary(sleepEvent.Id, isActive, sleepEvent.StartTime, sleepEvent.EndTime, durationMinutes);
    }

    private DiaperSummary? MapDiaper(BabyEvent? diaperEvent)
    {
        if (diaperEvent is null)
        {
            return null;
        }

        var data = EventDataParsing.TryDeserialize<DiaperData>(diaperEvent.Data, logger) ?? new DiaperData(false, false);
        return new DiaperSummary(DiaperTypeLabel(data), ResolveDiaperSize(data), diaperEvent.StartTime);
    }

    private FeedSummary? MapFeed(BabyEvent? feedEvent)
    {
        if (feedEvent is null)
        {
            return null;
        }

        if (feedEvent.Type == EventType.Bottle)
        {
            var bottle = EventDataParsing.TryDeserialize<BottleFeedData>(feedEvent.Data, logger);
            return bottle is null ? null : new BottleFeedSummary(FeedSummaryAt(feedEvent), bottle.AmountMl);
        }

        var breast = EventDataParsing.TryDeserialize<BreastFeedData>(feedEvent.Data, logger);
        return breast is null ? null : MapBreastFeedSummary(feedEvent, breast);
    }

    /// <summary>When a feed summary reports it happened: the moment it <em>ended</em>, so the Today
    /// card's "last feed" counts from the end of a 40-minute breastfeed rather than its start. Falls
    /// back to the start while the session is still running — every summary the breast
    /// start/switch/pause/resume endpoints return is active, so those are unaffected. Bottles store
    /// <c>EndTime == StartTime</c>, so they read the same either way.</summary>
    private static DateTimeOffset FeedSummaryAt(BabyEvent feedEvent) =>
        feedEvent.EndTime ?? feedEvent.StartTime;

    private static BreastFeedSummary MapBreastFeedSummary(BabyEvent feedEvent, BreastFeedData data)
    {
        var isActive = feedEvent.EndTime is null;
        // While running, the open segment carries both the side and its start time. While paused
        // (active, but no open segment), the last segment still tells us which side the session is
        // on, but there's no start time to report — that null is what freezes the client timer.
        var openSegment = isActive ? data.Segments.LastOrDefault(s => s.EndedAt is null) : null;
        var isPaused = isActive && openSegment is null && data.Segments.Count > 0;
        var currentSideSegment = openSegment
            ?? (isActive && data.Segments.Count > 0 ? data.Segments[^1] : null);

        return new BreastFeedSummary(
            feedEvent.Id,
            FeedSummaryAt(feedEvent),
            isActive,
            ClosedSegmentMinutes(data.Segments, "left"),
            ClosedSegmentMinutes(data.Segments, "right"),
            currentSideSegment?.Side,
            openSegment?.StartedAt,
            isPaused);
    }

    /// <summary>The most recent completed breastfeeds, as a composable subquery. Filtered by the
    /// ordinary indexed <c>Type</c> column — no JSON extraction needed to isolate breast from
    /// bottle feeds — and still bounded to a handful of candidates rather than over-fetching recent
    /// feeds of any kind: that older approach needed a lookback over feeds of *any* kind, and enough
    /// consecutive bottle feeds since the last breastfeed pushed it out of range, silently dropping
    /// the side recommendation.</summary>
    private IQueryable<SupportingEventRow> LastCompletedBreastFeedsQuery(Guid babyId) => db.Events
        .AsNoTracking()
        .Where(e => e.BabyId == babyId && e.Type == EventType.Breast && e.EndTime != null && e.DeletedAt == null)
        .OrderByDescending(e => e.StartTime)
        .Take(BreastRecommendationCandidates)
        .Select(e => new SupportingEventRow { Id = e.Id, Type = e.Type, StartTime = e.StartTime, Data = e.Data, LoggedByName = null });

    /// <summary>The newest candidate whose data actually deserializes. Scanning past a malformed row
    /// keeps <see cref="EventDataParsing"/>'s contract — one corrupt row degrades to an older session
    /// rather than dropping the recommendation entirely.
    ///
    /// The re-sort is load-bearing: these rows reach us through a <c>UNION ALL</c>, which guarantees
    /// no output order, so "newest" has to be re-established here rather than assumed from position.</summary>
    private BreastFeedData? PickLastCompletedBreastData(IEnumerable<SupportingEventRow> candidates) => candidates
        .OrderByDescending(completedFeed => completedFeed.StartTime)
        .Select(completedFeed => EventDataParsing.TryDeserialize<BreastFeedData>(completedFeed.Data, logger))
        .FirstOrDefault(data => data is not null);

    private async Task<BreastFeedData?> GetLastCompletedBreastDataAsync(Guid babyId, CancellationToken ct) =>
        PickLastCompletedBreastData(await LastCompletedBreastFeedsQuery(babyId).ToListAsync(ct));

    private async Task<Result<(BabyEvent Event, BreastFeedData Data)>> ResolveActiveBreastEventAsync(
        Guid userId,
        Guid eventId,
        CancellationToken ct)
    {
        var feedEvent = await db.Events.SingleOrDefaultAsync(ev => ev.Id == eventId && ev.DeletedAt == null, ct);
        if (feedEvent is null)
        {
            return new NotFoundException($"Breastfeed event '{eventId}' was not found.");
        }

        var authorized = await ResolveAuthorizedBabyAsync(userId, feedEvent.BabyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        if (feedEvent.Type != EventType.Breast)
        {
            return new ConflictException("Event is not a breastfeed session.");
        }

        if (feedEvent.EndTime is not null)
        {
            return new ConflictException("Breastfeed session is already finished.");
        }

        var data = EventDataParsing.TryDeserialize<BreastFeedData>(feedEvent.Data, logger);
        if (data is null)
        {
            return new ConflictException("Breastfeed session data is invalid.");
        }

        return (feedEvent, data);
    }

    private static bool IsBreastSide(string side) => side is "left" or "right";

    /// <summary>
    /// Rejects a client-supplied instant whose Stockholm day is before the baby's birth date or
    /// after today: the same bound breastfeed segments and weights get. Day-granular on purpose,
    /// so a device clock a little ahead of the server's is not a validation error.
    /// </summary>
    private ValidationException? ValidateWithinBabysDays(string field, DateTimeOffset at, DateOnly birthDate)
    {
        var day = AppTimeZone.ToAppDate(at);
        return day < birthDate || day > AppTimeZone.ToAppDate(timeProvider.GetUtcNow())
            ? ValidationException.ForField(field, $"{field} must fall between the baby's birth date and today.")
            : null;
    }

    /// <summary>The first field in <c>EditEventAsync</c>'s request that is not editable for
    /// <paramref name="eventType"/>, or <see langword="null"/> when every supplied field is legal
    /// for it. Every <see cref="EventType"/> member must be classified here — the default arm
    /// throws rather than silently accepting an unclassified kind's illegal fields (a future
    /// <see cref="EventType"/> must add its own arm, not fall through).</summary>
    /// <remarks><paramref name="segments"/> is legal only for <see cref="EventType.Breast"/>, and
    /// <paramref name="amountMl"/> only for <see cref="EventType.Bottle"/> — the event's own type
    /// is now the sole feed discriminator, so each arm can reject the other feed's field directly
    /// rather than deferring to a feed-type check in <c>EditEventAsync</c>.</remarks>
    private static string? FindIllegalField(
        EventType eventType,
        DateTimeOffset? startTime,
        DateTimeOffset? endTime,
        bool? pee,
        bool? poop,
        DiaperSize? diaperSize,
        int? amountMl,
        DateOnly? measuredOn,
        int? grams,
        IReadOnlyList<BreastSegment>? segments) => eventType switch
        {
            EventType.Diaper => startTime.HasValue
                ? "startTime"
                : endTime.HasValue
                    ? "endTime"
                    : amountMl.HasValue
                        ? "amountMl"
                        : measuredOn.HasValue
                            ? "measuredOn"
                            : grams.HasValue
                                ? "grams"
                                : segments is not null
                                    ? "segments"
                                    : null,
            EventType.Bottle => startTime.HasValue
                ? "startTime"
                : endTime.HasValue
                    ? "endTime"
                    : pee.HasValue
                        ? "pee"
                        : poop.HasValue
                            ? "poop"
                            : diaperSize.HasValue
                                ? "size"
                                : measuredOn.HasValue
                                    ? "measuredOn"
                                    : grams.HasValue
                                        ? "grams"
                                        : segments is not null
                                            ? "segments"
                                            : null,
            EventType.Breast => startTime.HasValue
                ? "startTime"
                : endTime.HasValue
                    ? "endTime"
                    : pee.HasValue
                        ? "pee"
                        : poop.HasValue
                            ? "poop"
                            : diaperSize.HasValue
                                ? "size"
                                : amountMl.HasValue
                                    ? "amountMl"
                                    : measuredOn.HasValue
                                        ? "measuredOn"
                                        : grams.HasValue
                                            ? "grams"
                                            : null,
            EventType.Sleep => amountMl.HasValue
                ? "amountMl"
                : pee.HasValue
                    ? "pee"
                    : poop.HasValue
                        ? "poop"
                        : diaperSize.HasValue
                            ? "size"
                            : measuredOn.HasValue
                                ? "measuredOn"
                                : grams.HasValue
                                    ? "grams"
                                    : segments is not null
                                        ? "segments"
                                        : null,
            EventType.Weight => startTime.HasValue
                ? "startTime"
                : endTime.HasValue
                    ? "endTime"
                    : pee.HasValue
                        ? "pee"
                        : poop.HasValue
                            ? "poop"
                            : diaperSize.HasValue
                                ? "size"
                                : amountMl.HasValue
                                    ? "amountMl"
                                    : segments is not null
                                        ? "segments"
                                        : null,
            // No field is editable — vitamin D has no edit screen (spec: delete and re-log is the
            // only correction path).
            EventType.VitaminD => startTime.HasValue
                ? "startTime"
                : endTime.HasValue
                    ? "endTime"
                    : pee.HasValue
                        ? "pee"
                        : poop.HasValue
                            ? "poop"
                            : diaperSize.HasValue
                                ? "size"
                                : amountMl.HasValue
                                    ? "amountMl"
                                    : measuredOn.HasValue
                                        ? "measuredOn"
                                        : grams.HasValue
                                            ? "grams"
                                            : segments is not null
                                                ? "segments"
                                                : null,
            _ => throw new NotSupportedException(
                $"Unhandled event type '{eventType}' in FindIllegalField — add an arm classifying which fields are legal to edit for it.")
        };

    /// <summary>Largest accepted segment count. Bounds the request; a real session switches sides a
    /// handful of times, so this only ever rejects an abusive or malformed payload.</summary>
    private const int MaxSegments = 20;

    /// <summary>Validates a replacement segment list, returning the first rule it breaks or
    /// <see langword="null"/> when the list is storable. Rule order is part of the contract: the
    /// frontend's mirror of these checks reports the same violation first for a list that breaks
    /// several, so the two never disagree about which error the caregiver sees.</summary>
    /// <remarks>The plausible-date rule is checked <em>last</em>, after every rule the frontend also
    /// implements. The frontend can't evaluate it — it doesn't know the baby's birth date — so
    /// running it earlier would let a list that breaks both this rule and a mirrored one report
    /// different errors on the two sides, which is exactly what the shared ordering exists to
    /// prevent. Checked last, it only ever fires on a list the frontend already considers
    /// valid.</remarks>
    private static ValidationException? ValidateSegments(
        IReadOnlyList<BreastSegment> segments,
        DateOnly birthDate,
        DateTimeOffset now)
    {
        if (segments.Count == 0)
        {
            return ValidationException.ForField(
                "segments",
                "segments must contain at least one segment. Delete the event instead.");
        }

        if (segments.Count > MaxSegments)
        {
            return ValidationException.ForField("segments", $"segments must contain at most {MaxSegments} segments.");
        }

        for (var i = 0; i < segments.Count; i++)
        {
            var segment = segments[i];
            if (!IsBreastSide(segment.Side))
            {
                return ValidationException.ForField("segments", $"segments[{i}].side must be 'left' or 'right'.");
            }

            if (segment.EndedAt is null)
            {
                return ValidationException.ForField("segments", $"segments[{i}].endedAt is required.");
            }

            if (segment.EndedAt.Value < segment.StartedAt)
            {
                return ValidationException.ForField(
                    "segments",
                    $"segments[{i}].endedAt must be greater than or equal to segments[{i}].startedAt.");
            }
        }

        for (var i = 1; i < segments.Count; i++)
        {
            // Out-of-order input is rejected rather than sorted: a mistyped hour should fail
            // visibly, not be quietly rearranged into a session the caregiver never described.
            if (segments[i].StartedAt < segments[i - 1].EndedAt!.Value)
            {
                return ValidationException.ForField(
                    "segments",
                    $"segments[{i}] must start at or after segments[{i - 1}] ends.");
            }
        }

        // Compared at Stockholm-day granularity, like the weight arm's measuredOn check, rather than
        // instant-by-instant: a segment that ends a few seconds "in the future" because the device
        // and server clocks disagree is a real edit, not a typo, and should not be rejected.
        var today = AppTimeZone.ToAppDate(now);
        for (var i = 0; i < segments.Count; i++)
        {
            var segment = segments[i];
            foreach (var at in (DateTimeOffset[])[segment.StartedAt, segment.EndedAt!.Value])
            {
                var day = AppTimeZone.ToAppDate(at);
                if (day < birthDate || day > today)
                {
                    // A mistyped year is otherwise silently durable: the history chart counts each
                    // segment on the Stockholm days it spans, and the next-side recommendation reads
                    // the most recent completed session, so one far-future segment skews both until
                    // someone finds and re-edits that row.
                    return ValidationException.ForField(
                        "segments",
                        $"segments[{i}] must fall between the baby's birth date and today.");
                }
            }
        }

        return null;
    }

    /// <summary>Sums only closed segments (excludes the still-open one, if any) so the Today card
    /// never reports a number that goes stale between requests — the frontend renders the active
    /// segment's elapsed time itself from <see cref="BreastFeedSummary.CurrentSideStartedAt"/>.</summary>
    private static int ClosedSegmentMinutes(IReadOnlyList<BreastSegment> segments, string side) =>
        (int)Math.Round(segments
            .Where(s => s.Side == side && s.EndedAt is not null)
            .Sum(s => (s.EndedAt!.Value - s.StartedAt).TotalMinutes));

    /// <summary>Unrounded closed-segment durations across both sides, split at Stockholm midnight
    /// into per-day parts — used by the history aggregation, which rounds once per day rather than
    /// once per side per session (see <see cref="GetBreastfeedingHistoryAsync"/>). An open
    /// (paused-through or still-active) segment never reaches here in practice, since the caller
    /// only queries completed events, but the <c>EndedAt is not null</c> filter is kept for defense
    /// in depth.</summary>
    private static IEnumerable<(DateOnly Date, TimeSpan Duration)> ClosedSegmentMinutesByDay(IReadOnlyList<BreastSegment> segments) =>
        segments
            .Where(s => s.EndedAt is not null)
            .SelectMany(s => AppTimeZone.SplitByDay(s.StartedAt, s.EndedAt!.Value));

    private async Task<EventRecord> MapEventRecordWithLoggedByNameAsync(BabyEvent ev, DateTimeOffset now, CancellationToken ct)
    {
        var loggedByName = await ResolveLoggedByNameAsync(ev.CreatedByUserId, ct);
        return MapEventRecord(ev, now, loggedByName);
    }

    private async Task<string?> ResolveLoggedByNameAsync(Guid createdByUserId, CancellationToken ct) =>
        await db.Users
            .Where(user => user.Id == createdByUserId)
            .Select(user => user.Name)
            .SingleOrDefaultAsync(ct);

    private EventRecord MapEventRecord(BabyEvent ev, DateTimeOffset now, string? loggedByName) =>
        new(ev.Id, ev.Type, ev.StartTime, ev.EndTime, ev.Notes, MapDetail(ev, now), loggedByName);

    private EventDetailRecord MapDetail(BabyEvent ev, DateTimeOffset now) => ev.Type switch
    {
        EventType.Sleep => MapSleepDetail(ev, now),
        EventType.Diaper => MapDiaperDetail(ev),
        EventType.Bottle => MapBottleDetail(ev),
        EventType.Breast => MapBreastDetail(ev, now),
        EventType.Weight => MapWeightDetail(ev),
        EventType.VitaminD => MapVitaminDDetail(ev),
        _ => throw new NotSupportedException($"Unhandled event type '{ev.Type}'.")
    };

    private VitaminDDetailRecord MapVitaminDDetail(BabyEvent ev)
    {
        var data = EventDataParsing.TryDeserialize<VitaminDData>(ev.Data, logger) ?? new VitaminDData(0);
        return new VitaminDDetailRecord(data.Drops);
    }

    private static SleepDetailRecord MapSleepDetail(BabyEvent ev, DateTimeOffset now)
    {
        var isActive = ev.EndTime is null;
        var durationMinutes = (int)Math.Round(((ev.EndTime ?? now) - ev.StartTime).TotalMinutes);
        return new SleepDetailRecord(durationMinutes, isActive);
    }

    private DiaperDetailRecord MapDiaperDetail(BabyEvent ev)
    {
        var data = EventDataParsing.TryDeserialize<DiaperData>(ev.Data, logger) ?? new DiaperData(false, false);
        return new DiaperDetailRecord(DiaperTypeLabel(data), ResolveDiaperSize(data));
    }

    private BottleDetailRecord MapBottleDetail(BabyEvent ev)
    {
        var bottle = EventDataParsing.TryDeserialize<BottleFeedData>(ev.Data, logger);
        return new BottleDetailRecord(bottle?.AmountMl ?? 0);
    }

    private BreastfeedDetailRecord MapBreastDetail(BabyEvent ev, DateTimeOffset now)
    {
        var breast = EventDataParsing.TryDeserialize<BreastFeedData>(ev.Data, logger) ?? new BreastFeedData([]);
        var isActive = ev.EndTime is null;
        var leftMinutes = SegmentMinutesIncludingOpen(breast.Segments, "left", now);
        var rightMinutes = SegmentMinutesIncludingOpen(breast.Segments, "right", now);
        return new BreastfeedDetailRecord(leftMinutes + rightMinutes, leftMinutes, rightMinutes, isActive, breast.Segments);
    }

    private WeightDetailRecord MapWeightDetail(BabyEvent ev)
    {
        var data = EventDataParsing.TryDeserialize<WeightData>(ev.Data, logger) ?? new WeightData(0);
        return new WeightDetailRecord(data.Grams);
    }

    private WeightRecord MapWeightRecord(BabyEvent ev, string? loggedByName)
    {
        var data = EventDataParsing.TryDeserialize<WeightData>(ev.Data, logger) ?? new WeightData(0);
        return new WeightRecord(ev.Id, DateOnly.FromDateTime(ev.StartTime.UtcDateTime), data.Grams, ev.Notes, loggedByName);
    }

    private async Task<WeightRecord> MapWeightRecordWithLoggedByNameAsync(BabyEvent ev, CancellationToken ct)
    {
        var loggedByName = await ResolveLoggedByNameAsync(ev.CreatedByUserId, ct);
        return MapWeightRecord(ev, loggedByName);
    }

    /// <summary>Sums all segments for a side, treating a still-open segment as running until
    /// <paramref name="now"/> — unlike the Today card, a timeline entry is a flat snapshot that
    /// can't render a live-ticking sub-value, so it reports "elapsed so far" instead.</summary>
    private static int SegmentMinutesIncludingOpen(IReadOnlyList<BreastSegment> segments, string side, DateTimeOffset now) =>
        (int)Math.Round(segments
            .Where(s => s.Side == side)
            .Sum(s => ((s.EndedAt ?? now) - s.StartedAt).TotalMinutes));

    private static bool IsActiveSleepUniqueViolation(DbUpdateException exception) =>
        SqliteConstraintErrors.IsUniqueViolation(exception, "Events.BabyId");

    private static string DiaperTypeLabel(DiaperData data) => (data.Pee, data.Poop) switch
    {
        (true, true) => "both",
        (true, false) => "pee",
        (false, true) => "poop",
        (false, false) => "empty"
    };

    private static DiaperSize? ResolveDiaperSize(DiaperData data) =>
        !data.Pee && !data.Poop
            ? null
            : data.Size ?? DiaperSize.Small;

    private static ValidationException? ValidateDiaperData(bool pee, bool poop, DiaperSize? size)
    {
        if (!pee && !poop)
        {
            return size.HasValue
                ? ValidationException.ForField("size", "size must be omitted for an empty diaper.")
                : null;
        }

        if (!size.HasValue)
        {
            return ValidationException.ForField("size", "size is required for a non-empty diaper.");
        }

        return !Enum.IsDefined(size.Value)
            ? ValidationException.ForField("size", "size must be small or large.")
            : null;
    }
}
