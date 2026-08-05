namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Events;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;

/// <summary>HTTP integration tests for <c>POST /api/v1/babies/{babyId}/diapers</c>.</summary>
public class DiaperEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public DiaperEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task PostDiapers_Should_PersistAndRoundTrip_ThroughTodayAndEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false, size = "small" });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        var postBody = await post.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(EventType.Diaper, postBody!.Type);
        var postDetail = Assert.IsType<DiaperDetailResponse>(postBody.Detail);
        Assert.Equal("pee", postDetail.DiaperType);
        Assert.Equal(DiaperSize.Small, postDetail.Size);

        var today = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);
        var todayBody = await today.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal("pee", todayBody!.LastDiaper!.DiaperType);
        Assert.Equal(DiaperSize.Small, todayBody.LastDiaper.Size);
        Assert.Equal(1, todayBody.DiaperCounts.Total);
        Assert.Equal(1, todayBody.DiaperCounts.Pee);
        Assert.Equal(0, todayBody.DiaperCounts.Poop);
        Assert.Equal(0, todayBody.DiaperCounts.Empty);

        var timelineDate = AppTimeZone.ToAppDate(DateTimeOffset.UtcNow).ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
        var events = await client.GetAsync($"/api/v1/babies/{babyId}/events?date={timelineDate}", TestContext.Current.CancellationToken);
        var eventList = await events.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var singleEvent = Assert.Single(eventList!);
        var eventDetail = Assert.IsType<DiaperDetailResponse>(singleEvent.Detail);
        Assert.Equal("pee", eventDetail.DiaperType);
        Assert.Equal(DiaperSize.Small, eventDetail.Size);
    }

    [Theory]
    [InlineData(true, false, "small", "pee")]
    [InlineData(true, false, "large", "pee")]
    [InlineData(false, true, "small", "poop")]
    [InlineData(false, true, "large", "poop")]
    [InlineData(true, true, "small", "both")]
    [InlineData(true, true, "large", "both")]
    [InlineData(false, false, null, "empty")]
    public async Task PostDiapers_Should_CreateEverySupportedOutcome(
        bool pee,
        bool poop,
        string? size,
        string expectedType)
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/diapers",
            new { pee, poop, size });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        var body = await post.Content.ReadFromJsonAsync<EventResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var detail = Assert.IsType<DiaperDetailResponse>(body!.Detail);
        Assert.Equal(expectedType, detail.DiaperType);
        Assert.Equal(size is null ? null : Enum.Parse<DiaperSize>(size, true), detail.Size);
    }

    [Theory]
    [InlineData(true, false, null)]
    [InlineData(false, false, "small")]
    [InlineData(true, true, "extra-large")]
    public async Task PostDiapers_Should_ReturnValidationProblem_ForInvalidSizeCombination(
        bool pee,
        bool poop,
        string? size)
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/diapers",
            new { pee, poop, size });

        Assert.True(post.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity);
    }

    [Fact]
    public async Task PostDiapers_Should_PersistNotes()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/diapers",
            new { pee = false, poop = true, size = "small", notes = "runny" });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        var postBody = await post.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal("runny", postBody!.Notes);
    }

    [Fact]
    public async Task PostDiapers_Should_ReturnLoggedByName_ForActingUser()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        await SetMyNameAsync(client, "Maya");

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false, size = "small" });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        var postBody = await post.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal("Maya", postBody!.LoggedByName);
    }

    [Fact]
    public async Task PostDiapers_Should_HonorExplicitChangedAt()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var changedAt = "2026-06-20T08:00:00Z";

        var post = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/diapers",
            new { pee = true, poop = true, size = "small", changedAt });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        var postBody = await post.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(DateTimeOffset.Parse(changedAt, System.Globalization.CultureInfo.InvariantCulture), postBody!.StartTime);
    }

    [Fact]
    public async Task PostDiapers_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{Guid.NewGuid()}/diapers", new { pee = true, poop = false, size = "small" });

        Assert.Equal(HttpStatusCode.NotFound, post.StatusCode);
    }

    [Fact]
    public async Task PostDiapers_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(outsider, $"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false, size = "small" });

        Assert.Equal(HttpStatusCode.Forbidden, post.StatusCode);
    }

    [Fact]
    public async Task PostDiapers_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync($"/api/v1/babies/{Guid.NewGuid()}/diapers", new { pee = true, poop = false, size = "small" }, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task PostDiapers_Should_RequireAntiforgeryToken()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.PostAsJsonAsync($"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false, size = "small" }, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"diaper-endpoint-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var requestLink = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        var token = (await requestLink.Content.ReadFromJsonAsync<RequestLinkResponse>())!.Token;
        var verify = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token));
        Assert.Equal(HttpStatusCode.OK, verify.StatusCode);

        var createHousehold = await PostWithCsrfAsync(client, "/api/v1/households", new { });
        Assert.Equal(HttpStatusCode.OK, createHousehold.StatusCode);

        var createBaby = await PostWithCsrfAsync(client, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        Assert.Equal(HttpStatusCode.OK, createBaby.StatusCode);
        var baby = await createBaby.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions);

        return (client, baby!.Id);
    }

    private static async Task<HttpResponseMessage> PostWithCsrfAsync(HttpClient client, string path, object body)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Post, path)
        {
            Content = JsonContent.Create(body)
        };
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }

    private static async Task SetMyNameAsync(HttpClient client, string name)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Patch, "/api/v1/auth/me")
        {
            Content = JsonContent.Create(new { name, language = "en" })
        };
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        var response = await client.SendAsync(request);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }
}
