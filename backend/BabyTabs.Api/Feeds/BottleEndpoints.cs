namespace BabyTabs.Api.Feeds;

using System.Security.Claims;
using BabyTabs.Api.Events;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;

/// <summary>Maps the bottle write endpoint under <c>/babies/{babyId}/feeds/bottle</c>.</summary>
public static class BottleEndpoints
{
    /// <summary>Registers the bottle endpoint group.</summary>
    public static IEndpointRouteBuilder MapBottleEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints
            .MapGroup("/babies/{babyId:guid}/feeds/bottle")
            .RequireAuthorization();

        _ = group.MapPost("/", LogBottleAsync)
            .RequireAntiforgeryToken()
            .Produces<EventResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        return endpoints;
    }

    private static async Task<IResult> LogBottleAsync(
        Guid babyId,
        LogBottleRequest request,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        if (request.AmountMl is null or <= 0)
        {
            return ValidationException.ForField("amountMl", "amountMl must be greater than 0.").ToProblem();
        }

        var result = await eventService.LogBottleAsync(
            userId,
            babyId,
            request.AmountMl.Value,
            request.FedAt,
            request.Notes,
            cancellationToken);
        return await result.ToHttpResultAsync(record =>
            Task.FromResult(Results.Ok(EventEndpoints.ToEventResponse(record))));
    }
}

/// <summary>Request body for <c>POST /babies/{babyId}/feeds/bottle</c>.</summary>
/// <param name="AmountMl">Bottle feed amount in milliliters.</param>
/// <param name="FedAt">When the feed happened; defaults to the server's current time when omitted.</param>
/// <param name="Notes">Optional free-text note.</param>
public record LogBottleRequest(int? AmountMl, DateTimeOffset? FedAt, string? Notes);
