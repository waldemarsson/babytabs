namespace BabyTabs.Api.VitaminD;

using System.Security.Claims;
using BabyTabs.Api.Events;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Events;

/// <summary>Maps the vitamin D write endpoint under <c>/babies/{babyId}/vitamin-d</c>.</summary>
public static class VitaminDEndpoints
{
    /// <summary>Registers the vitamin D endpoint group.</summary>
    public static IEndpointRouteBuilder MapVitaminDEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints
            .MapGroup("/babies/{babyId:guid}/vitamin-d")
            .RequireAuthorization();

        _ = group.MapPost("/", LogVitaminDAsync)
            .RequireAntiforgeryToken()
            .Produces<EventResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        return endpoints;
    }

    private static async Task<IResult> LogVitaminDAsync(
        Guid babyId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.LogVitaminDAsync(userId, babyId, cancellationToken);
        return await result.ToHttpResultAsync(record =>
            Task.FromResult(Results.Ok(EventEndpoints.ToEventResponse(record))));
    }
}
