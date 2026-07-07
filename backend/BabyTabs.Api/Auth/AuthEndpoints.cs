namespace BabyTabs.Api.Auth;

using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using BabyTabs.Api.Constants;
using BabyTabs.Api.Http;
using BabyTabs.Api.Options;
using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Households;
using Microsoft.AspNetCore.Antiforgery;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.Extensions.Options;

/// <summary>Maps the <c>/auth/*</c> endpoints backing passwordless (magic-link) login.</summary>
public static class AuthEndpoints
{
    /// <summary>Maps the magic-link auth endpoints onto the supplied (versioned) route group.</summary>
    public static IEndpointRouteBuilder MapAuthEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints.MapGroup("/auth");

        _ = group.MapGet("/antiforgery", GetAntiforgeryToken);

        _ = group.MapPost("/request-link", RequestLinkAsync)
            .RequireRateLimiting(RateLimitPolicies.MagicLinkRequest);

        _ = group.MapPost("/verify", VerifyAsync);

        _ = group.MapPost("/logout", (Delegate)LogoutAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>()
            .RequireAuthorization();

        _ = group.MapGet("/me", Me)
            .RequireAuthorization();

        _ = group.MapPatch("/me", UpdateMeAsync)
            .AddEndpointFilter<AntiforgeryEndpointFilter>()
            .RequireAuthorization();

        return endpoints;
    }

    private static IResult GetAntiforgeryToken(HttpContext httpContext, IAntiforgery antiforgery)
    {
        // Sets the (HttpOnly) antiforgery cookie and returns the matching request token for the
        // SPA to echo back in the X-CSRF-TOKEN header on state-changing requests.
        var tokens = antiforgery.GetAndStoreTokens(httpContext);
        return Results.Ok(new AntiforgeryTokenResponse(tokens.RequestToken!));
    }

    private static async Task<IResult> RequestLinkAsync(
        RequestLinkRequest request,
        IMagicLinkTokenService tokenService,
        HttpRequest httpRequest,
        CancellationToken cancellationToken)
    {
        if (!TryValidateEmail(request.Email, out var validationError))
        {
            return Domain.Common.ValidationException.ForField("email", validationError!).ToProblem();
        }

        var rawToken = await tokenService.IssueTokenAsync(request.Email, cancellationToken);

        // MVP: the magic link is returned directly in the response for the client to display.
        // Later this becomes an email send instead, and this field goes away.
        var origin = $"{httpRequest.Scheme}://{httpRequest.Host}";
        var magicLink = $"{origin}/auth/verify?token={Uri.EscapeDataString(rawToken)}";

        return Results.Ok(new RequestLinkResponse(rawToken, magicLink));
    }

    private static async Task<IResult> VerifyAsync(
        VerifyRequest request,
        IMagicLinkTokenService tokenService,
        IHouseholdService householdService,
        HttpContext httpContext,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Token))
        {
            return Domain.Common.ValidationException.ForField("token", "Token is required.").ToProblem();
        }

        var result = await tokenService.ConsumeTokenAsync(request.Token, cancellationToken);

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

        if (!TryValidateTimezone(request.Timezone, out var timezoneError))
        {
            return Domain.Common.ValidationException.ForField("timezone", timezoneError!).ToProblem();
        }

        var result = await userService.UpdateProfileAsync(
            userId,
            request.Name,
            request.Language,
            request.Timezone,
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

        return new MeResponse(user.Id, user.Email, user.Name, user.Language, user.Timezone, household);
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

    private static bool TryValidateTimezone(string timezone, out string? error)
    {
        if (string.IsNullOrWhiteSpace(timezone) || !TimeZoneInfo.TryFindSystemTimeZoneById(timezone, out _))
        {
            error = "Timezone is not a recognized IANA timezone name.";
            return false;
        }

        error = null;
        return true;
    }

    private static bool TryGetUserId(ClaimsPrincipal user, out Guid userId) =>
        Guid.TryParse(user.FindFirstValue(ClaimTypes.NameIdentifier), out userId);
}

/// <summary>Request body for <c>POST /auth/request-link</c>.</summary>
/// <param name="Email">The email address to issue a magic link for.</param>
public record RequestLinkRequest(string Email);

/// <summary>Response body for <c>POST /auth/request-link</c> (MVP: token returned inline).</summary>
/// <param name="Token">The raw magic-link token.</param>
/// <param name="MagicLink">A ready-to-use verification link containing the token.</param>
public record RequestLinkResponse(string Token, string MagicLink);

/// <summary>Request body for <c>POST /auth/verify</c>.</summary>
/// <param name="Token">The raw magic-link token to exchange for a session.</param>
public record VerifyRequest(string Token);

/// <summary>Identity payload for the current session.</summary>
/// <param name="Id">The authenticated user's id.</param>
/// <param name="Email">The authenticated user's email.</param>
/// <param name="Name">The authenticated user's display name, if completed onboarding.</param>
/// <param name="Language">The user's preferred UI language.</param>
/// <param name="Timezone">The user's preferred IANA timezone name.</param>
/// <param name="Household">A lightweight household summary, or <see langword="null"/> pre-household.</param>
public record MeResponse(
    Guid Id,
    string Email,
    string? Name,
    string Language,
    string Timezone,
    HouseholdSummaryResponse? Household);

/// <summary>Lightweight household summary embedded in <see cref="MeResponse"/>.</summary>
/// <param name="Id">Household id.</param>
/// <param name="MemberCount">Number of members in the household.</param>
/// <param name="BabyCount">Number of babies in the household.</param>
public record HouseholdSummaryResponse(Guid Id, int MemberCount, int BabyCount);

/// <summary>Request body for <c>PATCH /auth/me</c> (whole-profile replace, not a partial patch).</summary>
/// <param name="Name">The display name to persist for the authenticated user.</param>
/// <param name="Language">The preferred UI language to persist.</param>
/// <param name="Timezone">The preferred IANA timezone name to persist.</param>
public record UpdateMeRequest(string Name, string Language, string Timezone);

/// <summary>Response body for <c>GET /auth/antiforgery</c>.</summary>
/// <param name="Token">The antiforgery request token to send in the X-CSRF-TOKEN header.</param>
public record AntiforgeryTokenResponse(string Token);
