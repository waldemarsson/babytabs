namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using BabyTabs.Api.Auth;

/// <summary>HTTP integration tests for <c>POST /api/v1/babies/{babyId}/feeds/bottle</c>.</summary>
public class BottleEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public BottleEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task PostBottle_Should_PersistAndRoundTrip_ThroughTodayAndEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var expectedTimestamp = _factory.TimeProvider.GetUtcNow();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/feeds/bottle", new { amountMl = 90 });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        using var postJson = JsonDocument.Parse(await post.Content.ReadAsStringAsync());
        Assert.Equal("feed", postJson.RootElement.GetProperty("type").GetString());
        Assert.Equal("bottle", postJson.RootElement.GetProperty("detail").GetProperty("kind").GetString());
        Assert.Equal(90, postJson.RootElement.GetProperty("detail").GetProperty("amountMl").GetInt32());
        Assert.Equal(expectedTimestamp, postJson.RootElement.GetProperty("startTime").GetDateTimeOffset());
        Assert.Equal(expectedTimestamp, postJson.RootElement.GetProperty("endTime").GetDateTimeOffset());

        var today = await client.GetAsync($"/api/v1/babies/{babyId}/today");
        using var todayJson = JsonDocument.Parse(await today.Content.ReadAsStringAsync());
        Assert.Equal("bottle", todayJson.RootElement.GetProperty("lastFeed").GetProperty("kind").GetString());
        Assert.Equal(90, todayJson.RootElement.GetProperty("lastFeed").GetProperty("amountMl").GetInt32());

        var utcToday = DateTime.UtcNow.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
        var events = await client.GetAsync($"/api/v1/babies/{babyId}/events?date={utcToday}");
        var eventList = await events.Content.ReadFromJsonAsync<JsonElement[]>();
        _ = Assert.Single(eventList!);
        Assert.Equal("bottle", eventList![0].GetProperty("detail").GetProperty("kind").GetString());
        Assert.Equal(90, eventList[0].GetProperty("detail").GetProperty("amountMl").GetInt32());
    }

    [Fact]
    public async Task PostBottle_Should_HonorExplicitFedAt()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var fedAt = "2026-06-20T08:00:00Z";

        var post = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/feeds/bottle",
            new { amountMl = 90, fedAt });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        using var postJson = JsonDocument.Parse(await post.Content.ReadAsStringAsync());
        Assert.Equal(
            DateTimeOffset.Parse(fedAt, System.Globalization.CultureInfo.InvariantCulture),
            postJson.RootElement.GetProperty("startTime").GetDateTimeOffset());
        Assert.Equal(
            DateTimeOffset.Parse(fedAt, System.Globalization.CultureInfo.InvariantCulture),
            postJson.RootElement.GetProperty("endTime").GetDateTimeOffset());
    }

    [Fact]
    public async Task PostBottle_Should_PersistNotes()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/feeds/bottle",
            new { amountMl = 120, notes = "formula top-up" });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        using var postJson = JsonDocument.Parse(await post.Content.ReadAsStringAsync());
        Assert.Equal("formula top-up", postJson.RootElement.GetProperty("notes").GetString());
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-10)]
    public async Task PostBottle_Should_ReturnUnprocessableEntity_WhenAmountIsNotPositive(int amountMl)
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/feeds/bottle",
            new { amountMl });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        using var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal(
            "amountMl must be greater than 0.",
            body.RootElement.GetProperty("errors").GetProperty("amountMl")[0].GetString());
    }

    [Fact]
    public async Task PostBottle_Should_ReturnUnprocessableEntity_WhenAmountIsMissing()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/feeds/bottle", new { });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        using var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        Assert.Equal(
            "amountMl must be greater than 0.",
            body.RootElement.GetProperty("errors").GetProperty("amountMl")[0].GetString());
    }

    [Fact]
    public async Task PostBottle_Should_ReturnBadRequest_WhenAmountIsNotNumeric()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");

        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/v1/babies/{babyId}/feeds/bottle")
        {
            Content = new StringContent("{\"amountMl\":\"abc\"}", Encoding.UTF8, "application/json")
        };
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var response = await client.SendAsync(request);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task PostBottle_Should_ReturnBadRequest_WhenFedAtIsMalformed()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");

        using var request = new HttpRequestMessage(HttpMethod.Post, $"/api/v1/babies/{babyId}/feeds/bottle")
        {
            Content = new StringContent("{\"amountMl\":90,\"fedAt\":\"not-a-date\"}", Encoding.UTF8, "application/json")
        };
        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);

        var response = await client.SendAsync(request);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task PostBottle_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{Guid.NewGuid()}/feeds/bottle", new { amountMl = 90 });

        Assert.Equal(HttpStatusCode.NotFound, post.StatusCode);
    }

    [Fact]
    public async Task PostBottle_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(outsider, $"/api/v1/babies/{babyId}/feeds/bottle", new { amountMl = 90 });

        Assert.Equal(HttpStatusCode.Forbidden, post.StatusCode);
    }

    [Fact]
    public async Task PostBottle_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.PostAsJsonAsync($"/api/v1/babies/{Guid.NewGuid()}/feeds/bottle", new { amountMl = 90 });

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task PostBottle_Should_RequireAntiforgeryToken()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.PostAsJsonAsync($"/api/v1/babies/{babyId}/feeds/bottle", new { amountMl = 90 });

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"bottle-endpoint-{Guid.NewGuid()}@example.com";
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
