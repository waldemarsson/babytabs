namespace BabyTabs.Api.Leaps;

using System.Security.Claims;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Leaps;

/// <summary>
/// Maps development-leap endpoints under <c>/babies/{babyId}/leaps</c>.
/// </summary>
/// <remarks>
/// Only caregiver <em>marks</em> are served here. The leap catalogue itself — which leap is which,
/// and the age window each covers — is client-side content, so there is no endpoint to read it and
/// correcting a window is a release rather than a migration.
/// </remarks>
public static class LeapEndpoints
{
    /// <summary>Registers the leap endpoint group.</summary>
    public static IEndpointRouteBuilder MapLeapEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints
            .MapGroup("/babies/{babyId:guid}/leaps")
            .RequireAuthorization();

        _ = group.MapGet("/", GetMarksAsync)
            .Produces<LeapMarksResponse>()
            .ProducesProblem(StatusCodes.Status404NotFound);

        _ = group.MapPut("/{leapNumber:int}", SetMarkAsync)
            .RequireAntiforgeryToken()
            .Produces<LeapMarkResponse>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapDelete("/{leapNumber:int}", ClearMarkAsync)
            .RequireAntiforgeryToken()
            .Produces(StatusCodes.Status204NoContent)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        return endpoints;
    }

    private static async Task<IResult> GetMarksAsync(
        Guid babyId,
        ClaimsPrincipal user,
        ILeapService leapService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await leapService.GetMarksAsync(userId, babyId, cancellationToken);
        return await result.ToHttpResultAsync(marks => Task.FromResult(Results.Ok(
            new LeapMarksResponse([.. marks.Select(ToResponse)]))));
    }

    private static async Task<IResult> SetMarkAsync(
        Guid babyId,
        int leapNumber,
        SetLeapMarkRequest request,
        ClaimsPrincipal user,
        ILeapService leapService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await leapService.SetMarkAsync(userId, babyId, leapNumber, request.Mark, cancellationToken);
        return await result.ToHttpResultAsync(mark => Task.FromResult(Results.Ok(ToResponse(mark))));
    }

    private static async Task<IResult> ClearMarkAsync(
        Guid babyId,
        int leapNumber,
        ClaimsPrincipal user,
        ILeapService leapService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await leapService.ClearMarkAsync(userId, babyId, leapNumber, cancellationToken);

        // 204 whether or not a row existed: clearing is idempotent, and a caregiver double-tapping
        // "not started" on the overview has got what they asked for either way.
        return await result.ToHttpResultAsync(_ => Task.FromResult(Results.NoContent()));
    }

    private static LeapMarkResponse ToResponse(BabyLeapMarkRecord record) =>
        new(record.LeapNumber, record.Mark, record.MarkedAt, record.MarkedByName);

    private static bool TryGetUserId(ClaimsPrincipal user, out Guid userId) =>
        Guid.TryParse(user.FindFirstValue(ClaimTypes.NameIdentifier), out userId);
}

/// <summary>Request body for <c>PUT /babies/{babyId}/leaps/{leapNumber}</c>.</summary>
/// <param name="Mark">What the caregiver is recording about this leap.</param>
public record SetLeapMarkRequest(LeapMark Mark);

/// <summary>One caregiver mark against one leap.</summary>
/// <param name="LeapNumber">Which leap in the catalogue, 1–10.</param>
/// <param name="Mark">What the caregiver recorded.</param>
/// <param name="MarkedAt">UTC instant the mark was last set.</param>
/// <param name="MarkedByName">Display name of the member who set it, if known.</param>
public record LeapMarkResponse(
    int LeapNumber,
    LeapMark Mark,
    DateTimeOffset MarkedAt,
    string? MarkedByName);

/// <summary>Response body for <c>GET /babies/{babyId}/leaps</c>.</summary>
/// <param name="Marks">Every mark recorded for the baby. Leaps with no mark are simply absent —
/// their status is derived client-side from the baby's age.</param>
public record LeapMarksResponse(IReadOnlyList<LeapMarkResponse> Marks);
