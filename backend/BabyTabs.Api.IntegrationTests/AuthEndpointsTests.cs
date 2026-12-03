namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using System.Text.RegularExpressions;
using BabyTabs.Api.Auth;
using BabyTabs.Domain.Email;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.TestHost;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

/// <summary>Integration tests for the login-code signup/login flow (<c>/api/v1/auth/*</c>).</summary>
public partial class AuthEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public AuthEndpointsTests(AuthApiFactory factory) => _factory = factory;

    /// <summary>
    /// Requesting a code creates the account and emails a code, and the response body carries no
    /// credential material — the whole point of the change. Asserted on the raw body rather than a
    /// typed record so a re-added field would be caught rather than quietly ignored.
    /// </summary>
    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task RequestCode_Should_EmailACodeAndReturnNoCredential(bool emailAlreadyExists)
    {
        var email = $"new-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        if (emailAlreadyExists)
        {
            _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        }

        var response = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
        Assert.DoesNotContain("token", body, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("code", body, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("http", body, StringComparison.OrdinalIgnoreCase);

        var message = _factory.Emails.LastMessageTo(email);
        Assert.Matches(@"^\d{6}$", _factory.Emails.LastCodeTo(email));
        Assert.DoesNotContain("http", message.TextBody, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("http", message.HtmlBody, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>An empty/invalid email is rejected before a code is issued.</summary>
    [Fact]
    public async Task RequestLinkWithInvalidEmailReturnsValidationProblem()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest("not-an-email"), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("email"));
    }

    /// <summary>Full happy path: request a code, verify it, then use the resulting cookie session.</summary>
    [Fact]
    public async Task VerifyWithValidTokenSignsInAndAllowsMe()
    {
        var email = $"verify-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        var verifyResponse = await client.SignInAsync(_factory, email, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, verifyResponse.StatusCode);

        var meResponse = await client.GetAsync("/api/v1/auth/me", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, meResponse.StatusCode);
        var me = await meResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal(email, me!.Email);
        Assert.Null(me.Name);
        Assert.Equal("en", me.Language);
        Assert.Null(me.Household);
    }

    /// <summary>A code for an address that never requested one is rejected.</summary>
    [Fact]
    public async Task VerifyWithUnknownTokenReturnsUnauthorized()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/verify",
            new VerifyRequest($"unknown-{Guid.NewGuid()}@example.com", "123456"),
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>A missing email or code is a validation failure, not an authentication one.</summary>
    [Theory]
    [InlineData("", "123456")]
    [InlineData("someone@example.com", "")]
    public async Task Verify_Should_ReturnValidationProblem_When_FieldIsMissing(string email, string code)
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/verify",
            new VerifyRequest(email, code),
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
    }

    /// <summary>
    /// An unknown address, a wrong code, and an expired code are indistinguishable to the client.
    /// Any difference here would let an attacker probe which addresses have accounts.
    /// </summary>
    [Fact]
    public async Task Verify_Should_ReturnIdenticalFailures_When_UnknownWrongOrExpired()
    {
        var client = _factory.CreateClient();

        var wrongEmail = $"probe-wrong-{Guid.NewGuid()}@example.com";
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(wrongEmail), TestContext.Current.CancellationToken);
        var wrongCode = WrongCodeFor(_factory.Emails.LastCodeTo(wrongEmail));

        var expiredEmail = $"probe-expired-{Guid.NewGuid()}@example.com";
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(expiredEmail), TestContext.Current.CancellationToken);
        var expiredCode = _factory.Emails.LastCodeTo(expiredEmail);
        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(16));

        var (unknownStatus, unknownBody) = await VerifyAsync(client, $"probe-unknown-{Guid.NewGuid()}@example.com", "123456");
        var (wrongStatus, wrongBody) = await VerifyAsync(client, wrongEmail, wrongCode);
        var (expiredStatus, expiredBody) = await VerifyAsync(client, expiredEmail, expiredCode);

        Assert.Equal(HttpStatusCode.Unauthorized, unknownStatus);
        Assert.Equal(unknownStatus, wrongStatus);
        Assert.Equal(unknownStatus, expiredStatus);
        Assert.Equal(unknownBody, wrongBody);
        Assert.Equal(unknownBody, expiredBody);
    }

    /// <summary>A code can only be exchanged once; the second attempt is rejected.</summary>
    [Fact]
    public async Task VerifyReplayedTokenReturnsUnauthorized()
    {
        var email = $"replay-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var code = _factory.Emails.LastCodeTo(email);

        var first = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, code), TestContext.Current.CancellationToken);
        var second = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, code), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, second.StatusCode);
    }

    /// <summary>
    /// Five wrong guesses burn the code: the correct one stops working, and only a newly requested
    /// code restores access. This cap is what keeps a 20-bit secret defensible.
    /// </summary>
    [Fact]
    public async Task Verify_Should_RetireTheCode_When_AttemptsAreExhausted()
    {
        var email = $"attempts-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var code = _factory.Emails.LastCodeTo(email);
        var wrong = WrongCodeFor(code);

        for (var attempt = 0; attempt < 5; attempt++)
        {
            var response = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, wrong), TestContext.Current.CancellationToken);
            Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        }

        var afterCap = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, code), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Unauthorized, afterCap.StatusCode);

        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var freshCode = _factory.Emails.LastCodeTo(email);
        var withFreshCode = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, freshCode), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, withFreshCode.StatusCode);
    }

    /// <summary>
    /// Concurrent wrong guesses cannot spend more than the cap: each guess claims an attempt
    /// before its comparison, so a burst of parallel requests gets no more comparisons against
    /// the code than a sequential attacker would.
    /// </summary>
    [Fact]
    public async Task Verify_Should_CompareAtMostMaxAttemptsGuesses_When_GuessesArriveConcurrently()
    {
        var email = $"parallel-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var wrong = WrongCodeFor(_factory.Emails.LastCodeTo(email));

        var responses = await Task.WhenAll(Enumerable.Range(0, 40).Select(_ =>
            _factory.CreateClient().PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, wrong), TestContext.Current.CancellationToken)));

        Assert.All(responses, response => Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var attempts = await db.LoginCodes
            .Where(code => code.User!.Email == email)
            .Select(code => code.Attempts)
            .SingleAsync(TestContext.Current.CancellationToken);
        Assert.Equal(5, attempts);
    }

    /// <summary>Codes are scoped to their owner: one user's code does not sign another user in.</summary>
    [Fact]
    public async Task Verify_Should_ReturnUnauthorized_When_CodeBelongsToAnotherUser()
    {
        var owner = $"owner-{Guid.NewGuid()}@example.com";
        var other = $"other-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(owner), TestContext.Current.CancellationToken);
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(other), TestContext.Current.CancellationToken);

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/verify",
            new VerifyRequest(other, _factory.Emails.LastCodeTo(owner)),
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    /// <summary>A failed send surfaces as 502 rather than a cheerful "check your email".</summary>
    [Fact]
    public async Task RequestCode_Should_ReturnBadGateway_When_SendingFails()
    {
        using var factory = _factory.WithWebHostBuilder(builder =>
            builder.ConfigureTestServices(services =>
            {
                _ = services.RemoveAll<IEmailSender>();
                _ = services.AddSingleton<IEmailSender>(new ThrowingEmailSender());
            }));
        var client = factory.CreateClient();

        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/request-code",
            new RequestCodeRequest($"send-fail-{Guid.NewGuid()}@example.com"),
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadGateway, response.StatusCode);
    }

    /// <summary>Issuing a newer code for the same email invalidates the older unconsumed one.</summary>
    [Fact]
    public async Task Verify_Should_ReturnUnauthorized_When_TokenWasSupersededByNewerIssuance()
    {
        var email = $"superseded-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var firstCode = _factory.Emails.LastCodeTo(email);

        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var secondCode = _factory.Emails.LastCodeTo(email);

        Assert.NotEqual(firstCode, secondCode);

        var verifyOlder = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, firstCode), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, verifyOlder.StatusCode);
    }

    /// <summary>After reissuing, the newest code still verifies successfully.</summary>
    [Fact]
    public async Task Verify_Should_SignIn_When_UsingNewestTokenAfterReissue()
    {
        var email = $"newest-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var firstCode = _factory.Emails.LastCodeTo(email);

        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var secondCode = _factory.Emails.LastCodeTo(email);

        Assert.NotEqual(firstCode, secondCode);

        var verifyNewest = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, secondCode), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, verifyNewest.StatusCode);
        var meResponse = await client.GetAsync("/api/v1/auth/me", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, meResponse.StatusCode);
        var me = await meResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal(email, me!.Email);
    }

    /// <summary>A first-ever request for a brand-new email has no prior codes to delete, so the
    /// issued code verifies normally.</summary>
    [Fact]
    public async Task Verify_Should_SignIn_When_EmailHasNoPriorTokens()
    {
        var email = $"first-ever-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        var verifyResponse = await client.SignInAsync(_factory, email, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, verifyResponse.StatusCode);
    }

    /// <summary>Codes expire after their TTL (15 min); an expired code is rejected.</summary>
    [Fact]
    public async Task VerifyExpiredTokenReturnsUnauthorized()
    {
        var email = $"expired-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email), TestContext.Current.CancellationToken);
        var code = _factory.Emails.LastCodeTo(email);

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(16));

        var response = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(email, code), TestContext.Current.CancellationToken);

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
        _ = await client.SignInAsync(_factory, email, TestContext.Current.CancellationToken);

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
        _ = await client.SignInAsync(_factory, email, TestContext.Current.CancellationToken);

        var logoutResponse = await client.PostAsync("/api/v1/auth/logout", content: null, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, logoutResponse.StatusCode);
    }

    /// <summary><c>PATCH /auth/me</c> updates and returns the authenticated user's whole profile.</summary>
    [Fact]
    public async Task UpdateMe_Should_ReturnUpdatedProfile_When_NameIsValid()
    {
        var email = $"patch-me-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var signIn = await RequestAndVerifyAsync(client, email);

        Assert.Equal(HttpStatusCode.OK, signIn.StatusCode);

        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var patchRequest = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new UpdateMeRequest("Baby Tabs", "en"))
        };
        patchRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var patchResponse = await client.SendAsync(patchRequest, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, patchResponse.StatusCode);
        var me = await patchResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal(email, me!.Email);
        Assert.Equal("Baby Tabs", me.Name);
        Assert.Equal("en", me.Language);
    }

    /// <summary><c>PATCH /auth/me</c> accepts <c>sv</c> — the second locale the frontend ships a
    /// dictionary for. Guards the half of the contract that lives in configuration: the
    /// <c>SupportedLanguages</c> section and the frontend's registered locales have to agree, and
    /// nothing but a test crossing the boundary notices when they drift.</summary>
    [Fact]
    public async Task UpdateMe_Should_PersistSwedish_When_LanguageIsSv()
    {
        var email = $"patch-sv-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await RequestAndVerifyAsync(client, email);

        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var patchRequest = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new UpdateMeRequest("Baby Tabs", "sv"))
        };
        patchRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var patchResponse = await client.SendAsync(patchRequest, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, patchResponse.StatusCode);
        var me = await patchResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal("sv", me!.Language);

        // Read back through a fresh request, not just the PATCH response, so this covers
        // persistence rather than echo.
        var reread = await client.GetFromJsonAsync<MeResponse>("/api/v1/auth/me", TestContext.Current.CancellationToken);
        Assert.Equal("sv", reread!.Language);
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
            Content = JsonContent.Create(new UpdateMeRequest("   ", "en"))
        };
        patchRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var patchResponse = await client.SendAsync(patchRequest, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patchResponse.StatusCode);
        var problem = await patchResponse.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("name"));
    }

    /// <summary><c>PATCH /auth/me</c> rejects a language not in the registered locale set.</summary>
    [Fact]
    public async Task UpdateMe_Should_ReturnValidationProblem_When_LanguageIsInvalid()
    {
        var email = $"patch-invalid-lang-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await RequestAndVerifyAsync(client, email);

        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var patchRequest = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new UpdateMeRequest("Baby Tabs", "xx-not-a-locale"))
        };
        patchRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var patchResponse = await client.SendAsync(patchRequest, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patchResponse.StatusCode);
        var problem = await patchResponse.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("language"));
    }

    /// <summary>A stale client still sending the removed <c>timezone</c> field is not rejected by
    /// it — unknown request fields are ignored, as they were before the field was removed.</summary>
    [Fact]
    public async Task UpdateMe_Should_IgnoreAnUnknownTimezoneField()
    {
        var email = $"patch-stale-tz-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await RequestAndVerifyAsync(client, email);

        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var patchRequest = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new { name = "Baby Tabs", language = "en", timezone = "Not/A_Real_Zone" })
        };
        patchRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var patchResponse = await client.SendAsync(patchRequest, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, patchResponse.StatusCode);
        var me = await patchResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal("Baby Tabs", me!.Name);
        Assert.Equal("en", me.Language);
    }

    /// <summary><c>PATCH /auth/me</c> requires an authenticated session.</summary>
    [Fact]
    public async Task UpdateMe_Should_ReturnUnauthorized_When_NoSession()
    {
        var client = _factory.CreateClient();
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var patchRequest = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new UpdateMeRequest("Baby Tabs", "en"))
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

        var patchResponse = await client.PatchAsJsonAsync("/api/v1/auth/me", new UpdateMeRequest("Baby Tabs", "en"), TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, patchResponse.StatusCode);
    }

    /// <summary><c>GET /auth/me</c> reports household summary counts once a household + baby exist.</summary>
    [Fact]
    public async Task Me_Should_ReturnHouseholdSummary_When_HouseholdAndBabiesExist()
    {
        var email = $"me-household-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await RequestAndVerifyAsync(client, email);

        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var createHouseholdRequest = new HttpRequestMessage(HttpMethod.Post, "/api/v1/households")
        {
            Content = JsonContent.Create(new { })
        };
        createHouseholdRequest.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        var createHouseholdResponse = await client.SendAsync(createHouseholdRequest, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, createHouseholdResponse.StatusCode);

        var addBabyAntiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var addBabyRequest = new HttpRequestMessage(HttpMethod.Post, "/api/v1/babies")
        {
            Content = JsonContent.Create(new { name = "Elsa", birthDate = "2026-06-14", avatarColor = "sage" })
        };
        addBabyRequest.Headers.Add("X-CSRF-TOKEN", addBabyAntiforgery!.Token);
        var addBabyResponse = await client.SendAsync(addBabyRequest, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, addBabyResponse.StatusCode);

        var meResponse = await client.GetAsync("/api/v1/auth/me", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, meResponse.StatusCode);
        var me = await meResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);

        Assert.NotNull(me!.Household);
        Assert.Equal(1, me.Household!.MemberCount);
        Assert.Equal(1, me.Household.BabyCount);
    }

    private Task<HttpResponseMessage> RequestAndVerifyAsync(HttpClient client, string email) =>
        client.SignInAsync(_factory, email, TestContext.Current.CancellationToken);

    private static async Task<(HttpStatusCode Status, string Body)> VerifyAsync(
        HttpClient client,
        string email,
        string code)
    {
        var response = await client.PostAsJsonAsync(
            "/api/v1/auth/verify",
            new VerifyRequest(email, code),
            TestContext.Current.CancellationToken);
        var body = await response.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);

        // traceId varies per request and would defeat a body comparison; the rest must match.
        return (response.StatusCode, TraceIdPattern().Replace(body, "\"traceId\":\"*\""));
    }

    /// <summary>Any six-digit code other than <paramref name="code"/>.</summary>
    private static string WrongCodeFor(string code) => code == "000000" ? "111111" : "000000";

    [GeneratedRegex("\"traceId\":\"[^\"]*\"")]
    private static partial Regex TraceIdPattern();
}

/// <summary>An <see cref="IEmailSender"/> that always fails, for the send-failure path.</summary>
internal sealed class ThrowingEmailSender : IEmailSender
{
    public Task SendAsync(EmailMessage message, CancellationToken cancellationToken = default) =>
        throw new EmailSendException("Simulated provider failure.");
}
