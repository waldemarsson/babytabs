namespace BabyTabs.Api.Households;

using System.Security.Claims;
using BabyTabs.Api.Http;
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
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapGet("/current", GetCurrentHouseholdAsync);

        _ = group.MapPost("/invite", RotateInviteCodeAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapPost("/join", JoinHouseholdAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapPost("/leave", LeaveHouseholdAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapDelete("/members/{userId:guid}", RemoveMemberAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapDelete("/", DeleteHouseholdAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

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
            [.. snapshot.Babies.Select(baby => new HouseholdBabyResponse(baby.Id, baby.Name, baby.BirthDate, baby.AvatarColor))]);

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
public record HouseholdResponse(
    Guid Id,
    string InviteCode,
    IReadOnlyList<MemberResponse> Members,
    IReadOnlyList<HouseholdBabyResponse> Babies);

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
