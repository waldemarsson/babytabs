namespace BabyTabs.Api.Households;

using System.Security.Claims;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Households;

/// <summary>Maps household endpoints under <c>/households</c>.</summary>
public static class HouseholdEndpoints
{
    /// <summary>Registers the household endpoint group.</summary>
    public static IEndpointRouteBuilder MapHouseholdEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints
            .MapGroup("/households")
            .RequireAuthorization();

        _ = group.MapPost("/", CreateHouseholdAsync)
            .RequireAntiforgeryToken()
            .Produces<HouseholdResponse>()
            .ProducesProblem(StatusCodes.Status409Conflict);

        _ = group.MapGet("/current", GetCurrentHouseholdAsync)
            .Produces<HouseholdResponse>()
            .ProducesProblem(StatusCodes.Status404NotFound);

        _ = group.MapPut("/current/preferences", UpdatePreferencesAsync)
            .RequireAntiforgeryToken()
            .Produces<HouseholdResponse>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapPost("/invite", RotateInviteCodeAsync)
            .RequireAntiforgeryToken()
            .Produces<InviteCodeResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        _ = group.MapPost("/join", JoinHouseholdAsync)
            .RequireAntiforgeryToken()
            .Produces<HouseholdResponse>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapPost("/leave", LeaveHouseholdAsync)
            .RequireAntiforgeryToken()
            .Produces(StatusCodes.Status200OK)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        _ = group.MapDelete("/members/{userId:guid}", RemoveMemberAsync)
            .RequireAntiforgeryToken()
            .Produces(StatusCodes.Status200OK)
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        _ = group.MapDelete("/", DeleteHouseholdAsync)
            .RequireAntiforgeryToken()
            .Produces(StatusCodes.Status200OK)
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict);

        return endpoints;
    }

    private static async Task<IResult> CreateHouseholdAsync(
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.CreateHouseholdAsync(userId, cancellationToken);
        return await result.ToHttpResultAsync(snapshot => Task.FromResult(Results.Ok(ToResponse(snapshot))));
    }

    private static async Task<IResult> GetCurrentHouseholdAsync(
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.GetCurrentHouseholdAsync(userId, cancellationToken);
        return await result.ToHttpResultAsync(snapshot => Task.FromResult(Results.Ok(ToResponse(snapshot))));
    }

    private static async Task<IResult> UpdatePreferencesAsync(
        HouseholdPreferencesRequest request,
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.UpdatePreferencesAsync(userId, request.ToPreferences(), cancellationToken);
        return await result.ToHttpResultAsync(snapshot => Task.FromResult(Results.Ok(ToResponse(snapshot))));
    }

    private static async Task<IResult> RotateInviteCodeAsync(
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.RotateInviteCodeAsync(userId, cancellationToken);
        return await result.ToHttpResultAsync(inviteCode => Task.FromResult(Results.Ok(new InviteCodeResponse(inviteCode))));
    }

    private static async Task<IResult> JoinHouseholdAsync(
        JoinHouseholdRequest request,
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        if (string.IsNullOrWhiteSpace(request.Code))
        {
            return ValidationException.ForField("code", "Invite code is required.").ToProblem();
        }

        var result = await householdService.JoinHouseholdAsync(userId, request.Code, cancellationToken);
        return await result.ToHttpResultAsync(snapshot => Task.FromResult(Results.Ok(ToResponse(snapshot))));
    }

    private static async Task<IResult> LeaveHouseholdAsync(
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.LeaveHouseholdAsync(userId, cancellationToken);
        return await result.ToHttpResultAsync(_ => Task.FromResult(Results.Ok()));
    }

    private static async Task<IResult> RemoveMemberAsync(
        Guid userId,
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var adminUserId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.RemoveMemberAsync(adminUserId, userId, cancellationToken);
        return await result.ToHttpResultAsync(_ => Task.FromResult(Results.Ok()));
    }

    private static async Task<IResult> DeleteHouseholdAsync(
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.DeleteHouseholdAsync(userId, cancellationToken);
        return await result.ToHttpResultAsync(_ => Task.FromResult(Results.Ok()));
    }

    private static HouseholdResponse ToResponse(HouseholdSnapshot snapshot) =>
        new(
            snapshot.Id,
            snapshot.InviteCode,
            [.. snapshot.Members.Select(member => new MemberResponse(member.UserId, member.Name, member.IsAdmin, member.JoinedAt))],
            [.. snapshot.Babies.Select(baby => new HouseholdBabyResponse(baby.Id, baby.Name, baby.BirthDate, baby.AvatarColor))],
            new HouseholdPreferencesResponse(
                snapshot.Preferences.TrackSleep,
                snapshot.Preferences.TrackFeed,
                snapshot.Preferences.TrackDiaper,
                snapshot.Preferences.TrackVitaminD,
                snapshot.Preferences.TrackDevelopment,
                snapshot.Preferences.VitaminDWarningEnabled,
                snapshot.Preferences.VitaminDWarningHour));

    private static bool TryGetUserId(ClaimsPrincipal user, out Guid userId) =>
        Guid.TryParse(user.FindFirstValue(ClaimTypes.NameIdentifier), out userId);
}

/// <summary>Request body for <c>POST /households/join</c>.</summary>
/// <param name="Code">Household invite code.</param>
public record JoinHouseholdRequest(string Code);

/// <summary>Response body for a household read/mutation operation.</summary>
/// <param name="Id">Household id.</param>
/// <param name="InviteCode">Current invite code.</param>
/// <param name="Members">Household members.</param>
/// <param name="Babies">Household babies.</param>
/// <param name="Preferences">What the household tracks, and its vitamin D warning settings.</param>
public record HouseholdResponse(
    Guid Id,
    string InviteCode,
    IReadOnlyList<MemberResponse> Members,
    IReadOnlyList<HouseholdBabyResponse> Babies,
    HouseholdPreferencesResponse Preferences);

/// <summary>
/// Tracking preferences as carried on a household read/mutation response. Embedded in
/// <see cref="HouseholdResponse"/> rather than served from its own endpoint so the client's home
/// screen gets them on a request it already makes.
/// </summary>
/// <param name="TrackSleep">Whether sleep is offered on the home screen.</param>
/// <param name="TrackFeed">Whether feeds are offered on the home screen.</param>
/// <param name="TrackDiaper">Whether diapers are offered on the home screen.</param>
/// <param name="TrackVitaminD">Whether vitamin D is offered on the home screen.</param>
/// <param name="TrackDevelopment">Whether the development notes and leaps are offered at all.</param>
/// <param name="VitaminDWarningEnabled">Whether an unlogged dose warns at all.</param>
/// <param name="VitaminDWarningHour">Clock hour from which an unlogged dose is flagged late.</param>
public record HouseholdPreferencesResponse(
    bool TrackSleep,
    bool TrackFeed,
    bool TrackDiaper,
    bool TrackVitaminD,
    bool TrackDevelopment,
    bool VitaminDWarningEnabled,
    int VitaminDWarningHour);

/// <summary>
/// Request body for <c>PUT /households/current/preferences</c>. A full replacement rather than a
/// patch: the client always holds the complete set, and last-write-wins is easier to reason about
/// when two caregivers edit at once.
/// </summary>
/// <param name="TrackSleep">Whether sleep is offered on the home screen.</param>
/// <param name="TrackFeed">Whether feeds are offered on the home screen.</param>
/// <param name="TrackDiaper">Whether diapers are offered on the home screen.</param>
/// <param name="TrackVitaminD">Whether vitamin D is offered on the home screen.</param>
/// <param name="TrackDevelopment">Whether the development notes and leaps are offered at all.</param>
/// <param name="VitaminDWarningEnabled">Whether an unlogged dose warns at all.</param>
/// <param name="VitaminDWarningHour">Clock hour from which an unlogged dose is flagged late.</param>
public record HouseholdPreferencesRequest(
    bool TrackSleep,
    bool TrackFeed,
    bool TrackDiaper,
    bool TrackVitaminD,
    bool TrackDevelopment,
    bool VitaminDWarningEnabled,
    int VitaminDWarningHour)
{
    /// <summary>Maps the wire shape onto the domain value record (range checks live there).</summary>
    public HouseholdPreferences ToPreferences() =>
        new(
            TrackSleep,
            TrackFeed,
            TrackDiaper,
            TrackVitaminD,
            TrackDevelopment,
            VitaminDWarningEnabled,
            VitaminDWarningHour);
}

/// <summary>Response body for an invite-code rotation.</summary>
/// <param name="InviteCode">The new invite code.</param>
public record InviteCodeResponse(string InviteCode);

/// <summary>Household member payload.</summary>
/// <param name="UserId">User id.</param>
/// <param name="Name">Display name.</param>
/// <param name="IsAdmin">Whether member is an admin.</param>
/// <param name="JoinedAt">UTC instant the member joined the household.</param>
public record MemberResponse(Guid UserId, string? Name, bool IsAdmin, DateTimeOffset JoinedAt);

/// <summary>Baby payload as embedded in household responses.</summary>
/// <param name="Id">Baby id.</param>
/// <param name="Name">Baby name.</param>
/// <param name="BirthDate">Baby birth date.</param>
/// <param name="AvatarColor">Baby avatar color.</param>
public record HouseholdBabyResponse(Guid Id, string Name, DateOnly BirthDate, AvatarColor AvatarColor);
