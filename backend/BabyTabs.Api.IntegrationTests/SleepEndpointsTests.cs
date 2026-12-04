namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Events;
using BabyTabs.Api.Sleep;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

/// <summary>HTTP integration tests for sleep start/stop and history endpoints.</summary>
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

    [Fact]
    public async Task GetSleepHistory_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync(
            $"/api/v1/babies/{Guid.NewGuid()}/sleep/history?endDate=2026-07-10&days=30",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task GetSleepHistory_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var response = await client.GetAsync(
            $"/api/v1/babies/{Guid.NewGuid()}/sleep/history?endDate=2026-07-10&days=30",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task GetSleepHistory_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var response = await outsider.GetAsync(
            $"/api/v1/babies/{babyId}/sleep/history?endDate=2026-07-10&days=30",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("2026/07/10")]
    [InlineData("10-07-2026")]
    [InlineData("not-a-date")]
    public async Task GetSleepHistory_Should_ReturnUnprocessableEntity_ForMalformedEndDate(string? endDate)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var query = endDate is null ? "days=30" : $"endDate={endDate}&days=30";

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/sleep/history?{query}",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("endDate"));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("0")]
    [InlineData("1")]
    [InlineData("10")]
    [InlineData("365")]
    [InlineData("not-a-number")]
    public async Task GetSleepHistory_Should_ReturnUnprocessableEntity_ForUnsupportedDays(string? days)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var query = days is null ? "endDate=2026-07-10" : $"endDate=2026-07-10&days={days}";

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/sleep/history?{query}",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("days"));
    }

    [Theory]
    [InlineData(7)]
    [InlineData(30)]
    [InlineData(90)]
    public async Task GetSleepHistory_Should_ReturnExactlyNRows_EndingAtEndDate(int days)
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/sleep/history?endDate=2026-07-10&days={days}",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<SleepDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal(days, body!.Length);
        Assert.Equal(new DateOnly(2026, 7, 10), body[^1].Date);
        Assert.Equal(new DateOnly(2026, 7, 10).AddDays(-(days - 1)), body[0].Date);
        Assert.All(body, row => Assert.Equal(0, row.TotalMinutes));
    }

    [Fact]
    public async Task GetSleepHistory_Should_SplitOvernightSleep_AndSkipRunningAndDeletedSleeps()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        // 22:00 on 07-05 -> 06:00 on 07-06 Stockholm: 120 + 360 minutes.
        var (midnight, _) = AppTimeZone.DayRange(new DateOnly(2026, 7, 6));
        await SeedSleepAsync(babyId, midnight.AddHours(-2), midnight.AddHours(6));
        await SeedSleepAsync(babyId, midnight.AddHours(10), endTime: null);
        await SeedSleepAsync(babyId, midnight.AddHours(12), midnight.AddHours(13), deletedAt: midnight.AddHours(14));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/sleep/history?endDate=2026-07-06&days=7",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<SleepDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal([0, 0, 0, 0, 0, 120, 360], [.. body!.Select(row => row.TotalMinutes)]);
    }

    /// <summary>
    /// An endDate at the edge of the calendar is a field error, not a 500 from date arithmetic
    /// running past <see cref="DateOnly.MinValue"/> or <see cref="DateOnly.MaxValue"/>.
    /// </summary>
    [Theory]
    [InlineData("0001-01-05")]
    [InlineData("9999-12-31")]
    public async Task GetHistory_Should_Return422_When_EndDateIsAtTheCalendarEdge(string endDate)
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/sleep/history?endDate={endDate}&days=30",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("endDate"));
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"sleep-endpoint-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var verify = await client.SignInAsync(_factory, email, TestContext.Current.CancellationToken);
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

    private async Task SeedSleepAsync(
        Guid babyId,
        DateTimeOffset startTime,
        DateTimeOffset? endTime,
        DateTimeOffset? deletedAt = null)
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var householdId = await db.Babies
            .Where(baby => baby.Id == babyId)
            .Select(baby => baby.HouseholdId)
            .SingleAsync(TestContext.Current.CancellationToken);
        var userId = await db.HouseholdMembers
            .Where(member => member.HouseholdId == householdId)
            .Select(member => member.UserId)
            .FirstAsync(TestContext.Current.CancellationToken);

        _ = db.Events.Add(new BabyEvent
        {
            BabyId = babyId,
            Type = EventType.Sleep,
            StartTime = startTime,
            EndTime = endTime,
            CreatedByUserId = userId,
            Data = "{}",
            DeletedAt = deletedAt
        });
        _ = await db.SaveChangesAsync(TestContext.Current.CancellationToken);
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
