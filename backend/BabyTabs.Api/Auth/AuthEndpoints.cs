namespace BabyTabs.Api.Auth;

using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;

/// <summary>Maps the <c>/api/auth/*</c> endpoints backing passwordless (magic-link) login.</summary>
public static class AuthEndpoints
{
    public static IEndpointRouteBuilder MapAuthEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var group = endpoints.MapGroup("/api/auth");

        _ = group.MapPost("/request-link", (RequestLinkRequest request, MagicLinkTokenService tokenService, HttpRequest httpRequest, CancellationToken cancellationToken) =>
            RequestLinkAsync(request, tokenService, httpRequest, cancellationToken));
        _ = group.MapPost("/verify", (VerifyRequest request, MagicLinkTokenService tokenService, HttpContext httpContext, CancellationToken cancellationToken) =>
            VerifyAsync(request, tokenService, httpContext, cancellationToken));
        _ = group.MapPost("/logout", (HttpContext httpContext, CancellationToken cancellationToken) => LogoutAsync(httpContext));
        _ = group.MapGet("/me", (ClaimsPrincipal user) => Me(user));

        return endpoints;
    }

    private static async Task<IResult> RequestLinkAsync(
        RequestLinkRequest request,
        MagicLinkTokenService tokenService,
        HttpRequest httpRequest,
        CancellationToken cancellationToken)
    {
        if (!TryValidateEmail(request.Email, out var validationError))
        {
            return Results.ValidationProblem(new Dictionary<string, string[]>
            {
                ["email"] = [validationError!],
            });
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
        MagicLinkTokenService tokenService,
        HttpContext httpContext,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(request.Token))
        {
            return Results.ValidationProblem(new Dictionary<string, string[]>
            {
                ["token"] = ["Token is required."],
            });
        }

        var user = await tokenService.ConsumeTokenAsync(request.Token, cancellationToken);
        if (user is null)
        {
            return Results.Unauthorized();
        }

        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, user.Id.ToString()),
            new(ClaimTypes.Email, user.Email),
        };
        var identity = new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme);
        await httpContext.SignInAsync(CookieAuthenticationDefaults.AuthenticationScheme, new ClaimsPrincipal(identity));

        return Results.Ok(new MeResponse(user.Email));
    }

    private static async Task<IResult> LogoutAsync(HttpContext httpContext)
    {
        await httpContext.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
        return Results.Ok();
    }

    private static IResult Me(ClaimsPrincipal user)
    {
        var email = user.FindFirstValue(ClaimTypes.Email);
        return email is null ? Results.Unauthorized() : Results.Ok(new MeResponse(email));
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
}

public record RequestLinkRequest(string Email);

public record RequestLinkResponse(string Token, string MagicLink);

public record VerifyRequest(string Token);

public record MeResponse(string Email);
