namespace BabyTabs.Api.Auth;

using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using BabyTabs.Api.Constants;
using BabyTabs.Api.Http;
using BabyTabs.Domain.Auth;
using Microsoft.AspNetCore.Antiforgery;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;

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

            return Results.Ok(new MeResponse(user.Email, user.Name));
        });
    }

    private static async Task<IResult> LogoutAsync(HttpContext httpContext)
    {
        await httpContext.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
        return Results.Ok();
    }

    private static async Task<IResult> Me(ClaimsPrincipal user, IUserService userService, CancellationToken cancellationToken)
    {
        if (!TryGetUserId(user, out var userId))
        {
            return Results.Unauthorized();
        }

        var me = await userService.GetByIdAsync(userId, cancellationToken);
        return me is null ? Results.Unauthorized() : Results.Ok(new MeResponse(me.Email, me.Name));
    }

    private static async Task<IResult> UpdateMeAsync(
        UpdateNameRequest request,
        ClaimsPrincipal user,
        IUserService userService,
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

        var result = await userService.UpdateNameAsync(userId, request.Name, cancellationToken);
        return await result.ToHttpResultAsync(updatedUser =>
            Task.FromResult<IResult>(Results.Ok(new MeResponse(updatedUser.Email, updatedUser.Name))));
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
/// <param name="Email">The authenticated user's email.</param>
/// <param name="Name">The authenticated user's display name, if completed onboarding.</param>
public record MeResponse(string Email, string? Name);

/// <summary>Request body for <c>PATCH /auth/me</c>.</summary>
/// <param name="Name">The display name to persist for the authenticated user.</param>
public record UpdateNameRequest(string Name);

/// <summary>Response body for <c>GET /auth/antiforgery</c>.</summary>
/// <param name="Token">The antiforgery request token to send in the X-CSRF-TOKEN header.</param>
public record AntiforgeryTokenResponse(string Token);
