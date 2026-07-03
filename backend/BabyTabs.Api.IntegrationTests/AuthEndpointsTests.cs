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

        var response = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest($"new-{Guid.NewGuid()}@example.com"), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken);
        Assert.False(string.IsNullOrWhiteSpace(body!.Token));
        Assert.Contains(body.Token, body.MagicLink);
    }

    /// <summary>An empty/invalid email is rejected before a token is issued.</summary>
    [Fact]
    public async Task RequestLinkWithInvalidEmailReturnsValidationProblem()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest("not-an-email"), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("email"));
    }

    /// <summary>Full happy path: request a link, verify it, then use the resulting cookie session.</summary>
    [Fact]
    public async Task VerifyWithValidTokenSignsInAndAllowsMe()
    {
        var email = $"verify-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        var verifyResponse = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, verifyResponse.StatusCode);

        var meResponse = await client.GetAsync("/api/v1/auth/me", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, meResponse.StatusCode);
        var me = await meResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal(email, me!.Email);
        Assert.Null(me.Name);
    }

    /// <summary>A token that was never issued is rejected.</summary>
    [Fact]
    public async Task VerifyWithUnknownTokenReturnsUnauthorized()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest("not-a-real-token"), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>A token can only be exchanged once; the second attempt is rejected.</summary>
    [Fact]
    public async Task VerifyReplayedTokenReturnsUnauthorized()
    {
        var email = $"replay-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        var first = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);
        var second = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, second.StatusCode);
    }

    /// <summary>Issuing a newer token for the same email invalidates the older unconsumed one.</summary>
    [Fact]
    public async Task Verify_Should_ReturnUnauthorized_When_TokenWasSupersededByNewerIssuance()
    {
        var email = $"superseded-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        var firstLinkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var firstToken = (await firstLinkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        var secondLinkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var secondToken = (await secondLinkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        Assert.NotEqual(firstToken, secondToken);

        var verifyOlder = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(firstToken), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, verifyOlder.StatusCode);
    }

    /// <summary>After reissuing a token, the newest token still verifies successfully.</summary>
    [Fact]
    public async Task Verify_Should_SignIn_When_UsingNewestTokenAfterReissue()
    {
        var email = $"newest-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        var firstLinkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var firstToken = (await firstLinkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        var secondLinkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var secondToken = (await secondLinkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        Assert.NotEqual(firstToken, secondToken);

        var verifyNewest = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(secondToken), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, verifyNewest.StatusCode);
        var meResponse = await client.GetAsync("/api/v1/auth/me", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, meResponse.StatusCode);
        var me = await meResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal(email, me!.Email);
    }

    /// <summary>A first-ever request for a brand-new email has no prior tokens to delete, so the
    /// issued token verifies normally.</summary>
    [Fact]
    public async Task Verify_Should_SignIn_When_EmailHasNoPriorTokens()
    {
        var email = $"first-ever-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        var verifyResponse = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, verifyResponse.StatusCode);
    }

    /// <summary>Tokens expire after their TTL (15 min); an expired token is rejected.</summary>
    [Fact]
    public async Task VerifyExpiredTokenReturnsUnauthorized()
    {
        var email = $"expired-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(16));

        var response = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>Without a session, <c>/api/v1/auth/me</c> is unauthorized.</summary>
    [Fact]
    public async Task MeWithoutSessionReturnsUnauthorized()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync("/api/v1/auth/me", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>Logging out clears the session so <c>/api/v1/auth/me</c> stops working.</summary>
    [Fact]
    public async Task LogoutClearsSession()
    {
        var email = $"logout-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;
        _ = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);

        // Logout is CSRF-protected: fetch a request token and echo it back in the header.
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var logoutRequest = new HttpRequestMessage(HttpMethod.Post, "/api/v1/auth/logout");
        logoutRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        var logoutResponse = await client.SendAsync(logoutRequest, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, logoutResponse.StatusCode);

        var meResponse = await client.GetAsync("/api/v1/auth/me", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Unauthorized, meResponse.StatusCode);
    }

    /// <summary>Logout without a CSRF token is rejected (antiforgery filter).</summary>
    [Fact]
    public async Task LogoutWithoutAntiforgeryTokenReturnsBadRequest()
    {
        var email = $"csrf-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;
        _ = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);

        var logoutResponse = await client.PostAsync("/api/v1/auth/logout", content: null, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, logoutResponse.StatusCode);
    }

    /// <summary><c>PATCH /auth/me</c> updates and returns the authenticated user's name.</summary>
    [Fact]
    public async Task UpdateMe_Should_ReturnUpdatedProfile_When_NameIsValid()
    {
        var email = $"patch-me-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var token = await RequestAndVerifyAsync(client, email);

        Assert.False(string.IsNullOrWhiteSpace(token));

        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var patchRequest = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new UpdateNameRequest("Baby Tabs"))
        };
        patchRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var patchResponse = await client.SendAsync(patchRequest, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, patchResponse.StatusCode);
        var me = await patchResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal(email, me!.Email);
        Assert.Equal("Baby Tabs", me.Name);
    }

    /// <summary><c>PATCH /auth/me</c> rejects empty/whitespace names with a validation problem.</summary>
    [Fact]
    public async Task UpdateMe_Should_ReturnValidationProblem_When_NameIsWhitespace()
    {
        var email = $"patch-invalid-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await RequestAndVerifyAsync(client, email);

        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var patchRequest = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new UpdateNameRequest("   "))
        };
        patchRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var patchResponse = await client.SendAsync(patchRequest, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patchResponse.StatusCode);
        var problem = await patchResponse.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("name"));
    }

    /// <summary><c>PATCH /auth/me</c> requires an authenticated session.</summary>
    [Fact]
    public async Task UpdateMe_Should_ReturnUnauthorized_When_NoSession()
    {
        var client = _factory.CreateClient();
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var patchRequest = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new UpdateNameRequest("Baby Tabs"))
        };
        patchRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var patchResponse = await client.SendAsync(patchRequest, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, patchResponse.StatusCode);
    }

    /// <summary><c>PATCH /auth/me</c> without a CSRF token is rejected by antiforgery validation.</summary>
    [Fact]
    public async Task UpdateMe_Should_ReturnBadRequest_When_NoAntiforgeryToken()
    {
        var email = $"patch-csrf-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await RequestAndVerifyAsync(client, email);

        var patchResponse = await client.PatchAsJsonAsync("/api/v1/auth/me", new UpdateNameRequest("Baby Tabs"), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, patchResponse.StatusCode);
    }

    private static async Task<string> RequestAndVerifyAsync(HttpClient client, string email)
    {
        var linkResponse = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;
        _ = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));
        return token;
    }
}
