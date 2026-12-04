namespace BabyTabs.Api.Sleep;

using System.Security.Claims;
using BabyTabs.Api.Events;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;

/// <summary>Maps the sleep start/stop and history endpoints.</summary>
public static class SleepEndpoints
{
    /// <summary>Registers sleep endpoint routes.</summary>
    public static IEndpointRouteBuilder MapSleepEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints.MapGroup(string.Empty).RequireAuthorization();

        _ = group.MapGet("/babies/{babyId:guid}/sleep/history", GetSleepHistoryAsync)
            .Produces<List<SleepDayResponse>>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapPost("/babies/{babyId:guid}/sleep/start", StartSleepAsync)
            .RequireAntiforgeryToken()
            .Produces<EventResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        _ = group.MapPost("/events/{eventId:guid}/sleep/stop", StopSleepAsync)
            .RequireAntiforgeryToken()
            .Produces<EventResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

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

    private static async Task<IResult> GetSleepHistoryAsync(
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

        var result = await eventService.GetSleepHistoryAsync(userId, babyId, parsedEndDate, parsedDays, cancellationToken);
        return await result.ToHttpResultAsync(history =>
            Task.FromResult(Results.Ok(history.Select(ToSleepDayResponse).ToList())));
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

    private static SleepDayResponse ToSleepDayResponse(SleepDay day) =>
        new(day.Date, day.TotalMinutes);
}

/// <summary>Response body for one day of <c>GET /babies/{babyId}/sleep/history</c>.</summary>
/// <param name="Date">The Stockholm calendar day this total covers.</param>
/// <param name="TotalMinutes">Completed sleep falling inside <paramref name="Date"/> (an overnight
/// sleep is split at midnight), in whole minutes; zero for a day with no completed sleep.</param>
public sealed record SleepDayResponse(DateOnly Date, int TotalMinutes);
