namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Events;
using BabyTabs.Domain.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

/// <summary>HTTP integration tests for sleep start/stop endpoints.</summary>
public class SleepEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public SleepEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task PostSleepStart_Should_CreateActiveSleepEvent()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var expectedStart = _factory.TimeProvider.GetUtcNow();

        var response = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/sleep/start", new { });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(EventType.Sleep, body!.Type);
        Assert.Equal(expectedStart, body.StartTime);
        Assert.Null(body.EndTime);
        var detail = Assert.IsType<SleepDetailResponse>(body.Detail);
        Assert.True(detail.IsActive);
    }

    [Fact]
    public async Task PostSleepStart_Should_ReturnConflict_WhenAlreadyActive_AndKeepSingleOpenRow()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var first = PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/sleep/start", new { });
        var second = PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/sleep/start", new { });
        var responses = await Task.WhenAll(first, second);

        Assert.Equal(1, responses.Count(response => response.StatusCode == HttpStatusCode.OK));
        Assert.Equal(1, responses.Count(response => response.StatusCode == HttpStatusCode.Conflict));

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var activeCount = await db.Events.CountAsync(
            ev => ev.BabyId == babyId && ev.Type == EventType.Sleep && ev.EndTime == null && ev.DeletedAt == null,
            TestContext.Current.CancellationToken);
        Assert.Equal(1, activeCount);
    }

    [Fact]
    public async Task PostSleepStart_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var response = await PostWithCsrfAsync(client, $"/api/v1/babies/{Guid.NewGuid()}/sleep/start", new { });

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStart_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var response = await PostWithCsrfAsync(outsider, $"/api/v1/babies/{babyId}/sleep/start", new { });

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStart_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync(
            $"/api/v1/babies/{Guid.NewGuid()}/sleep/start",
            new { },
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStart_Should_RequireAntiforgeryToken()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.PostAsJsonAsync(
            $"/api/v1/babies/{babyId}/sleep/start",
            new { },
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStop_Should_CloseActiveSleepEvent()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var expectedEnd = _factory.TimeProvider.GetUtcNow();
        var started = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/sleep/start", new { });
        var startedBody = await started.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var stopped = await PostWithCsrfAsync(client, $"/api/v1/events/{startedBody!.Id}/sleep/stop", new { });

        Assert.Equal(HttpStatusCode.OK, stopped.StatusCode);
        var stoppedBody = await stopped.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.True((stoppedBody!.StartTime - startedBody.StartTime).Duration() < TimeSpan.FromMilliseconds(1));
        _ = Assert.NotNull(stoppedBody.EndTime);
        Assert.True((stoppedBody.EndTime.Value - expectedEnd).Duration() < TimeSpan.FromMilliseconds(1));
        Assert.True(stoppedBody.StartTime <= stoppedBody.EndTime);
        var detail = Assert.IsType<SleepDetailResponse>(stoppedBody.Detail);
        Assert.False(detail.IsActive);
    }

    [Fact]
    public async Task PostSleepStop_Should_ReturnNotFound_ForUnknownEvent()
    {
        var (client, _) = await SignInWithBabyAsync();

        var response = await PostWithCsrfAsync(client, $"/api/v1/events/{Guid.NewGuid()}/sleep/stop", new { });

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStop_Should_ReturnNotFound_ForNonSleepEvent()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var bottle = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/feeds/bottle", new { amountMl = 90 });
        var bottleBody = await bottle.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var response = await PostWithCsrfAsync(client, $"/api/v1/events/{bottleBody!.Id}/sleep/stop", new { });

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStop_Should_ReturnConflict_WhenAlreadyClosed()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var started = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/sleep/start", new { });
        var startedBody = await started.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var firstStop = await PostWithCsrfAsync(client, $"/api/v1/events/{startedBody!.Id}/sleep/stop", new { });
        Assert.Equal(HttpStatusCode.OK, firstStop.StatusCode);

        var secondStop = await PostWithCsrfAsync(client, $"/api/v1/events/{startedBody.Id}/sleep/stop", new { });

        Assert.Equal(HttpStatusCode.Conflict, secondStop.StatusCode);
    }

    [Fact]
    public async Task PostSleepStop_Should_ReturnForbidden_ForEventInAnotherHousehold()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();
        var started = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/sleep/start", new { });
        var startedBody = await started.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var response = await PostWithCsrfAsync(outsider, $"/api/v1/events/{startedBody!.Id}/sleep/stop", new { });

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStop_Should_ReturnForbidden_ForNonSleepEventInAnotherHousehold()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();
        var bottle = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/feeds/bottle", new { amountMl = 90 });
        var bottleBody = await bottle.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var response = await PostWithCsrfAsync(outsider, $"/api/v1/events/{bottleBody!.Id}/sleep/stop", new { });

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStop_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync(
            $"/api/v1/events/{Guid.NewGuid()}/sleep/stop",
            new { },
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task PostSleepStop_Should_RequireAntiforgeryToken()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var started = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/sleep/start", new { });
        var startedBody = await started.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var response = await client.PostAsJsonAsync(
            $"/api/v1/events/{startedBody!.Id}/sleep/stop",
            new { },
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"sleep-endpoint-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var requestLink = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await requestLink.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;
        var verify = await client.PostAsJsonAsync("/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);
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
        var baby = await createBaby.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        return (client, baby!.Id);
    }

    private static async Task<HttpResponseMessage> PostWithCsrfAsync(HttpClient client, string path, object body)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery", TestContext.Current.CancellationToken);
        using var request = new HttpRequestMessage(HttpMethod.Post, path)
        {
            Content = JsonContent.Create(body)
        };
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request, TestContext.Current.CancellationToken);
    }
}
