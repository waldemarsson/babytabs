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

/// <summary>HTTP integration tests for <c>POST /api/v1/babies/{babyId}/vitamin-d</c>.</summary>
public class VitaminDEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public VitaminDEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task PostVitaminD_Should_PersistAndReturnFiveDrops()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/vitamin-d");

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        var body = await post.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(EventType.VitaminD, body!.Type);
        var detail = Assert.IsType<VitaminDDetailResponse>(body.Detail);
        Assert.Equal(5, detail.Drops);
    }

    [Fact]
    public async Task PostVitaminD_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsync($"/api/v1/babies/{Guid.NewGuid()}/vitamin-d", null, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task PostVitaminD_Should_RequireAntiforgeryToken()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.PostAsync($"/api/v1/babies/{babyId}/vitamin-d", null, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task PostVitaminD_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{Guid.NewGuid()}/vitamin-d");

        Assert.Equal(HttpStatusCode.NotFound, post.StatusCode);
    }

    [Fact]
    public async Task PostVitaminD_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(outsider, $"/api/v1/babies/{babyId}/vitamin-d");

        Assert.Equal(HttpStatusCode.Forbidden, post.StatusCode);
    }

    [Fact]
    public async Task PostVitaminD_Should_ReturnConflict_ForASecondSequentialPost()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var first = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/vitamin-d");
        Assert.Equal(HttpStatusCode.OK, first.StatusCode);

        var second = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/vitamin-d");

        Assert.Equal(HttpStatusCode.Conflict, second.StatusCode);
    }

    [Fact]
    public async Task PostVitaminD_Should_ProduceExactlyOneSuccess_AndOne409_ForConcurrentPosts_WithOneStoredDose()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var first = PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/vitamin-d");
        var second = PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/vitamin-d");
        var responses = await Task.WhenAll(first, second);

        Assert.Equal(1, responses.Count(response => response.StatusCode == HttpStatusCode.OK));
        Assert.Equal(1, responses.Count(response => response.StatusCode == HttpStatusCode.Conflict));

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var nonDeletedCount = await db.Events.CountAsync(
            ev => ev.BabyId == babyId && ev.Type == EventType.VitaminD && ev.DeletedAt == null,
            TestContext.Current.CancellationToken);
        Assert.Equal(1, nonDeletedCount);
    }

    [Fact]
    public async Task DeleteEvent_Should_MakeTodayReportVitaminDAsNull_AndPermitANewPost()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/vitamin-d");
        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        var posted = await post.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var delete = await DeleteWithCsrfAsync(client, $"/api/v1/events/{posted!.Id}");
        Assert.Equal(HttpStatusCode.NoContent, delete.StatusCode);

        var today = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);
        var todayBody = await today.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Null(todayBody!.VitaminD);

        var relog = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/vitamin-d");
        Assert.Equal(HttpStatusCode.OK, relog.StatusCode);
    }

    [Fact]
    public async Task PostVitaminD_Should_StillSucceed_WhenTheHouseholdHasVitaminDTrackingOff()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var preferences = await PutPreferencesWithCsrfAsync(client, new
        {
            trackSleep = true,
            trackFeed = true,
            trackDiaper = true,
            trackVitaminD = false,
            vitaminDWarningEnabled = true,
            vitaminDWarningHour = 14
        });
        Assert.Equal(HttpStatusCode.OK, preferences.StatusCode);

        // The toggles are presentation configuration, never authorization. A caregiver mid-flow, a
        // deep link, or a client that toggled this off while offline must not meet a new rejection
        // here — if this test ever starts failing, the enforcement decision was reversed, not the
        // test broken.
        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/vitamin-d");

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
    }

    private static async Task<HttpResponseMessage> PutPreferencesWithCsrfAsync(HttpClient client, object body)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Put, "/api/v1/households/current/preferences")
        {
            Content = JsonContent.Create(body)
        };
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"vitamin-d-endpoint-{Guid.NewGuid()}@example.com";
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

    private static async Task<HttpResponseMessage> PostWithCsrfAsync(HttpClient client, string path, object? body = null)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Post, path);
        if (body is not null)
        {
            request.Content = JsonContent.Create(body);
        }

        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }

    private static async Task<HttpResponseMessage> DeleteWithCsrfAsync(HttpClient client, string path)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Delete, path);
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }
}
