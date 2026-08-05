namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Events;
using BabyTabs.Api.Growth;
using BabyTabs.Domain.Common;
using Microsoft.AspNetCore.Mvc;

/// <summary>HTTP integration tests for <c>POST</c>/<c>GET /api/v1/babies/{babyId}/weights</c>,
/// and the weight-specific paths through the generic <c>PATCH</c>/<c>DELETE /events/{eventId}</c>
/// endpoints — including the AC7/AC8 regressions proving weight never reaches Today or the day
/// timeline.</summary>
public class WeightEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public WeightEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task PostWeights_Should_PersistAndRoundTrip_ThroughGet()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-01", grams = 4200 });

        Assert.Equal(HttpStatusCode.OK, post.StatusCode);
        var postBody = await post.Content.ReadFromJsonAsync<WeightResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(new DateOnly(2026, 7, 1), postBody!.MeasuredOn);
        Assert.Equal(4200, postBody.Grams);

        var get = await client.GetAsync($"/api/v1/babies/{babyId}/weights", TestContext.Current.CancellationToken);
        var getBody = await get.Content.ReadFromJsonAsync<WeightResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var single = Assert.Single(getBody!);
        Assert.Equal(postBody.Id, single.Id);
        Assert.Equal(postBody.MeasuredOn, single.MeasuredOn);
        Assert.Equal(postBody.Grams, single.Grams);
    }

    [Fact]
    public async Task GetWeights_Should_ReturnOnlyThatBabysWeights_OldestFirst()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var (otherClient, otherBabyId) = await SignInWithBabyAsync();
        _ = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-05", grams = 3800 });
        _ = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-01", grams = 3500 });
        _ = await PostWithCsrfAsync(otherClient, $"/api/v1/babies/{otherBabyId}/weights", new { measuredOn = "2026-07-01", grams = 9999 });

        var get = await client.GetAsync($"/api/v1/babies/{babyId}/weights", TestContext.Current.CancellationToken);

        var getBody = await get.Content.ReadFromJsonAsync<WeightResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(2, getBody!.Length);
        Assert.Equal(new DateOnly(2026, 7, 1), getBody[0].MeasuredOn);
        Assert.Equal(new DateOnly(2026, 7, 5), getBody[1].MeasuredOn);
    }

    [Fact]
    public async Task PostWeights_Should_RequireAntiforgeryToken()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.PostAsJsonAsync(
            $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-01", grams = 4200 }, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task PostWeights_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(
            client, $"/api/v1/babies/{Guid.NewGuid()}/weights", new { measuredOn = "2026-07-01", grams = 4200 });

        Assert.Equal(HttpStatusCode.NotFound, post.StatusCode);
    }

    [Fact]
    public async Task GetWeights_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var get = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}/weights", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.NotFound, get.StatusCode);
    }

    [Fact]
    public async Task PostWeights_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var post = await PostWithCsrfAsync(outsider, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-01", grams = 4200 });

        Assert.Equal(HttpStatusCode.Forbidden, post.StatusCode);
    }

    [Fact]
    public async Task GetWeights_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var get = await outsider.GetAsync($"/api/v1/babies/{babyId}/weights", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Forbidden, get.StatusCode);
    }

    [Theory]
    [InlineData(199)]
    [InlineData(30001)]
    public async Task PostWeights_Should_ReturnUnprocessableEntity_WhenGramsOutOfRange_NamingGrams(int grams)
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-01", grams });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("grams"));
    }

    [Fact]
    public async Task PostWeights_Should_ReturnUnprocessableEntity_WhenMeasuredOnInFuture_NamingMeasuredOn()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2999-01-01", grams = 4200 });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("measuredOn"));
    }

    [Fact]
    public async Task PostWeights_Should_ReturnUnprocessableEntity_WhenMeasuredOnBeforeBirthDate_NamingMeasuredOn()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2020-01-01", grams = 4200 });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("measuredOn"));
    }

    [Fact]
    public async Task PatchEvents_Should_UpdateWeightDateAndGrams_VisibleInLaterGet()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-01", grams = 4200 });
        var posted = await post.Content.ReadFromJsonAsync<WeightResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var patch = await PatchWithCsrfAsync(
            client, $"/api/v1/events/{posted!.Id}", new { measuredOn = "2026-07-10", grams = 4300 });
        Assert.Equal(HttpStatusCode.OK, patch.StatusCode);

        var get = await client.GetAsync($"/api/v1/babies/{babyId}/weights", TestContext.Current.CancellationToken);
        var getBody = await get.Content.ReadFromJsonAsync<WeightResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var single = Assert.Single(getBody!);
        Assert.Equal(new DateOnly(2026, 7, 10), single.MeasuredOn);
        Assert.Equal(4300, single.Grams);
    }

    [Fact]
    public async Task DeleteEvents_Should_RemoveWeightFromGet()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-01", grams = 4200 });
        var posted = await post.Content.ReadFromJsonAsync<WeightResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var delete = await DeleteWithCsrfAsync(client, $"/api/v1/events/{posted!.Id}");
        Assert.Equal(HttpStatusCode.NoContent, delete.StatusCode);

        var get = await client.GetAsync($"/api/v1/babies/{babyId}/weights", TestContext.Current.CancellationToken);
        var getBody = await get.Content.ReadFromJsonAsync<WeightResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Empty(getBody!);
    }

    [Theory]
    [InlineData("startTime", "2026-07-01T00:00:00Z")]
    [InlineData("endTime", "2026-07-01T00:00:00Z")]
    [InlineData("amountMl", 90)]
    [InlineData("pee", true)]
    [InlineData("poop", true)]
    public async Task PatchEvents_Should_ReturnUnprocessableEntity_ForIllegalWeightField(string field, object value)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var post = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = "2026-07-01", grams = 4200 });
        var posted = await post.Content.ReadFromJsonAsync<WeightResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var body = new Dictionary<string, object> { [field] = value };
        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{posted!.Id}", body);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patch.StatusCode);
        var problem = await patch.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey(field));
    }

    [Fact]
    public async Task GetEvents_Should_ExcludeWeightFromTodaysTimeline_AndNotThrow_WhenWeightLoggedToday()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var today = AppTimeZone.ToAppDate(DateTimeOffset.UtcNow).ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
        _ = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = today, grams = 4200 });
        _ = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false, size = "small" });

        var events = await client.GetAsync($"/api/v1/babies/{babyId}/events?date={today}", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, events.StatusCode);
        var eventList = await events.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var single = Assert.Single(eventList!);
        _ = Assert.IsType<DiaperDetailResponse>(single.Detail);
    }

    [Fact]
    public async Task GetToday_Should_BeByteIdentical_WithAndWithoutAWeightLoggedToday()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        _ = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/diapers", new { pee = true, poop = false, size = "small" });
        var before = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);
        var beforeBody = await before.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);

        var today = AppTimeZone.ToAppDate(DateTimeOffset.UtcNow).ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
        _ = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/weights", new { measuredOn = today, grams = 4200 });
        var after = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);
        var afterBody = await after.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);

        Assert.Equal(beforeBody, afterBody);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"weight-endpoint-{Guid.NewGuid()}@example.com";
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

    private static async Task<HttpResponseMessage> PatchWithCsrfAsync(HttpClient client, string path, object body)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(HttpMethod.Patch, path)
        {
            Content = JsonContent.Create(body)
        };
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
