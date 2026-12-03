namespace BabyTabs.Api.Growth;

using System.Security.Claims;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Events;

/// <summary>Maps the weight-tracking write/list endpoints under
/// <c>/babies/{babyId}/weights</c> (growth tracking). Edit and delete of an existing weight reuse
/// the generic <c>PATCH</c>/<c>DELETE /events/{eventId}</c> endpoints in
/// <c>BabyTabs.Api.Events.EventEndpoints</c>.</summary>
public static class WeightEndpoints
{
    /// <summary>Registers the weight endpoint group.</summary>
    public static IEndpointRouteBuilder MapWeightEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints
            .MapGroup("/babies/{babyId:guid}/weights")
            .RequireAuthorization();

        _ = group.MapPost("/", LogWeightAsync)
            .RequireAntiforgeryToken()
            .Produces<WeightResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);
        _ = group.MapGet("/", GetWeightsAsync)
            .Produces<List<WeightResponse>>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound);

        return endpoints;
    }

    private static async Task<IResult> LogWeightAsync(
        Guid babyId,
        LogWeightRequest request,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.LogWeightAsync(
            userId,
            babyId,
            request.MeasuredOn,
            request.Grams,
            request.Notes,
            cancellationToken);
        return await result.ToHttpResultAsync(record => Task.FromResult(Results.Ok(ToWeightResponse(record))));
    }

    private static async Task<IResult> GetWeightsAsync(
        Guid babyId,
        ClaimsPrincipal user,
        IEventService eventService,
        CancellationToken cancellationToken)
    {
        if (!user.TryGetUserId(out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await eventService.GetWeightsAsync(userId, babyId, cancellationToken);
        return await result.ToHttpResultAsync(weights =>
            Task.FromResult(Results.Ok(weights.Select(ToWeightResponse).ToList())));
    }

    private static WeightResponse ToWeightResponse(WeightRecord record) =>
        new(record.Id, record.MeasuredOn, record.Grams, record.Notes, record.LoggedByName);
}

/// <summary>Request body for <c>POST /babies/{babyId}/weights</c>.</summary>
/// <param name="MeasuredOn">The calendar date the weight was measured on.</param>
/// <param name="Grams">The measured weight in grams.</param>
/// <param name="Notes">Optional free-text note.</param>
public record LogWeightRequest(DateOnly MeasuredOn, int Grams, string? Notes);

/// <summary>Response body for a single weight (<c>POST</c>/<c>GET /babies/{babyId}/weights</c>).</summary>
/// <param name="Id">Event id.</param>
/// <param name="MeasuredOn">The calendar date the weight was measured on.</param>
/// <param name="Grams">The measured weight in grams.</param>
/// <param name="Notes">Optional free-text note.</param>
/// <param name="LoggedByName">Display name of the user who logged this weight, when available.</param>
public record WeightResponse(Guid Id, DateOnly MeasuredOn, int Grams, string? Notes, string? LoggedByName);
