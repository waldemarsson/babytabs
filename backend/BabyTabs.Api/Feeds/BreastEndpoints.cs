namespace BabyTabs.Api.Feeds;

using System.Security.Claims;
using BabyTabs.Api.Events;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Events;

/// <summary>Maps breastfeed start/switch/finish and recommendation endpoints.</summary>
public static class BreastEndpoints
{
    /// <summary>Registers breastfeed endpoint routes.</summary>
    public static IEndpointRouteBuilder MapBreastEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints.MapGroup(string.Empty).RequireAuthorization();

        _ = group.MapGet("/babies/{babyId:guid}/feeds/breast/recommendation", GetBreastRecommendationAsync);

        _ = group.MapPost("/babies/{babyId:guid}/feeds/breast/start", StartBreastAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapPost("/events/{eventId:guid}/feeds/breast/switch", SwitchBreastAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapPost("/events/{eventId:guid}/feeds/breast/pause", PauseBreastAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapPost("/events/{eventId:guid}/feeds/breast/resume", ResumeBreastAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapPost("/events/{eventId:guid}/feeds/breast/finish", FinishBreastAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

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
