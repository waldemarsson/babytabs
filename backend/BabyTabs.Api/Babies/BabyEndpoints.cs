namespace BabyTabs.Api.Babies;

using System.Security.Claims;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Households;

/// <summary>Maps baby endpoints under <c>/babies</c>.</summary>
public static class BabyEndpoints
{
    /// <summary>Registers the baby endpoint group.</summary>
    public static IEndpointRouteBuilder MapBabyEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints
            .MapGroup("/babies")
            .RequireAuthorization();

        _ = group.MapPost("/", AddBabyAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapGet("/{babyId:guid}", GetBabyAsync);

        _ = group.MapPatch("/{babyId:guid}", UpdateBabyAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        _ = group.MapDelete("/{babyId:guid}", RemoveBabyAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>();

        return endpoints;
    }

    private static async Task<IResult> AddBabyAsync(
        AddBabyRequest request,
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        if (string.IsNullOrWhiteSpace(request.Name))
        {
            return ValidationException.ForField("name", "Name is required.").ToProblem();
        }

        var result = await householdService.AddBabyAsync(
            userId,
            request.Name,
            request.BirthDate,
            request.AvatarColor,
            cancellationToken);
        return await result.ToHttpResultAsync(baby => Task.FromResult(Results.Ok(new BabyResponse(
                baby.Id,
                baby.Name,
                baby.BirthDate,
                baby.AvatarColor))));
    }

    private static async Task<IResult> GetBabyAsync(
        Guid babyId,
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.GetBabyAsync(userId, babyId, cancellationToken);
        return await result.ToHttpResultAsync(baby => Task.FromResult(Results.Ok(new BabyResponse(
                baby.Id,
                baby.Name,
                baby.BirthDate,
                baby.AvatarColor))));
    }

    private static async Task<IResult> UpdateBabyAsync(
        Guid babyId,
        UpdateBabyRequest request,
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        if (string.IsNullOrWhiteSpace(request.Name))
        {
            return ValidationException.ForField("name", "Name is required.").ToProblem();
        }

        var result = await householdService.UpdateBabyAsync(
            userId,
            babyId,
            request.Name,
            request.BirthDate,
            request.AvatarColor,
            cancellationToken);
        return await result.ToHttpResultAsync(baby => Task.FromResult(Results.Ok(new BabyResponse(
                baby.Id,
                baby.Name,
                baby.BirthDate,
                baby.AvatarColor))));
    }

    private static async Task<IResult> RemoveBabyAsync(
        Guid babyId,
        ClaimsPrincipal user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var result = await householdService.RemoveBabyAsync(userId, babyId, cancellationToken);
        return await result.ToHttpResultAsync(_ => Task.FromResult(Results.Ok()));
    }

    private static bool TryGetUserId(ClaimsPrincipal user, out Guid userId) =>
        Guid.TryParse(user.FindFirstValue(ClaimTypes.NameIdentifier), out userId);
}

/// <summary>Request body for <c>POST /babies</c>.</summary>
/// <param name="Name">Baby name.</param>
/// <param name="BirthDate">Baby birth date.</param>
/// <param name="AvatarColor">Baby avatar swatch.</param>
public record AddBabyRequest(string Name, DateOnly BirthDate, AvatarColor AvatarColor);

/// <summary>Request body for <c>PATCH /babies/{babyId}</c>.</summary>
/// <param name="Name">Baby name.</param>
/// <param name="BirthDate">Baby birth date.</param>
/// <param name="AvatarColor">Baby avatar swatch.</param>
public record UpdateBabyRequest(string Name, DateOnly BirthDate, AvatarColor AvatarColor);

/// <summary>Response body for a baby read/mutation operation.</summary>
/// <param name="Id">Baby id.</param>
/// <param name="Name">Baby name.</param>
/// <param name="BirthDate">Birth date.</param>
/// <param name="AvatarColor">Avatar swatch.</param>
public record BabyResponse(Guid Id, string Name, DateOnly BirthDate, AvatarColor AvatarColor);
