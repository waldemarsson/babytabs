namespace BabyTabs.Api.Sleep;

using System.Security.Claims;
using BabyTabs.Api.Events;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Events;

/// <summary>Maps the sleep write endpoints.</summary>
public static class SleepEndpoints
{
    /// <summary>Registers sleep endpoint routes.</summary>
    public static IEndpointRouteBuilder MapSleepEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints.MapGroup(string.Empty).RequireAuthorization();

        _ = group.MapPost("/babies/{babyId:guid}/sleep/start", StartSleepAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapPost("/events/{eventId:guid}/sleep/stop", StopSleepAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        return endpoints;
    }

    private static async Task<IResult> StartSleepAsync(
        Guid babyId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.StartSleepAsync(userId, babyId, cancellationToken);
        return await result.ToHttpResultAsync(record =>
            Task.FromResult(Results.Ok(EventEndpoints.ToEventResponse(record))));
    }

    private static async Task<IResult> StopSleepAsync(
        Guid eventId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.StopSleepAsync(userId, eventId, cancellationToken);
        return await result.ToHttpResultAsync(record =>
            Task.FromResult(Results.Ok(EventEndpoints.ToEventResponse(record))));
    }
}
