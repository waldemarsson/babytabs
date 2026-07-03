namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using Microsoft.AspNetCore.Mvc;

/// <summary>Integration tests for the magic-link signup/login flow (<c>/api/v1/auth/*</c>).</summary>
public class AuthEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public AuthEndpointsTests(AuthApiFactory factory) => _factory = factory;

    /// <summary>Requesting a link for a new email creates the account and returns a usable token.</summary>
    [Fact]
    public async Task RequestLinkForNewEmailReturnsToken()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest($"new-{Guid.NewGuid()}@example.com"));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<RequestLinkResponse>();
        Assert.False(string.IsNullOrWhiteSpace(body!.Token));
        Assert.Contains(body.Token, body.MagicLink);
    }

    /// <summary>An empty/invalid email is rejected before a token is issued.</summary>
    [Fact]
    public async Task RequestLinkWithInvalidEmailReturnsValidationProblem()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest("not-an-email"));

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>();
        Assert.True(problem!.Errors.ContainsKey("email"));
    }

    /// <summary>Full happy path: request a link, verify it, then use the resulting cookie session.</summary>
    [Fact]
    public async Task VerifyWithValidTokenSignsInAndAllowsMe()
    {
        var email = $"verify-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;

        var verifyResponse = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));
        Assert.Equal(HttpStatusCode.OK, verifyResponse.StatusCode);

        var meResponse = await client.GetAsync("/api/v1/auth/me");
        Assert.Equal(HttpStatusCode.OK, meResponse.StatusCode);
        var me = await meResponse.Content.ReadFromJsonAsync<MeResponse>();
        Assert.Equal(email, me!.Email);
    }

    /// <summary>A token that was never issued is rejected.</summary>
    [Fact]
    public async Task VerifyWithUnknownTokenReturnsUnauthorized()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest("not-a-real-token"));

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>A token can only be exchanged once; the second attempt is rejected.</summary>
    [Fact]
    public async Task VerifyReplayedTokenReturnsUnauthorized()
    {
        var email = $"replay-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;

        var first = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));
        var second = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));

        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, second.StatusCode);
    }

    /// <summary>Tokens expire after their TTL (15 min); an expired token is rejected.</summary>
    [Fact]
    public async Task VerifyExpiredTokenReturnsUnauthorized()
    {
        var email = $"expired-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(16));

        var response = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>Without a session, <c>/api/v1/auth/me</c> is unauthorized.</summary>
    [Fact]
    public async Task MeWithoutSessionReturnsUnauthorized()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/api/v1/auth/me");

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>Logging out clears the session so <c>/api/v1/auth/me</c> stops working.</summary>
    [Fact]
    public async Task LogoutClearsSession()
    {
        var email = $"logout-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;
        _ = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));

        // Logout is CSRF-protected: fetch a request token and echo it back in the header.
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var logoutRequest = new HttpRequestMessage(HttpMethod.Post, "/api/v1/auth/logout");
        logoutRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        var logoutResponse = await client.SendAsync(logoutRequest);
        Assert.Equal(HttpStatusCode.OK, logoutResponse.StatusCode);

        var meResponse = await client.GetAsync("/api/v1/auth/me");
        Assert.Equal(HttpStatusCode.Unauthorized, meResponse.StatusCode);
    }

    /// <summary>Logout without a CSRF token is rejected (antiforgery filter).</summary>
    [Fact]
    public async Task LogoutWithoutAntiforgeryTokenReturnsBadRequest()
    {
        var email = $"csrf-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;
        _ = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));

        var logoutResponse = await client.PostAsync("/api/v1/auth/logout", content: null);

        Assert.Equal(HttpStatusCode.BadRequest, logoutResponse.StatusCode);
    }
}
