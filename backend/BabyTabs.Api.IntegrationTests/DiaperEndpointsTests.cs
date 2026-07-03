namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using BabyTabs.Api.Auth;

/// <summary>HTTP integration tests for <c>POST /api/v1/babies/{babyId}/diapers</c>.</summary>
public class DiaperEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public DiaperEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task PostDiapers_Should_PersistAndRoundTrip_ThroughTodayAndEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        using var postJson = JsonDocument.Parse(await post.Content.ReadAsStringAsync());
        Assert.Equal("diaper", postJson.RootElement.GetProperty("type").GetString());
        Assert.Equal("pee", postJson.RootElement.GetProperty("detail").GetProperty("diaperType").GetString());

        var today = await client.GetAsync($"/api/v1/babies/{babyId}/today");
        using var todayJson = JsonDocument.Parse(await today.Content.ReadAsStringAsync());
        Assert.Equal("pee", todayJson.RootElement.GetProperty("lastDiaper").GetProperty("diaperType").GetString());
        var diaperCounts = todayJson.RootElement.GetProperty("diaperCounts");
        Assert.Equal(1, diaperCounts.GetProperty("total").GetInt32());
        Assert.Equal(1, diaperCounts.GetProperty("pee").GetInt32());
        Assert.Equal(0, diaperCounts.GetProperty("poop").GetInt32());
        Assert.Equal(0, diaperCounts.GetProperty("nothing").GetInt32());

        var utcToday = DateTime.UtcNow.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
        var events = await client.GetAsync($"/api/v1/babies/{babyId}/events?date={utcToday}");
        var eventList = await events.Content.ReadFromJsonAsync<JsonElement[]>();
        _ = Assert.Single(eventList!);
        Assert.Equal("pee", eventList![0].GetProperty("detail").GetProperty("diaperType").GetString());
    }

    [Fact]
    public async Task PostDiapers_Should_PersistNotes()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/diapers",
            new { pee = false, poop = true, notes = "runny" });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        using var postJson = JsonDocument.Parse(await post.Content.ReadAsStringAsync());
        Assert.Equal("runny", postJson.RootElement.GetProperty("notes").GetString());
    }

    [Fact]
    public async Task PostDiapers_Should_HonorExplicitChangedAt()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var changedAt = "2026-06-20T08:00:00Z";

        var post = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/diapers",
            new { pee = true, poop = true, changedAt });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        using var postJson = JsonDocument.Parse(await post.Content.ReadAsStringAsync());
        Assert.Equal(
            DateTimeOffset.Parse(changedAt, System.Globalization.CultureInfo.InvariantCulture),
            postJson.RootElement.GetProperty("startTime").GetDateTimeOffset());
    }

    [Fact]
    public async Task PostDiapers_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{Guid.NewGuid()}/diapers", new { pee = true, poop = false });

        Assert.Equal(HttpStatusCode.NotFound, post.StatusCode);
    }

    [Fact]
    public async Task PostDiapers_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(outsider, $"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false });

        Assert.Equal(HttpStatusCode.Forbidden, post.StatusCode);
    }

    [Fact]
    public async Task PostDiapers_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync($"/api/v1/babies/{Guid.NewGuid()}/diapers", new { pee = true, poop = false });

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task PostDiapers_Should_RequireAntiforgeryToken()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.PostAsJsonAsync($"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false });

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

    private sealed record BabyResponseBody(Guid Id, string Name, string BirthDate, string AvatarColor);
}
