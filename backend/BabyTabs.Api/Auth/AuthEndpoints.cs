namespace BabyTabs.Api.Auth;

using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using BabyTabs.Api.Constants;
using BabyTabs.Api.Http;
using BabyTabs.Api.Options;
using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Email;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Auth;
using BabyTabs.Infrastructure.Email;
using Microsoft.AspNetCore.Antiforgery;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.Extensions.Options;

/// <summary>Maps the <c>/auth/*</c> endpoints backing passwordless (emailed login code) sign-in.</summary>
public static class AuthEndpoints
{
    /// <summary>Maps the login-code auth endpoints onto the supplied (versioned) route group.</summary>
    public static IEndpointRouteBuilder MapAuthEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints.MapGroup("/auth");

        _ = group.MapGet("/antiforgery", GetAntiforgeryToken)
            .Produces<AntiforgeryTokenResponse>();

        _ = group.MapPost("/request-code", RequestCodeAsync)
            .RequireRateLimiting(RateLimitPolicies.LoginCodeRequest)
            .Produces(StatusCodes.Status200OK)
            .Produces(StatusCodes.Status400BadRequest)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity)
            .ProducesProblem(StatusCodes.Status429TooManyRequests)
            .ProducesProblem(StatusCodes.Status502BadGateway);

        _ = group.MapPost("/verify", VerifyAsync)
            .RequireRateLimiting(RateLimitPolicies.LoginCodeVerify)
            .Produces<MeResponse>()
            .Produces(StatusCodes.Status400BadRequest)
            .ProducesProblem(StatusCodes.Status401Unauthorized)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        _ = group.MapPost("/logout", (Delegate)LogoutAsync)
            .RequireAntiforgeryToken()
            .RequireAuthorization()
            .Produces(StatusCodes.Status200OK);

        _ = group.MapGet("/me", Me)
            .RequireAuthorization()
            .Produces<MeResponse>();

        _ = group.MapPatch("/me", UpdateMeAsync)
            .RequireAntiforgeryToken()
            .RequireAuthorization()
            .Produces<MeResponse>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesValidationProblem(StatusCodes.Status422UnprocessableEntity);

        return endpoints;
    }

    private static IResult GetAntiforgeryToken(HttpContext httpContext, IAntiforgery antiforgery)
    {
        // Sets the (HttpOnly) antiforgery cookie and returns the matching request token for the
        // SPA to echo back in the X-CSRF-TOKEN header on state-changing requests.
        var tokens = antiforgery.GetAndStoreTokens(httpContext);
        return Results.Ok(new AntiforgeryTokenResponse(tokens.RequestToken!));
    }

    private static async Task<IResult> RequestCodeAsync(
        RequestCodeRequest request,
        ILoginCodeService codeService,
        IEmailSender emailSender,
        LoginCodeAddressLimiter addressLimiter,
        IOptions<LoginCodeOptions> loginCodeOptions,
        ILogger<Program> logger,
        CancellationToken cancellationToken)
    {
        if (!TryValidateEmail(request.Email, out var validationError))
        {
            return Domain.Common.ValidationException.ForField("email", validationError!).ToProblem();
        }

        // The per-IP limiter on this endpoint caps one client; this caps one mailbox, which is a
        // different victim. Checked before issuing, so a refused request neither sends mail nor
        // invalidates the code the address may already be holding.
        if (!await addressLimiter.TryAcquireAsync(request.Email, cancellationToken))
        {
            return Results.Problem(
                title: "Too many codes have been requested for this address.",
                detail: "Try again in a few minutes.",
                statusCode: StatusCodes.Status429TooManyRequests);
        }

        var code = await codeService.IssueCodeAsync(request.Email, cancellationToken);

        // The response carries no credential material, in any environment: the code reaches the
        // user only through their mailbox. Issuance already happened, so a failed send leaves an
        // unused code behind to expire on its own — cheaper than trying to unwind it.
        try
        {
            await emailSender.SendAsync(
                LoginCodeEmail.Build(request.Email, code, loginCodeOptions.Value.CodeLifetime),
                cancellationToken);
        }
        catch (EmailSendException ex)
        {
            logger.LogError(ex, "Failed to send a login code.");
            return Results.Problem(
                title: "The login code could not be sent.",
                detail: "Try again in a moment.",
                statusCode: StatusCodes.Status502BadGateway);
        }

        return Results.Ok();
    }

    private static async Task<IResult> VerifyAsync(
        VerifyRequest request,
        ILoginCodeService codeService,
        IHouseholdService householdService,
        HttpContext httpContext,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Email) || string.IsNullOrWhiteSpace(request.Code))
        {
            return Domain.Common.ValidationException
                .ForField("code", "Email and code are required.")
                .ToProblem();
        }

        var result = await codeService.ConsumeCodeAsync(request.Email, request.Code, cancellationToken);

        return await result.ToHttpResultAsync(async user =>
        {
            var claims = new List<Claim>
            {
                new(ClaimTypes.NameIdentifier, user.Id.ToString()),
                new(ClaimTypes.Email, user.Email)
            };
            var identity = new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme);

            // IsPersistent: without it the cookie has no Max-Age/Expires and browsers drop it
            // on close, even though the auth ticket (ExpireTimeSpan, 30 days) is still valid
            // server-side. Persistent + sliding expiration keeps users signed in across sessions.
            var properties = new AuthenticationProperties { IsPersistent = true };
            await httpContext.SignInAsync(
                CookieAuthenticationDefaults.AuthenticationScheme,
                new ClaimsPrincipal(identity),
                properties);

            return Results.Ok(await BuildMeResponseAsync(user, householdService, cancellationToken));
        });
    }

    private static async Task<IResult> LogoutAsync(HttpContext httpContext)
    {
        await httpContext.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
        return Results.Ok();
    }

    private static async Task<IResult> Me(
        ClaimsPrincipal user,
        IUserService userService,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var me = await userService.GetByIdAsync(userId, cancellationToken);
        return me is null
            ? Results.Unauthorized()
            : Results.Ok(await BuildMeResponseAsync(me, householdService, cancellationToken));
    }

    private static async Task<IResult> UpdateMeAsync(
        UpdateMeRequest request,
        ClaimsPrincipal user,
        IUserService userService,
        IHouseholdService householdService,
        IOptions<SupportedLanguagesOptions> supportedLanguages,
        CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        if (!TryValidateName(request.Name, out var validationError))
        {
            return Domain.Common.ValidationException.ForField("name", validationError!).ToProblem();
        }

        if (!TryValidateLanguage(request.Language, supportedLanguages.Value, out var languageError))
        {
            return Domain.Common.ValidationException.ForField("language", languageError!).ToProblem();
        }

        var result = await userService.UpdateProfileAsync(
            userId,
            request.Name,
            request.Language,
            cancellationToken);
        return await result.ToHttpResultAsync(async updatedUser =>
            Results.Ok(await BuildMeResponseAsync(updatedUser, householdService, cancellationToken)));
    }

    private static async Task<MeResponse> BuildMeResponseAsync(
        User user,
        IHouseholdService householdService,
        CancellationToken cancellationToken)
    {
        var summary = await householdService.GetHouseholdSummaryAsync(user.Id, cancellationToken);
        var household = summary is null
            ? null
            : new HouseholdSummaryResponse(summary.Id, summary.MemberCount, summary.BabyCount);

        return new MeResponse(user.Id, user.Email, user.Name, user.Language, household);
    }

    private static bool TryValidateEmail(string email, out string? error)
    {
        if (string.IsNullOrWhiteSpace(email))
        {
            error = "Email is required.";
            return false;
        }

        if (!new EmailAddressAttribute().IsValid(email))
        {
            error = "Email is not a valid address.";
            return false;
        }

        error = null;
        return true;
    }

    private static bool TryValidateName(string name, out string? error)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            error = "Name is required.";
            return false;
        }

        error = null;
        return true;
    }

    // Accepted languages come from the SupportedLanguages config section (see
    // BabyTabs.Api.Options.SupportedLanguagesOptions), which should be kept in sync with the
    // frontend's registered locale set (`getAvailableLocales()` in
    // `frontend/src/lib/i18n/state.svelte.ts`).
    private static bool TryValidateLanguage(string language, SupportedLanguagesOptions options, out string? error)
    {
        if (string.IsNullOrWhiteSpace(language) ||
            !options.Languages.Contains(language, StringComparer.OrdinalIgnoreCase))
        {
            error = "Language is not a supported locale.";
            return false;
        }

        error = null;
        return true;
    }

    private static bool TryGetUserId(ClaimsPrincipal user, out Guid userId) =>
        Guid.TryParse(user.FindFirstValue(ClaimTypes.NameIdentifier), out userId);
}

/// <summary>Request body for <c>POST /auth/request-code</c>.</summary>
/// <param name="Email">The email address to send a login code to.</param>
public record RequestCodeRequest(string Email);

/// <summary>
/// Request body for <c>POST /auth/verify</c>. Carries the email as well as the code because six
/// digits are not unique across accounts — the code alone identifies nobody.
/// </summary>
/// <param name="Email">The address the code was sent to.</param>
/// <param name="Code">The six-digit code to exchange for a session.</param>
public record VerifyRequest(string Email, string Code);

/// <summary>Identity payload for the current session.</summary>
/// <param name="Id">The authenticated user's id.</param>
/// <param name="Email">The authenticated user's email.</param>
/// <param name="Name">The authenticated user's display name, if completed onboarding.</param>
/// <param name="Language">The user's preferred UI language.</param>
/// <param name="Household">A lightweight household summary, or <see langword="null"/> pre-household.</param>
public record MeResponse(
    Guid Id,
    string Email,
    string? Name,
    string Language,
    HouseholdSummaryResponse? Household);

/// <summary>Lightweight household summary embedded in <see cref="MeResponse"/>.</summary>
/// <param name="Id">Household id.</param>
/// <param name="MemberCount">Number of members in the household.</param>
/// <param name="BabyCount">Number of babies in the household.</param>
public record HouseholdSummaryResponse(Guid Id, int MemberCount, int BabyCount);

/// <summary>Request body for <c>PATCH /auth/me</c> (whole-profile replace, not a partial patch).</summary>
/// <param name="Name">The display name to persist for the authenticated user.</param>
/// <param name="Language">The preferred UI language to persist.</param>
public record UpdateMeRequest(string Name, string Language);

/// <summary>Response body for <c>GET /auth/antiforgery</c>.</summary>
/// <param name="Token">The antiforgery request token to send in the X-CSRF-TOKEN header.</param>
public record AntiforgeryTokenResponse(string Token);
