namespace BabyTabs.Infrastructure.Events;

using System.Text.Json;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using Npgsql;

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

    /// <inheritdoc />
    public async Task<Result<TodaySummary>> GetTodayAsync(Guid userId, Guid babyId, CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        // Three round trips folded into one UNION ALL of single-row subqueries. Each operand is an
        // index seek on IX_Events_BabyId_Type_StartTime, so this costs the same as the cheapest of
        // the three did on its own — the saving is the two eliminated ~36ms network hops.
        var latestEvents = await LatestOfTypeQuery(babyId, EventType.Sleep)
            .Concat(LatestOfTypeQuery(babyId, EventType.Feed))
            .Concat(LatestOfTypeQuery(babyId, EventType.Diaper))
            .ToListAsync(ct);

        // Likewise for the two remaining reads. A UNION ALL guarantees no row order, so the halves
        // are separated by Type — never by position. Diaper counts are order-independent tallies;
        // the breast candidates re-sort themselves in PickLastCompletedBreastData, which is where
        // "newest" is actually decided.
        var supportingEvents = await LastCompletedBreastFeedsQuery(babyId)
            .Concat(TodaysDiapersQuery(babyId))
            .ToListAsync(ct);

        var lastCompletedBreastData = PickLastCompletedBreastData(supportingEvents.Where(e => e.Type == EventType.Feed));
        var diaperCounts = ComputeDiaperCounts(supportingEvents.Where(e => e.Type == EventType.Diaper));

        return new TodaySummary(
            MapSleep(latestEvents.Find(e => e.Type == EventType.Sleep)),
            MapFeed(latestEvents.Find(e => e.Type == EventType.Feed)),
            MapDiaper(latestEvents.Find(e => e.Type == EventType.Diaper)),
            BreastRecommendation.Recommend(lastCompletedBreastData),
            diaperCounts);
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

        // `forDate` is treated as a UTC calendar day for MVP: Baby has no timezone field and
        // mvp.md doesn't specify one, and every other timestamp in this app is stored/compared
        // as UTC. A household's local midnight can diverge from this by a few hours — an
        // accepted simplification, not a bug.
        var (dayStart, dayEnd) = UtcDayRange(forDate);

        var eventsWithLoggedByNames = await (
            from ev in db.Events.AsNoTracking()
            where ev.BabyId == babyId && ev.DeletedAt == null && ev.StartTime >= dayStart && ev.StartTime < dayEnd
                && EventTypeSets.TimelineKinds.Contains(ev.Type)
            join user in db.Users on ev.CreatedByUserId equals user.Id into users
            from user in users.DefaultIfEmpty()
            orderby ev.StartTime descending
            select new { Event = ev, user.Name })
            .ToListAsync(ct);

        var now = timeProvider.GetUtcNow();
        return eventsWithLoggedByNames
            .Select(e => MapEventRecord(e.Event, now, e.Name))
            .ToList();
    }

    /// <inheritdoc />
    public async Task<Result<EventRecord>> LogDiaperAsync(
        Guid userId,
        Guid babyId,
        bool pee,
        bool poop,
        DateTimeOffset? changedAt,
        string? notes,
        CancellationToken ct = default)
    {
        var authorized = await ResolveAuthorizedBabyAsync(userId, babyId, ct);
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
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
            Data = JsonSerializer.Serialize(new DiaperData(pee, poop), JsonSerializerOptions.Web)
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
        if (!authorized.TryGetValue(out _, out var authError))
        {
            return authError;
        }

        var timestamp = fedAt ?? timeProvider.GetUtcNow();
        var bottleEvent = new BabyEvent
        {
            BabyId = babyId,
            Type = EventType.Feed,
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

        var today = DateOnly.FromDateTime(timeProvider.GetUtcNow().UtcDateTime);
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

        var illegalField = FindIllegalField(existingEvent.Type, startTime, endTime, pee, poop, amountMl, measuredOn, grams);
        if (illegalField is not null)
        {
            return ValidationException.ForField(
                illegalField,
                $"{illegalField} is not editable for {existingEvent.Type.ToString().ToLowerInvariant()} events.");
        }

        if (existingEvent.Type == EventType.Feed)
        {
            var feedType = EventDataParsing.TryGetFeedType(existingEvent.Data, logger);
            if (feedType != "bottle")
            {
                return new ValidationException("Breastfeed events are not editable. Delete and log a new event.");
            }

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

        if (existingEvent.Type == EventType.Diaper && (pee.HasValue || poop.HasValue))
        {
            var currentData = EventDataParsing.TryDeserialize<DiaperData>(existingEvent.Data, logger) ?? new DiaperData(false, false);
            var updatedData = currentData with
            {
                Pee = pee ?? currentData.Pee,
                Poop = poop ?? currentData.Poop
            };
            db.Entry(existingEvent).Property(ev => ev.Data).CurrentValue = JsonSerializer.Serialize(updatedData, JsonSerializerOptions.Web);
        }

        if (existingEvent.Type == EventType.Sleep)
        {
            if (existingEvent.EndTime is null && endTime.HasValue)
            {
                return ValidationException.ForField("endTime", "Active sleep sessions must be stopped via stop sleep.");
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
                var today = DateOnly.FromDateTime(timeProvider.GetUtcNow().UtcDateTime);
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
            Type = EventType.Feed,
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
        // valid — it simply sets EndTime without closing a segment that isn't open.
        var updatedData = resolved.Data;
        if (currentSegmentIndex is not null)
        {
            var currentSegment = resolved.Data.Segments[currentSegmentIndex.Value];
            var updatedSegments = resolved.Data.Segments.ToList();
            updatedSegments[currentSegmentIndex.Value] = currentSegment with { EndedAt = endedAt };
            updatedData = resolved.Data with { Segments = updatedSegments };
        }

        db.Entry(resolved.Event).Property(ev => ev.Data).CurrentValue = JsonSerializer.Serialize(updatedData, JsonSerializerOptions.Web);
        db.Entry(resolved.Event).Property(ev => ev.EndTime).CurrentValue = endedAt;
        db.Entry(resolved.Event).Property(ev => ev.UpdatedAt).CurrentValue = endedAt;
        _ = await db.SaveChangesAsync(ct);

        return await MapEventRecordWithLoggedByNameAsync(resolved.Event, timeProvider.GetUtcNow(), ct);
    }

    /// <summary>Index of the last segment whose <see cref="BreastSegment.EndedAt"/> is still
    /// <see langword="null"/> — the currently-open segment — or <see langword="null"/> when no
    /// segment is open (the session is paused, or has no segments at all).</summary>
    private static int? FindOpenSegmentIndex(IReadOnlyList<BreastSegment> segments) => segments
        .Select((segment, index) => new { segment, index })
        .LastOrDefault(item => item.segment.EndedAt is null)?.index;

    private static (DateTimeOffset Start, DateTimeOffset End) UtcDayRange(DateOnly date)
    {
        var start = UtcMidnight(date);
        return (start, start.AddDays(1));
    }

    /// <summary>UTC midnight on <paramref name="date"/> — where a weight's <c>StartTime</c> is
    /// anchored, since a weight has no time-of-day component (AC1, AC15).</summary>
    private static DateTimeOffset UtcMidnight(DateOnly date) => new(date.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);

    /// <summary>Today's non-deleted diaper events, as a composable subquery.</summary>
    private IQueryable<BabyEvent> TodaysDiapersQuery(Guid babyId)
    {
        var today = DateOnly.FromDateTime(timeProvider.GetUtcNow().UtcDateTime);
        var (dayStart, dayEnd) = UtcDayRange(today);

        return db.Events
            .AsNoTracking()
            .Where(e => e.BabyId == babyId && e.Type == EventType.Diaper && e.DeletedAt == null
                && e.StartTime >= dayStart && e.StartTime < dayEnd);
    }

    private DiaperCounts ComputeDiaperCounts(IEnumerable<BabyEvent> diaperEvents)
    {
        var total = 0;
        var pee = 0;
        var poop = 0;
        var nothing = 0;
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
                nothing++;
            }
        }

        return new DiaperCounts(total, pee, poop, nothing);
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
        return new DiaperSummary(DiaperTypeLabel(data), diaperEvent.StartTime);
    }

    private FeedSummary? MapFeed(BabyEvent? feedEvent)
    {
        if (feedEvent is null)
        {
            return null;
        }

        var feedType = EventDataParsing.TryGetFeedType(feedEvent.Data, logger);
        if (feedType == "bottle")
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

    /// <summary>The most recent completed breastfeeds, as a composable subquery. The breast/bottle
    /// discriminator is filtered in SQL via jsonb containment (<c>data @&gt; '{"feedType":"breast"}'</c>)
    /// rather than by over-fetching recent feeds and testing the discriminator in memory: that older
    /// approach needed a lookback over feeds of *any* kind, and enough consecutive bottle feeds since
    /// the last breastfeed pushed it out of range, silently dropping the side recommendation.</summary>
    private IQueryable<BabyEvent> LastCompletedBreastFeedsQuery(Guid babyId) => db.Events
        .AsNoTracking()
        .Where(e => e.BabyId == babyId && e.Type == EventType.Feed && e.EndTime != null && e.DeletedAt == null
            && EF.Functions.JsonContains(e.Data, """{"feedType":"breast"}"""))
        .OrderByDescending(e => e.StartTime)
        .Take(BreastRecommendationCandidates);

    /// <summary>The newest candidate whose data actually deserializes. Scanning past a malformed row
    /// keeps <see cref="EventDataParsing"/>'s contract — one corrupt row degrades to an older session
    /// rather than dropping the recommendation entirely.
    ///
    /// The re-sort is load-bearing: these rows reach us through a <c>UNION ALL</c>, which guarantees
    /// no output order, so "newest" has to be re-established here rather than assumed from position.</summary>
    private BreastFeedData? PickLastCompletedBreastData(IEnumerable<BabyEvent> candidates) => candidates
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

        if (feedEvent.Type != EventType.Feed || EventDataParsing.TryGetFeedType(feedEvent.Data, logger) != "breast")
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

    /// <summary>The first field in <c>EditEventAsync</c>'s request that is not editable for
    /// <paramref name="eventType"/>, or <see langword="null"/> when every supplied field is legal
    /// for it. Every <see cref="EventType"/> member must be classified here — the default arm
    /// throws rather than silently accepting an unclassified kind's illegal fields (a future
    /// <see cref="EventType"/> must add its own arm, not fall through).</summary>
    private static string? FindIllegalField(
        EventType eventType,
        DateTimeOffset? startTime,
        DateTimeOffset? endTime,
        bool? pee,
        bool? poop,
        int? amountMl,
        DateOnly? measuredOn,
        int? grams) => eventType switch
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
                                : null,
            EventType.Feed => startTime.HasValue
                ? "startTime"
                : endTime.HasValue
                    ? "endTime"
                    : pee.HasValue
                        ? "pee"
                        : poop.HasValue
                            ? "poop"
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
                        : measuredOn.HasValue
                            ? "measuredOn"
                            : grams.HasValue
                                ? "grams"
                                : null,
            EventType.Weight => startTime.HasValue
                ? "startTime"
                : endTime.HasValue
                    ? "endTime"
                    : pee.HasValue
                        ? "pee"
                        : poop.HasValue
                            ? "poop"
                            : amountMl.HasValue
                                ? "amountMl"
                                : null,
            _ => throw new NotSupportedException(
                $"Unhandled event type '{eventType}' in FindIllegalField — add an arm classifying which fields are legal to edit for it.")
        };

    /// <summary>Sums only closed segments (excludes the still-open one, if any) so the Today card
    /// never reports a number that goes stale between requests — the frontend renders the active
    /// segment's elapsed time itself from <see cref="BreastFeedSummary.CurrentSideStartedAt"/>.</summary>
    private static int ClosedSegmentMinutes(IReadOnlyList<BreastSegment> segments, string side) =>
        (int)Math.Round(segments
            .Where(s => s.Side == side && s.EndedAt is not null)
            .Sum(s => (s.EndedAt!.Value - s.StartedAt).TotalMinutes));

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
        EventType.Feed => MapFeedDetail(ev, now),
        EventType.Weight => MapWeightDetail(ev),
        _ => throw new NotSupportedException($"Unhandled event type '{ev.Type}'.")
    };

    private static SleepDetailRecord MapSleepDetail(BabyEvent ev, DateTimeOffset now)
    {
        var isActive = ev.EndTime is null;
        var durationMinutes = (int)Math.Round(((ev.EndTime ?? now) - ev.StartTime).TotalMinutes);
        return new SleepDetailRecord(durationMinutes, isActive);
    }

    private DiaperDetailRecord MapDiaperDetail(BabyEvent ev)
    {
        var data = EventDataParsing.TryDeserialize<DiaperData>(ev.Data, logger) ?? new DiaperData(false, false);
        return new DiaperDetailRecord(DiaperTypeLabel(data));
    }

    private EventDetailRecord MapFeedDetail(BabyEvent ev, DateTimeOffset now)
    {
        var feedType = EventDataParsing.TryGetFeedType(ev.Data, logger);
        if (feedType == "bottle")
        {
            var bottle = EventDataParsing.TryDeserialize<BottleFeedData>(ev.Data, logger);
            return new BottleDetailRecord(bottle?.AmountMl ?? 0);
        }

        var breast = EventDataParsing.TryDeserialize<BreastFeedData>(ev.Data, logger) ?? new BreastFeedData([]);
        var isActive = ev.EndTime is null;
        var leftMinutes = SegmentMinutesIncludingOpen(breast.Segments, "left", now);
        var rightMinutes = SegmentMinutesIncludingOpen(breast.Segments, "right", now);
        return new BreastfeedDetailRecord(leftMinutes + rightMinutes, leftMinutes, rightMinutes, isActive);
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
        exception.InnerException is PostgresException
        {
            SqlState: PostgresErrorCodes.UniqueViolation,
            ConstraintName: "IX_Events_BabyId_ActiveSleep"
        };

    private static string DiaperTypeLabel(DiaperData data) => (data.Pee, data.Poop) switch
    {
        (true, true) => "both",
        (true, false) => "pee",
        (false, true) => "poop",
        (false, false) => "nothing"
    };
}
