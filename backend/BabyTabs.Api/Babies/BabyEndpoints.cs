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
            .RequireAntiforgeryToken()
            .Produces<BabyResponse>()
            .ProducesProblem(StatusCodes.Status409Conflict)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapGet("/{babyId:guid}", GetBabyAsync)
            .Produces<BabyResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound);

        _ = group.MapPatch("/{babyId:guid}", UpdateBabyAsync)
            .RequireAntiforgeryToken()
            .Produces<BabyResponse>()
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapDelete("/{babyId:guid}", RemoveBabyAsync)
            .RequireAntiforgeryToken()
            .Produces(StatusCodes.Status200OK)
            .ProducesProblem(StatusCodes.Status403Forbidden)
            .ProducesProblem(StatusCodes.Status404NotFound);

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

        if (TryValidateDueDate(request.BirthDate, request.DueDate, out var addDueDateError))
        {
            return addDueDateError!.ToProblem();
        }

        if (!Enum.IsDefined(request.AvatarColor))
        {
            return InvalidAvatarColor().ToProblem();
        }

        var result = await householdService.AddBabyAsync(
            userId,
            request.Name,
            request.BirthDate,
            request.DueDate,
            request.AvatarColor,
            cancellationToken);
        return await result.ToHttpResultAsync(baby => Task.FromResult(Results.Ok(new BabyResponse(
                baby.Id,
                baby.Name,
                baby.BirthDate,
                baby.DueDate,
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
                baby.DueDate,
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

        if (TryValidateDueDate(request.BirthDate, request.DueDate, out var updateDueDateError))
        {
            return updateDueDateError!.ToProblem();
        }

        if (!Enum.IsDefined(request.AvatarColor))
        {
            return InvalidAvatarColor().ToProblem();
        }

        var result = await householdService.UpdateBabyAsync(
            userId,
            babyId,
            request.Name,
            request.BirthDate,
            request.DueDate,
            request.AvatarColor,
            cancellationToken);
        return await result.ToHttpResultAsync(baby => Task.FromResult(Results.Ok(new BabyResponse(
                baby.Id,
                baby.Name,
                baby.BirthDate,
                baby.DueDate,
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

    // The enum converter also accepts integers, so an undefined number would otherwise be stored.
    private static ValidationException InvalidAvatarColor() =>
        ValidationException.ForField("avatarColor", "Avatar color is not a recognised value.");

    /// <summary>
    /// How far a due date may sit from the birth date in either direction. A gestation can end
    /// months early or a couple of weeks late, so the bound is generous — it exists to catch a
    /// mistyped year, not to second-guess an obstetric history.
    /// </summary>
    private const int MaxDueDateOffsetDays = 60;

    /// <summary>
    /// Rejects a due date that cannot describe this baby. Returns <see langword="true"/> when the
    /// request should be refused, with <paramref name="error"/> set.
    /// </summary>
    /// <remarks>
    /// Both failures are field-scoped on <c>dueDate</c> deliberately: an unscoped
    /// <see cref="ValidationException"/> surfaces to the caregiver as the bare status title rather
    /// than as the sentence written here (see the API-design reference).
    ///
    /// A null due date is always accepted — it is the normal state for every baby that predates
    /// this feature, and for anyone who does not remember the date.
    /// </remarks>
    private static bool TryValidateDueDate(
        DateOnly birthDate,
        DateOnly? dueDate,
        out ValidationException? error)
    {
        error = null;
        if (dueDate is not { } due)
        {
            return false;
        }

        var offsetDays = Math.Abs(due.DayNumber - birthDate.DayNumber);
        if (offsetDays > MaxDueDateOffsetDays)
        {
            error = ValidationException.ForField(
                "dueDate",
                $"Due date must be within {MaxDueDateOffsetDays} days of the birth date.");
            return true;
        }

        return false;
    }
}

/// <summary>Request body for <c>POST /babies</c>.</summary>
/// <param name="Name">Baby name.</param>
/// <param name="BirthDate">Baby birth date.</param>
/// <param name="DueDate">Expected due date. Optional — omit or send null when not known.</param>
/// <param name="AvatarColor">Baby avatar swatch.</param>
public record AddBabyRequest(string Name, DateOnly BirthDate, DateOnly? DueDate, AvatarColor AvatarColor);

/// <summary>Request body for <c>PATCH /babies/{babyId}</c>.</summary>
/// <param name="Name">Baby name.</param>
/// <param name="BirthDate">Baby birth date.</param>
/// <param name="DueDate">Expected due date, or null to clear a previously set one.</param>
/// <param name="AvatarColor">Baby avatar swatch.</param>
public record UpdateBabyRequest(string Name, DateOnly BirthDate, DateOnly? DueDate, AvatarColor AvatarColor);

/// <summary>Response body for a baby read/mutation operation.</summary>
/// <param name="Id">Baby id.</param>
/// <param name="Name">Baby name.</param>
/// <param name="BirthDate">Birth date.</param>
/// <param name="DueDate">Expected due date, or null when none was supplied.</param>
/// <param name="AvatarColor">Avatar swatch.</param>
public record BabyResponse(Guid Id, string Name, DateOnly BirthDate, DateOnly? DueDate, AvatarColor AvatarColor);
