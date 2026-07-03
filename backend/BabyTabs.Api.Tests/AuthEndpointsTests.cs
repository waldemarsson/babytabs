namespace BabyTabs.Api.Tests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;

/// <summary>Integration tests for the magic-link signup/login flow (<c>/api/auth/*</c>).</summary>
public class AuthEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public AuthEndpointsTests(AuthApiFactory factory) => _factory = factory;

    /// <summary>Requesting a link for a new email creates the account and returns a usable token.</summary>
    [Fact]
    public async Task RequestLinkForNewEmailReturnsToken()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync("/api/auth/request-link", new RequestLinkRequest($"new-{Guid.NewGuid()}@example.com"));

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

        var response = await client.PostAsJsonAsync("/api/auth/request-link", new RequestLinkRequest("not-an-email"));

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    /// <summary>Full happy path: request a link, verify it, then use the resulting cookie session.</summary>
    [Fact]
    public async Task VerifyWithValidTokenSignsInAndAllowsMe()
    {
        var email = $"verify-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        var linkResponse = await client.PostAsJsonAsync("/api/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;

        var verifyResponse = await client.PostAsJsonAsync("/api/auth/verify", new VerifyRequest(token));
        Assert.Equal(HttpStatusCode.OK, verifyResponse.StatusCode);

        var meResponse = await client.GetAsync("/api/auth/me");
        Assert.Equal(HttpStatusCode.OK, meResponse.StatusCode);
        var me = await meResponse.Content.ReadFromJsonAsync<MeResponse>();
        Assert.Equal(email, me!.Email);
    }

    /// <summary>A token that was never issued is rejected.</summary>
    [Fact]
    public async Task VerifyWithUnknownTokenReturnsUnauthorized()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync("/api/auth/verify", new VerifyRequest("not-a-real-token"));

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>A token can only be exchanged once; the second attempt is rejected.</summary>
    [Fact]
    public async Task VerifyReplayedTokenReturnsUnauthorized()
    {
        var email = $"replay-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;

        var first = await client.PostAsJsonAsync("/api/auth/verify", new VerifyRequest(token));
        var second = await client.PostAsJsonAsync("/api/auth/verify", new VerifyRequest(token));

        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, second.StatusCode);
    }

    /// <summary>Tokens expire after their TTL (15 min); an expired token is rejected.</summary>
    [Fact]
    public async Task VerifyExpiredTokenReturnsUnauthorized()
    {
        var email = $"expired-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(16));

        var response = await client.PostAsJsonAsync("/api/auth/verify", new VerifyRequest(token));

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>Without a session, <c>/api/auth/me</c> is unauthorized.</summary>
    [Fact]
    public async Task MeWithoutSessionReturnsUnauthorized()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/api/auth/me");

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>Logging out clears the session so <c>/api/auth/me</c> stops working.</summary>
    [Fact]
    public async Task LogoutClearsSession()
    {
        var email = $"logout-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;
        _ = await client.PostAsJsonAsync("/api/auth/verify", new VerifyRequest(token));

        var logoutResponse = await client.PostAsync("/api/auth/logout", content: null);
        Assert.Equal(HttpStatusCode.OK, logoutResponse.StatusCode);

        var meResponse = await client.GetAsync("/api/auth/me");
        Assert.Equal(HttpStatusCode.Unauthorized, meResponse.StatusCode);
    }
}
