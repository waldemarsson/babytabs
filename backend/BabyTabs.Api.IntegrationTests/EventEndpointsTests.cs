namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Domain.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.Extensions.DependencyInjection;

/// <summary>HTTP integration tests for <c>/api/v1/babies/{babyId}/today</c> and <c>/events</c>.</summary>
public class EventEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public EventEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task GetToday_Should_ReturnAllNullFields_ForFreshBabyWithNoEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/today");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal(JsonValueKind.Null, json.RootElement.GetProperty("lastSleep").ValueKind);
        Assert.Equal(JsonValueKind.Null, json.RootElement.GetProperty("lastFeed").ValueKind);
        Assert.Equal(JsonValueKind.Null, json.RootElement.GetProperty("lastDiaper").ValueKind);
        Assert.Equal(JsonValueKind.Null, json.RootElement.GetProperty("suggestedNextBreastSide").ValueKind);
    }

    [Fact]
    public async Task GetToday_Should_ReturnSeededSummary_AndRoundTripKindDiscriminator()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var now = DateTimeOffset.UtcNow;
        await SeedEventAsync(babyId, EventType.Diaper, now.AddMinutes(-10), now.AddMinutes(-10), """{"pee":true,"poop":false}""");
        await SeedEventAsync(babyId, EventType.Feed, now.AddMinutes(-5), now.AddMinutes(-5), """{"feedType":"bottle","amountMl":90}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/today");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal("pee", json.RootElement.GetProperty("lastDiaper").GetProperty("diaperType").GetString());
        var lastFeed = json.RootElement.GetProperty("lastFeed");
        Assert.Equal("bottle", lastFeed.GetProperty("kind").GetString());
        Assert.Equal(90, lastFeed.GetProperty("amountMl").GetInt32());
    }

    [Fact]
    public async Task GetToday_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}/today");

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task GetToday_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var response = await outsider.GetAsync($"/api/v1/babies/{babyId}/today");

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task GetToday_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}/today");

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnEmptyArray_ForDayWithNoEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<JsonElement[]>();
        Assert.Empty(body!);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnSeededEventsOrderedDescending()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var day = new DateTimeOffset(2026, 7, 2, 0, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, EventType.Diaper, day.AddHours(10), day.AddHours(10), """{"pee":true,"poop":false}""");
        await SeedEventAsync(babyId, EventType.Diaper, day.AddHours(15), day.AddHours(15), """{"pee":false,"poop":true}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        var events = json.RootElement.EnumerateArray().ToList();
        Assert.Equal(2, events.Count);
        Assert.Equal("poop", events[0].GetProperty("detail").GetProperty("diaperType").GetString());
        Assert.Equal("pee", events[1].GetProperty("detail").GetProperty("diaperType").GetString());
        Assert.Equal("diaper", events[0].GetProperty("type").GetString());
        Assert.Equal("diaper", events[0].GetProperty("detail").GetProperty("kind").GetString());
    }

    [Fact]
    public async Task GetEvents_Should_ExcludeEventsOutsideUtcDayBoundary()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var dayStart = new DateTimeOffset(2026, 7, 2, 0, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, EventType.Diaper, dayStart.AddSeconds(-1), dayStart.AddSeconds(-1), """{"pee":true,"poop":false}""");
        await SeedEventAsync(babyId, EventType.Diaper, dayStart.AddDays(1), dayStart.AddDays(1), """{"pee":true,"poop":false}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02");

        var body = await response.Content.ReadFromJsonAsync<JsonElement[]>();
        Assert.Empty(body!);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnValidationProblem_ForMalformedDate()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=not-a-date");

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnValidationProblem_WhenDateMissing()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events");

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}/events?date=2026-07-02");

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"event-endpoint-{Guid.NewGuid()}@example.com";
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
        var baby = await createBaby.Content.ReadFromJsonAsync<BabyResponseBody>();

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

    private async Task SeedEventAsync(Guid babyId, EventType type, DateTimeOffset startTime, DateTimeOffset? endTime, string data)
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        _ = db.Events.Add(new BabyEvent
        {
            BabyId = babyId,
            Type = type,
            StartTime = startTime,
            EndTime = endTime,
            CreatedByUserId = Guid.NewGuid(),
            Data = data
        });
        _ = await db.SaveChangesAsync();
    }

    private sealed record BabyResponseBody(Guid Id, string Name, string BirthDate, string AvatarColor);
}
