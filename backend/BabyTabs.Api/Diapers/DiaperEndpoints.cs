namespace BabyTabs.Api.Diapers;

using System.Security.Claims;
using BabyTabs.Api.Events;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Events;

/// <summary>Maps the diaper write endpoint under <c>/babies/{babyId}/diapers</c>.</summary>
public static class DiaperEndpoints
{
    /// <summary>Registers the diaper endpoint group.</summary>
    public static IEndpointRouteBuilder MapDiaperEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints
            .MapGroup("/babies/{babyId:guid}/diapers")
            .RequireAuthorization();

        _ = group.MapPost("/", LogDiaperAsync)
            .RequireAntiforgeryToken()
            .Produces<EventResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        return endpoints;
    }

    private static async Task<IResult> LogDiaperAsync(
        Guid babyId,
        LogDiaperRequest request,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.LogDiaperAsync(
            userId,
            babyId,
            request.Pee,
            request.Poop,
            request.Size,
            request.ChangedAt,
            request.Notes,
            cancellationToken);
        return await result.ToHttpResultAsync(record =>
            Task.FromResult(Results.Ok(EventEndpoints.ToEventResponse(record))));
    }

    private static bool TryGetUserId(ClaimsPrincipal user, out Guid userId) =>
        Guid.TryParse(user.FindFirstValue(ClaimTypes.NameIdentifier), out userId);
}

/// <summary>Request body for <c>POST /babies/{babyId}/diapers</c> (mvp.md §15.6).</summary>
/// <param name="Pee">Whether the diaper contained pee.</param>
/// <param name="Poop">Whether the diaper contained poop.</param>
/// <param name="Size">The amount of contents, required for a non-empty diaper and absent for an empty one.</param>
/// <param name="ChangedAt">When the diaper was changed; defaults to the server's current time when omitted.</param>
/// <param name="Notes">Optional free-text note.</param>
public record LogDiaperRequest(bool Pee, bool Poop, DiaperSize? Size, DateTimeOffset? ChangedAt, string? Notes);
