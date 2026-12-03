namespace BabyTabs.Api.Feeds;

using System.Security.Claims;
using BabyTabs.Api.Events;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;

/// <summary>Maps breastfeed start/switch/finish and recommendation endpoints.</summary>
public static class BreastEndpoints
{
    /// <summary>Registers breastfeed endpoint routes.</summary>
    public static IEndpointRouteBuilder MapBreastEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints.MapGroup(string.Empty).RequireAuthorization();

        _ = group.MapGet("/babies/{babyId:guid}/feeds/breast/recommendation", GetBreastRecommendationAsync)
            .Produces<BreastRecommendationResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound);

        _ = group.MapGet("/babies/{babyId:guid}/feeds/breast/history", GetBreastfeedingHistoryAsync)
            .Produces<List<BreastfeedingDayResponse>>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapPost("/babies/{babyId:guid}/feeds/breast/start", StartBreastAsync)
            .RequireAntiforgeryToken()
            .Produces<BreastSessionResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapPost("/events/{eventId:guid}/feeds/breast/switch", SwitchBreastAsync)
            .RequireAntiforgeryToken()
            .Produces<BreastSessionResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        _ = group.MapPost("/events/{eventId:guid}/feeds/breast/pause", PauseBreastAsync)
            .RequireAntiforgeryToken()
            .Produces<BreastSessionResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        _ = group.MapPost("/events/{eventId:guid}/feeds/breast/resume", ResumeBreastAsync)
            .RequireAntiforgeryToken()
            .Produces<BreastSessionResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        _ = group.MapPost("/events/{eventId:guid}/feeds/breast/finish", FinishBreastAsync)
            .RequireAntiforgeryToken()
            .Produces<EventResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        return endpoints;
    }

    private static async Task<IResult> GetBreastRecommendationAsync(
        Guid babyId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.GetBreastRecommendationAsync(userId, babyId, cancellationToken);
        return await result.ToHttpResultAsync(recommendation =>
            Task.FromResult(Results.Ok(new BreastRecommendationResponse(recommendation.Side))));
    }

    private static async Task<IResult> GetBreastfeedingHistoryAsync(
        Guid babyId,
        string? endDate,
        string? days,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        if (endDate is null || !DateOnly.TryParseExact(endDate, "yyyy-MM-dd", out var parsedEndDate))
        {
            return ValidationException.ForField("endDate", "endDate must be formatted as YYYY-MM-DD.").ToProblem();
        }

        if (!int.TryParse(days, out var parsedDays) || parsedDays is not (7 or 30 or 90))
        {
            return ValidationException.ForField("days", "days must be 7, 30, or 90.").ToProblem();
        }

        // The window and its Stockholm day bounds are computed by date arithmetic that throws
        // past either end of the calendar; a date that close to it is a malformed request.
        if (parsedEndDate.DayNumber <= parsedDays || parsedEndDate == DateOnly.MaxValue)
        {
            return ValidationException.ForField("endDate", "endDate is out of range.").ToProblem();
        }

        var result = await eventService.GetBreastfeedingHistoryAsync(userId, babyId, parsedEndDate, parsedDays, cancellationToken);
        return await result.ToHttpResultAsync(history =>
            Task.FromResult(Results.Ok(history.Select(ToBreastfeedingDayResponse).ToList())));
    }

    private static async Task<IResult> StartBreastAsync(
        Guid babyId,
        StartBreastRequest request,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.StartBreastAsync(userId, babyId, request.Side, cancellationToken);
        return await result.ToHttpResultAsync(summary =>
            Task.FromResult(Results.Ok(ToBreastSessionResponse(summary))));
    }

    private static async Task<IResult> SwitchBreastAsync(
        Guid eventId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.SwitchBreastAsync(userId, eventId, cancellationToken);
        return await result.ToHttpResultAsync(summary =>
            Task.FromResult(Results.Ok(ToBreastSessionResponse(summary))));
    }

    private static async Task<IResult> PauseBreastAsync(
        Guid eventId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.PauseBreastAsync(userId, eventId, cancellationToken);
        return await result.ToHttpResultAsync(summary =>
            Task.FromResult(Results.Ok(ToBreastSessionResponse(summary))));
    }

    private static async Task<IResult> ResumeBreastAsync(
        Guid eventId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.ResumeBreastAsync(userId, eventId, cancellationToken);
        return await result.ToHttpResultAsync(summary =>
            Task.FromResult(Results.Ok(ToBreastSessionResponse(summary))));
    }

    private static async Task<IResult> FinishBreastAsync(
        Guid eventId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.FinishBreastAsync(userId, eventId, cancellationToken);
        return await result.ToHttpResultAsync(record =>
            Task.FromResult(Results.Ok(EventEndpoints.ToEventResponse(record))));
    }

    private static BreastfeedingDayResponse ToBreastfeedingDayResponse(BreastfeedingDay day) =>
        new(day.Date, day.TotalMinutes);

    private static BreastSessionResponse ToBreastSessionResponse(BreastFeedSummary summary) =>
        new(
            summary.EventId ?? throw new InvalidOperationException("Breastfeed summary event id is required."),
            summary.IsActive,
            summary.LeftMinutes,
            summary.RightMinutes,
            summary.CurrentSide,
            summary.CurrentSideStartedAt,
            summary.IsPaused);
}

/// <summary>Request body for <c>POST /babies/{babyId}/feeds/breast/start</c>.</summary>
/// <param name="Side">Initial side, <c>"left"</c> or <c>"right"</c>.</param>
public sealed record StartBreastRequest(string Side);

/// <summary>Response body for breastfeed recommendation endpoint.</summary>
/// <param name="Side">Recommended side, or <see langword="null"/> when no recommendation exists.</param>
public sealed record BreastRecommendationResponse(string? Side);

/// <summary>Response body for one day of <c>GET /babies/{babyId}/feeds/breast/history</c>.</summary>
/// <param name="Date">The Stockholm calendar day this total covers.</param>
/// <param name="TotalMinutes">Completed breastfeed segment time falling inside
/// <paramref name="Date"/> (a segment crossing midnight is split between the days), in whole
/// minutes; zero for a day with no completed segments.</param>
public sealed record BreastfeedingDayResponse(DateOnly Date, int TotalMinutes);

/// <summary>Response body for breastfeed start/switch endpoints.</summary>
/// <param name="EventId">Breastfeed event id.</param>
/// <param name="IsActive">Whether the session is still active.</param>
/// <param name="LeftMinutes">Accumulated closed-segment minutes on the left side.</param>
/// <param name="RightMinutes">Accumulated closed-segment minutes on the right side.</param>
/// <param name="CurrentSide">The side the session is on while active, or <see langword="null"/> when
/// not active.</param>
/// <param name="CurrentSideStartedAt">Current open segment start time; <see langword="null"/> while
/// paused or when not active.</param>
/// <param name="IsPaused">Whether the session is active but currently paused (no open segment).</param>
public sealed record BreastSessionResponse(
    Guid EventId,
    bool IsActive,
    int LeftMinutes,
    int RightMinutes,
    string? CurrentSide,
    DateTimeOffset? CurrentSideStartedAt,
    bool IsPaused);
