namespace BabyTabs.Api.Events;

using System.Security.Claims;
using System.Text.Json.Serialization;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;

/// <summary>Maps the event log's read endpoints — Today summary and day timeline — under
/// <c>/babies/{babyId}</c>. Per-type write endpoints live in their own files (diaper in
/// <c>DiaperEndpoints</c>, R4-R6 to follow) but share this file's response DTOs.</summary>
public static class EventEndpoints
{
    /// <summary>Registers the event endpoint group.</summary>
    public static IEndpointRouteBuilder MapEventsEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var readGroup = endpoints
            .MapGroup("/babies/{babyId:guid}")
            .RequireAuthorization();

        _ = readGroup.MapGet("/today", GetTodayAsync)
            .Produces<TodayResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);
        _ = readGroup.MapGet("/events", GetEventsAsync)
            .Produces<List<EventResponse>>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        var mutationGroup = endpoints.MapGroup(string.Empty).RequireAuthorization();
        _ = mutationGroup.MapDelete("/events/{eventId:guid}", DeleteEventAsync)
            .RequireAntiforgeryToken()
            .Produces(StatusCodes.Status204NoContent)
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound);
        _ = mutationGroup.MapPatch("/events/{eventId:guid}", EditEventAsync)
            .RequireAntiforgeryToken()
            .Produces<EventResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        return endpoints;
    }

    private static async Task<IResult> GetTodayAsync(
        Guid babyId,
        string? date,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        // Optional: a client rendering a timeline alongside this summary passes the same Stockholm
        // date it asked `/events` for, so the diaper tally and those rows can't describe different
        // days if the two clocks disagree. Omitting it keeps the endpoint's standalone meaning.
        DateOnly? forDate = null;
        if (date is not null)
        {
            if (!DateOnly.TryParseExact(date, "yyyy-MM-dd", out var parsedDate))
            {
                return ValidationException.ForField("date", "date must be formatted as YYYY-MM-DD.").ToProblem();
            }

            forDate = parsedDate;
        }

        var result = await eventService.GetTodayAsync(userId, babyId, forDate, cancellationToken);
        return await result.ToHttpResultAsync(summary => Task.FromResult(Results.Ok(ToTodayResponse(summary))));
    }

    private static async Task<IResult> GetEventsAsync(
        Guid babyId,
        string? date,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        if (!DateOnly.TryParseExact(date, "yyyy-MM-dd", out var parsedDate))
        {
            return ValidationException.ForField("date", "date must be formatted as YYYY-MM-DD.").ToProblem();
        }

        var result = await eventService.GetEventsForDateAsync(userId, babyId, parsedDate, cancellationToken);
        return await result.ToHttpResultAsync(events =>
            Task.FromResult(Results.Ok(events.Select(ToEventResponse).ToList())));
    }

    private static async Task<IResult> DeleteEventAsync(
        Guid eventId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.DeleteEventAsync(userId, eventId, cancellationToken);
        return await result.ToHttpResultAsync(_ => Task.FromResult(Results.NoContent()));
    }

    private static async Task<IResult> EditEventAsync(
        Guid eventId,
        EditEventRequest request,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        // JSON allows `null` array entries; refuse them here rather than dereference one below.
        if (request.Segments?.Any(segment => segment is null) == true)
        {
            return ValidationException.ForField("segments", "segments must not contain null entries.").ToProblem();
        }

        var result = await eventService.EditEventAsync(
            userId,
            eventId,
            request.StartTime,
            request.EndTime,
            request.Notes,
            request.Pee,
            request.Poop,
            request.AmountMl,
            request.MeasuredOn,
            request.Grams,
            request.Segments is null
                ? null
                : [.. request.Segments.Select(s => new BreastSegment(s.Side, s.StartedAt, s.EndedAt))],
            request.Size,
            cancellationToken);
        return await result.ToHttpResultAsync(record =>
            Task.FromResult(Results.Ok(ToEventResponse(record))));
    }

    private static TodayResponse ToTodayResponse(TodaySummary summary) =>
        new(
            summary.LastSleep is null
                ? null
                : new SleepSummaryResponse(
                    summary.LastSleep.EventId,
                    summary.LastSleep.IsActive,
                    summary.LastSleep.StartedAt,
                    summary.LastSleep.EndedAt,
                    summary.LastSleep.DurationMinutes),
            ToFeedSummaryResponse(summary.LastFeed),
            summary.LastDiaper is null
                ? null
                : new DiaperSummaryResponse(summary.LastDiaper.DiaperType, summary.LastDiaper.Size, summary.LastDiaper.At),
            summary.SuggestedNextBreastSide,
            new DiaperCountsResponse(
                summary.DiaperCounts.Total,
                summary.DiaperCounts.Pee,
                summary.DiaperCounts.Poop,
                summary.DiaperCounts.Empty),
            summary.VitaminD is null
                ? null
                : new VitaminDSummaryResponse(summary.VitaminD.EventId, summary.VitaminD.At, summary.VitaminD.LoggedByName));

    private static FeedSummaryResponse? ToFeedSummaryResponse(FeedSummary? feed) => feed switch
    {
        null => null,
        BottleFeedSummary bottle => new BottleFeedSummaryResponse(bottle.At, bottle.AmountMl),
        BreastFeedSummary breast => new BreastFeedSummaryResponse(
            breast.EventId,
            breast.At,
            breast.IsActive,
            breast.LeftMinutes,
            breast.RightMinutes,
            breast.CurrentSide,
            breast.CurrentSideStartedAt,
            breast.IsPaused),
        _ => throw new NotSupportedException($"Unhandled feed summary type '{feed.GetType().Name}'.")
    };

    /// <summary>Maps a domain <see cref="EventRecord"/> onto its wire shape. Internal (not
    /// private) so other write endpoints in this project — e.g. <c>DiaperEndpoints</c> — can
    /// reuse this mapping for their POST responses instead of duplicating it.</summary>
    internal static EventResponse ToEventResponse(EventRecord record) =>
        new(
            record.Id,
            record.Type,
            record.StartTime,
            record.EndTime,
            record.Notes,
            ToEventDetailResponse(record.Detail),
            record.LoggedByName,
            record.DayMinutes);

    private static EventDetailResponse ToEventDetailResponse(EventDetailRecord detail) => detail switch
    {
        SleepDetailRecord sleep => new SleepDetailResponse(sleep.DurationMinutes, sleep.IsActive),
        BottleDetailRecord bottle => new BottleDetailResponse(bottle.AmountMl),
        BreastfeedDetailRecord breastfeed => new BreastfeedDetailResponse(
            breastfeed.DurationMinutes,
            breastfeed.LeftMinutes,
            breastfeed.RightMinutes,
            breastfeed.IsActive,
            [.. breastfeed.Segments.Select(s => new BreastSegmentResponse(s.Side, s.StartedAt, s.EndedAt))]),
        DiaperDetailRecord diaper => new DiaperDetailResponse(diaper.DiaperType, diaper.Size),
        WeightDetailRecord weight => new WeightDetailResponse(weight.Grams),
        VitaminDDetailRecord vitaminD => new VitaminDDetailResponse(vitaminD.Drops),
        _ => throw new NotSupportedException($"Unhandled event detail type '{detail.GetType().Name}'.")
    };
}

/// <summary>Response body for <c>GET /babies/{babyId}/today</c> (mvp.md §13, §16).</summary>
/// <param name="LastSleep">The latest sleep event, completed or active.</param>
/// <param name="LastFeed">The latest feed event (bottle or breastfeed), completed or active.</param>
/// <param name="LastDiaper">The latest diaper event.</param>
/// <param name="SuggestedNextBreastSide">Recommended next breastfeeding side (<c>"left"</c>/<c>"right"</c>), or <see langword="null"/> with no prior session.</param>
/// <param name="DiaperCounts">Today's diaper tallies (§16.4).</param>
/// <param name="VitaminD">The requested Stockholm date's vitamin D dose, or <see langword="null"/>
/// when no non-deleted dose exists for that date.</param>
public record TodayResponse(
    SleepSummaryResponse? LastSleep,
    FeedSummaryResponse? LastFeed,
    DiaperSummaryResponse? LastDiaper,
    string? SuggestedNextBreastSide,
    DiaperCountsResponse DiaperCounts,
    VitaminDSummaryResponse? VitaminD);

/// <summary>Today's diaper tallies.</summary>
/// <param name="Total">All diaper events logged today.</param>
/// <param name="Pee">Diapers where pee was true (includes "both").</param>
/// <param name="Poop">Diapers where poop was true (includes "both").</param>
/// <param name="Empty">Diapers where neither pee nor poop was true.</param>
public record DiaperCountsResponse(int Total, int Pee, int Poop, int Empty);

/// <summary>Latest sleep event payload.</summary>
/// <param name="EventId">The event id for the latest sleep row, or <see langword="null"/> when unavailable.</param>
/// <param name="IsActive">Whether the sleep session is still ongoing.</param>
/// <param name="StartedAt">Sleep start timestamp.</param>
/// <param name="EndedAt">Sleep end timestamp, or <see langword="null"/> while active.</param>
/// <param name="DurationMinutes"><see langword="null"/> while active — the frontend renders live elapsed time from <paramref name="StartedAt"/>.</param>
public record SleepSummaryResponse(
    Guid? EventId,
    bool IsActive,
    DateTimeOffset StartedAt,
    DateTimeOffset? EndedAt,
    int? DurationMinutes);

/// <summary>Latest diaper event payload.</summary>
/// <param name="DiaperType">One of <c>"pee"</c>, <c>"poop"</c>, <c>"both"</c>, <c>"empty"</c>.</param>
/// <param name="Size">The content amount, or <see langword="null"/> for an empty diaper.</param>
/// <param name="At">When the diaper was changed.</param>
public record DiaperSummaryResponse(string DiaperType, DiaperSize? Size, DateTimeOffset At);

/// <summary>The requested Stockholm date's vitamin D dose payload.</summary>
/// <param name="EventId">The event id, for the delete-then-relog correction path.</param>
/// <param name="At">When the dose was given.</param>
/// <param name="LoggedByName">Display name of the household member who logged it, when available.</param>
public record VitaminDSummaryResponse(Guid EventId, DateTimeOffset At, string? LoggedByName);

/// <summary>Base type for the latest feed event payload, discriminated by <c>kind</c>.</summary>
/// <param name="At">Feed start timestamp.</param>
[JsonPolymorphic(TypeDiscriminatorPropertyName = "kind")]
[JsonDerivedType(typeof(BottleFeedSummaryResponse), "bottle")]
[JsonDerivedType(typeof(BreastFeedSummaryResponse), "breastfeed")]
public abstract record FeedSummaryResponse(DateTimeOffset At);

/// <summary>A completed bottle feed.</summary>
/// <param name="At">Feed timestamp (instant event).</param>
/// <param name="AmountMl">Bottle amount in milliliters.</param>
public record BottleFeedSummaryResponse(DateTimeOffset At, int AmountMl) : FeedSummaryResponse(At);

/// <summary>A breastfeeding session, completed or active.</summary>
/// <param name="EventId">The event id for this session, or <see langword="null"/> when unavailable.</param>
/// <param name="At">Session start timestamp.</param>
/// <param name="IsActive">Whether the session is still ongoing.</param>
/// <param name="LeftMinutes">Total minutes on the left side across closed segments so far.</param>
/// <param name="RightMinutes">Total minutes on the right side across closed segments so far.</param>
/// <param name="CurrentSide">The side the session is on whenever <paramref name="IsActive"/> is
/// <see langword="true"/>, or <see langword="null"/> when not active.</param>
/// <param name="CurrentSideStartedAt">When the currently open segment started, so the frontend can
/// render live elapsed time; <see langword="null"/> while paused or when not active.</param>
/// <param name="IsPaused">Whether the session is active but currently paused (no open segment).</param>
public record BreastFeedSummaryResponse(
    Guid? EventId,
    DateTimeOffset At,
    bool IsActive,
    int LeftMinutes,
    int RightMinutes,
    string? CurrentSide,
    DateTimeOffset? CurrentSideStartedAt,
    bool IsPaused) : FeedSummaryResponse(At);

/// <summary>A single timeline entry (mvp.md §13.2 example).</summary>
/// <param name="Id">Event id.</param>
/// <param name="Type">Event kind.</param>
/// <param name="StartTime">Start timestamp.</param>
/// <param name="EndTime">End timestamp; <see langword="null"/> if still active.</param>
/// <param name="Notes">Optional free-text note.</param>
/// <param name="Detail">Type-specific display detail.</param>
/// <param name="LoggedByName">Display name of the user who created the event, when available.</param>
/// <param name="DayMinutes">Minutes of this event inside the requested day — served only by
/// <c>GET /babies/{babyId}/events?date=</c>, and only for sleep and breastfeed (a midnight-crossing
/// session is listed on each day it overlaps with that day's share). <see langword="null"/> for
/// instant kinds and on every mutation response.</param>
public record EventResponse(
    Guid Id,
    EventType Type,
    DateTimeOffset StartTime,
    DateTimeOffset? EndTime,
    string? Notes,
    EventDetailResponse Detail,
    string? LoggedByName,
    int? DayMinutes);

/// <summary>Base type for a timeline entry's type-specific display detail, discriminated by <c>kind</c>.</summary>
[JsonPolymorphic(TypeDiscriminatorPropertyName = "kind")]
[JsonDerivedType(typeof(SleepDetailResponse), "sleep")]
[JsonDerivedType(typeof(BottleDetailResponse), "bottle")]
[JsonDerivedType(typeof(BreastfeedDetailResponse), "breastfeed")]
[JsonDerivedType(typeof(DiaperDetailResponse), "diaper")]
[JsonDerivedType(typeof(WeightDetailResponse), "weight")]
[JsonDerivedType(typeof(VitaminDDetailResponse), "vitaminD")]
public abstract record EventDetailResponse;

/// <summary>Sleep timeline detail.</summary>
/// <param name="DurationMinutes">Elapsed/total minutes.</param>
/// <param name="IsActive">Whether the sleep session is still ongoing.</param>
public record SleepDetailResponse(int DurationMinutes, bool IsActive) : EventDetailResponse;

/// <summary>Bottle feed timeline detail.</summary>
/// <param name="AmountMl">Bottle amount in milliliters.</param>
public record BottleDetailResponse(int AmountMl) : EventDetailResponse;

/// <summary>Breastfeed timeline detail.</summary>
/// <param name="DurationMinutes">Total elapsed/session minutes across both sides.</param>
/// <param name="LeftMinutes">Minutes on the left side.</param>
/// <param name="RightMinutes">Minutes on the right side.</param>
/// <param name="IsActive">Whether the session is still ongoing.</param>
/// <param name="Segments">The session's side segments, oldest first, so a client can prefill the
/// edit screen without a second fetch. The minute totals above can't be reversed back into
/// segments — they say nothing about ordering or where the pauses fell.</param>
public record BreastfeedDetailResponse(
    int DurationMinutes,
    int LeftMinutes,
    int RightMinutes,
    bool IsActive,
    IReadOnlyList<BreastSegmentResponse> Segments) : EventDetailResponse;

/// <summary>One side segment within a breastfeeding session.</summary>
/// <param name="Side"><c>"left"</c> or <c>"right"</c>.</param>
/// <param name="StartedAt">When this segment started.</param>
/// <param name="EndedAt">When it ended; <see langword="null"/> while it is the open segment of an
/// active session.</param>
public record BreastSegmentResponse(string Side, DateTimeOffset StartedAt, DateTimeOffset? EndedAt);

/// <summary>Diaper timeline detail.</summary>
/// <param name="DiaperType">One of <c>"pee"</c>, <c>"poop"</c>, <c>"both"</c>, <c>"empty"</c>.</param>
/// <param name="Size">The content amount, or <see langword="null"/> for an empty diaper.</param>
public record DiaperDetailResponse(string DiaperType, DiaperSize? Size) : EventDetailResponse;

/// <summary>Weight detail. Only ever reached via the <c>PATCH /events/{id}</c> response — weight
/// never appears on the Today day timeline.</summary>
/// <param name="Grams">The measured weight in grams.</param>
public record WeightDetailResponse(int Grams) : EventDetailResponse;

/// <summary>Vitamin D timeline detail.</summary>
/// <param name="Drops">The number of drops given.</param>
public record VitaminDDetailResponse(int Drops) : EventDetailResponse;

/// <summary>Request body for <c>PATCH /events/{eventId}</c>.</summary>
/// <param name="StartTime">New start time for sleep events; <see langword="null"/> leaves unchanged.</param>
/// <param name="EndTime">New end time for completed sleep events; <see langword="null"/> leaves unchanged.</param>
/// <param name="Notes">Updated notes; <see cref="string.Empty"/> clears the value.</param>
/// <param name="Pee">Updated diaper pee value for diaper events; <see langword="null"/> leaves unchanged.</param>
/// <param name="Poop">Updated diaper poop value for diaper events; <see langword="null"/> leaves unchanged.</param>
/// <param name="Size">Updated diaper size for diaper events; <see langword="null"/> leaves unchanged unless the final diaper is empty.</param>
/// <param name="AmountMl">Updated bottle amount for bottle-feed events; <see langword="null"/> leaves unchanged.</param>
/// <param name="MeasuredOn">Updated measurement date for weight events; <see langword="null"/> leaves unchanged.</param>
/// <param name="Grams">Updated weight in grams for weight events; <see langword="null"/> leaves unchanged.</param>
/// <param name="Segments">Replacement segment list for a completed breastfeed event, which also
/// re-derives that event's start and end; <see langword="null"/> leaves unchanged. A breastfeed's
/// timing is edited only through this list — <paramref name="StartTime"/> and
/// <paramref name="EndTime"/> are rejected for every feed.</param>
public record EditEventRequest(
    DateTimeOffset? StartTime,
    DateTimeOffset? EndTime,
    string? Notes,
    bool? Pee,
    bool? Poop,
    DiaperSize? Size,
    int? AmountMl,
    DateOnly? MeasuredOn,
    int? Grams,
    IReadOnlyList<EditSegmentRequest>? Segments);

/// <summary>One segment within <see cref="EditEventRequest.Segments"/>.</summary>
/// <param name="Side"><c>"left"</c> or <c>"right"</c>.</param>
/// <param name="StartedAt">When this segment started.</param>
/// <param name="EndedAt">When it ended. Nullable on the wire only so that omitting it fails
/// validation with a message naming the offending segment, rather than failing deserialization
/// with a framework error the caregiver can do nothing with — every submitted segment must be
/// closed.</param>
public record EditSegmentRequest(string Side, DateTimeOffset StartedAt, DateTimeOffset? EndedAt);
