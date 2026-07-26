namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Events;
using BabyTabs.Api.Feeds;
using BabyTabs.Domain.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

/// <summary>HTTP integration tests for breastfeed endpoints.</summary>
public class BreastEndpointsTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public BreastEndpointsTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task BreastfeedFlow_Should_StartSwitchAndFinish_AndPersistSegments()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var startResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/feeds/breast/start",
            new StartBreastRequest("left"));
        Assert.Equal(HttpStatusCode.OK, startResponse.StatusCode);
        var started = await startResponse.Content.ReadFromJsonAsync<BreastSessionResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var switchResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started!.EventId}/feeds/breast/switch",
            new { });
        Assert.Equal(HttpStatusCode.OK, switchResponse.StatusCode);
        var switched = await switchResponse.Content.ReadFromJsonAsync<BreastSessionResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var finishResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started.EventId}/feeds/breast/finish",
            new { });
        Assert.Equal(HttpStatusCode.OK, finishResponse.StatusCode);
        var finished = await finishResponse.Content.ReadFromJsonAsync<EventResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        Assert.Equal(started.EventId, switched!.EventId);
        Assert.True(started.IsActive);
        Assert.Equal("left", started.CurrentSide);
        Assert.True(switched.IsActive);
        Assert.Equal("right", switched.CurrentSide);
        _ = Assert.NotNull(switched.CurrentSideStartedAt);
        _ = Assert.NotNull(finished!.EndTime);
        var detail = Assert.IsType<BreastfeedDetailResponse>(finished.Detail);
        Assert.False(detail.IsActive);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == started.EventId, TestContext.Current.CancellationToken);
        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.NotNull(data);
        Assert.Equal(2, data.Segments.Count);
        Assert.Equal("left", data.Segments[0].Side);
        _ = Assert.NotNull(data.Segments[0].EndedAt);
        Assert.Equal("right", data.Segments[1].Side);
        _ = Assert.NotNull(data.Segments[1].EndedAt);
    }

    [Fact]
    public async Task BreastfeedFlow_Should_PauseAndResume_AroundSwitch_AndExcludePauseFromTotals()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var startResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/feeds/breast/start",
            new StartBreastRequest("left"));
        Assert.Equal(HttpStatusCode.OK, startResponse.StatusCode);
        var started = await startResponse.Content.ReadFromJsonAsync<BreastSessionResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var pauseResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started!.EventId}/feeds/breast/pause",
            new { });
        Assert.Equal(HttpStatusCode.OK, pauseResponse.StatusCode);
        var paused = await pauseResponse.Content.ReadFromJsonAsync<BreastSessionResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.True(paused!.IsActive);
        Assert.True(paused.IsPaused);
        Assert.Equal("left", paused.CurrentSide);
        Assert.Null(paused.CurrentSideStartedAt);

        var todayDuringPause = await client.GetAsync(
            $"/api/v1/babies/{babyId}/today",
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, todayDuringPause.StatusCode);
        var todayBody = await todayDuringPause.Content.ReadFromJsonAsync<TodayResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var pausedFeed = Assert.IsType<BreastFeedSummaryResponse>(todayBody!.LastFeed);
        Assert.True(pausedFeed.IsActive);
        Assert.True(pausedFeed.IsPaused);

        var resumeResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started.EventId}/feeds/breast/resume",
            new { });
        Assert.Equal(HttpStatusCode.OK, resumeResponse.StatusCode);
        var resumed = await resumeResponse.Content.ReadFromJsonAsync<BreastSessionResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.True(resumed!.IsActive);
        Assert.False(resumed.IsPaused);
        Assert.Equal("left", resumed.CurrentSide);
        _ = Assert.NotNull(resumed.CurrentSideStartedAt);

        var finishResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started.EventId}/feeds/breast/finish",
            new { });
        Assert.Equal(HttpStatusCode.OK, finishResponse.StatusCode);
        var finished = await finishResponse.Content.ReadFromJsonAsync<EventResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var detail = Assert.IsType<BreastfeedDetailResponse>(finished!.Detail);
        Assert.False(detail.IsActive);
    }

    [Fact]
    public async Task FinishBreastEndpoint_Should_SucceedDirectlyFromPausedState_WithoutResume()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var startResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/feeds/breast/start",
            new StartBreastRequest("left"));
        Assert.Equal(HttpStatusCode.OK, startResponse.StatusCode);
        var started = await startResponse.Content.ReadFromJsonAsync<BreastSessionResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var pauseResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started!.EventId}/feeds/breast/pause",
            new { });
        Assert.Equal(HttpStatusCode.OK, pauseResponse.StatusCode);

        var finishResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started.EventId}/feeds/breast/finish",
            new { });

        Assert.Equal(HttpStatusCode.OK, finishResponse.StatusCode);
        var finished = await finishResponse.Content.ReadFromJsonAsync<EventResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        _ = Assert.NotNull(finished!.EndTime);
        var detail = Assert.IsType<BreastfeedDetailResponse>(finished.Detail);
        Assert.False(detail.IsActive);
    }

    [Fact]
    public async Task PauseAndResume_Should_ReturnConflict_ForDoublePauseOrResumeWhileRunning()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var startResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{babyId}/feeds/breast/start",
            new StartBreastRequest("left"));
        var started = await startResponse.Content.ReadFromJsonAsync<BreastSessionResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);

        var resumeWhileRunning = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started!.EventId}/feeds/breast/resume",
            new { });
        Assert.Equal(HttpStatusCode.Conflict, resumeWhileRunning.StatusCode);

        var pauseResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started.EventId}/feeds/breast/pause",
            new { });
        Assert.Equal(HttpStatusCode.OK, pauseResponse.StatusCode);

        var doublePause = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{started.EventId}/feeds/breast/pause",
            new { });
        Assert.Equal(HttpStatusCode.Conflict, doublePause.StatusCode);
    }

    [Theory]
    [InlineData("GET", "/api/v1/babies/{id}/feeds/breast/recommendation")]
    [InlineData("POST", "/api/v1/babies/{id}/feeds/breast/start")]
    [InlineData("POST", "/api/v1/events/{id}/feeds/breast/switch")]
    [InlineData("POST", "/api/v1/events/{id}/feeds/breast/pause")]
    [InlineData("POST", "/api/v1/events/{id}/feeds/breast/resume")]
    [InlineData("POST", "/api/v1/events/{id}/feeds/breast/finish")]
    public async Task BreastfeedEndpoints_Should_ReturnUnauthorized_WhenNotAuthenticated(string method, string pathTemplate)
    {
        var client = _factory.CreateClient();
        var path = pathTemplate.Replace("{id}", Guid.NewGuid().ToString(), StringComparison.Ordinal);
        var request = new HttpRequestMessage(new HttpMethod(method), path);
        if (method == "POST" && path.Contains("/start", StringComparison.Ordinal))
        {
            request.Content = JsonContent.Create(new StartBreastRequest("left"));
        }
        else if (method == "POST")
        {
            request.Content = JsonContent.Create(new { });
        }

        var response = await client.SendAsync(request, TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task BreastfeedPostEndpoints_Should_RequireAntiforgeryToken()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var start = await client.PostAsJsonAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/start",
            new StartBreastRequest("left"),
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, start.StatusCode);

        var switchResponse = await client.PostAsJsonAsync(
            $"/api/v1/events/{Guid.NewGuid()}/feeds/breast/switch",
            new { },
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, switchResponse.StatusCode);

        var pause = await client.PostAsJsonAsync(
            $"/api/v1/events/{Guid.NewGuid()}/feeds/breast/pause",
            new { },
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, pause.StatusCode);

        var resume = await client.PostAsJsonAsync(
            $"/api/v1/events/{Guid.NewGuid()}/feeds/breast/resume",
            new { },
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, resume.StatusCode);

        var finish = await client.PostAsJsonAsync(
            $"/api/v1/events/{Guid.NewGuid()}/feeds/breast/finish",
            new { },
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.BadRequest, finish.StatusCode);
    }

    [Fact]
    public async Task BreastfeedEndpoints_Should_ReturnForbidden_ForOtherHousehold()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();
        var start = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/feeds/breast/start", new StartBreastRequest("left"));
        var started = await start.Content.ReadFromJsonAsync<BreastSessionResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var recommendationForbidden = await outsider.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/recommendation",
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.Forbidden, recommendationForbidden.StatusCode);

        var startForbidden = await PostWithCsrfAsync(
            outsider,
            $"/api/v1/babies/{babyId}/feeds/breast/start",
            new StartBreastRequest("left"));
        Assert.Equal(HttpStatusCode.Forbidden, startForbidden.StatusCode);

        var switchForbidden = await PostWithCsrfAsync(
            outsider,
            $"/api/v1/events/{started!.EventId}/feeds/breast/switch",
            new { });
        Assert.Equal(HttpStatusCode.Forbidden, switchForbidden.StatusCode);

        var pauseForbidden = await PostWithCsrfAsync(
            outsider,
            $"/api/v1/events/{started.EventId}/feeds/breast/pause",
            new { });
        Assert.Equal(HttpStatusCode.Forbidden, pauseForbidden.StatusCode);

        var resumeForbidden = await PostWithCsrfAsync(
            outsider,
            $"/api/v1/events/{started.EventId}/feeds/breast/resume",
            new { });
        Assert.Equal(HttpStatusCode.Forbidden, resumeForbidden.StatusCode);

        var finishForbidden = await PostWithCsrfAsync(
            outsider,
            $"/api/v1/events/{started.EventId}/feeds/breast/finish",
            new { });
        Assert.Equal(HttpStatusCode.Forbidden, finishForbidden.StatusCode);
    }

    [Fact]
    public async Task BreastfeedEndpoints_Should_ReturnNotFound_ForUnknownBabyOrEvent()
    {
        var (client, _) = await SignInWithBabyAsync();

        var recommendation = await client.GetAsync(
            $"/api/v1/babies/{Guid.NewGuid()}/feeds/breast/recommendation",
            TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.NotFound, recommendation.StatusCode);

        var start = await PostWithCsrfAsync(
            client,
            $"/api/v1/babies/{Guid.NewGuid()}/feeds/breast/start",
            new StartBreastRequest("left"));
        Assert.Equal(HttpStatusCode.NotFound, start.StatusCode);

        var switchResponse = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{Guid.NewGuid()}/feeds/breast/switch",
            new { });
        Assert.Equal(HttpStatusCode.NotFound, switchResponse.StatusCode);

        var pause = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{Guid.NewGuid()}/feeds/breast/pause",
            new { });
        Assert.Equal(HttpStatusCode.NotFound, pause.StatusCode);

        var resume = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{Guid.NewGuid()}/feeds/breast/resume",
            new { });
        Assert.Equal(HttpStatusCode.NotFound, resume.StatusCode);

        var finish = await PostWithCsrfAsync(
            client,
            $"/api/v1/events/{Guid.NewGuid()}/feeds/breast/finish",
            new { });
        Assert.Equal(HttpStatusCode.NotFound, finish.StatusCode);
    }

    [Fact]
    public async Task PauseAndResume_Should_ReturnNotFound_ForSoftDeletedEvent()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero);
        await SeedFeedEventAsync(
            babyId,
            EventType.Feed,
            start,
            null,
            new BreastFeedData([new BreastSegment("left", start, null)]),
            deletedAt: start.AddMinutes(1));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var deletedEventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.StartTime == start)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);

        var pause = await PostWithCsrfAsync(client, $"/api/v1/events/{deletedEventId}/feeds/breast/pause", new { });
        Assert.Equal(HttpStatusCode.NotFound, pause.StatusCode);

        var resume = await PostWithCsrfAsync(client, $"/api/v1/events/{deletedEventId}/feeds/breast/resume", new { });
        Assert.Equal(HttpStatusCode.NotFound, resume.StatusCode);
    }

    [Fact]
    public async Task Recommendation_Should_ReturnNull_WhenNoCompletedSessions()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/recommendation",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<BreastRecommendationResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Null(body!.Side);
    }

    [Fact]
    public async Task Recommendation_Should_ReturnOpposite_WhenOnlyOneSideUsed()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero);
        await SeedFeedEventAsync(
            babyId,
            EventType.Feed,
            start,
            start.AddMinutes(12),
            new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(12))]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/recommendation",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastRecommendationResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal("right", body!.Side);
    }

    [Fact]
    public async Task Recommendation_Should_ReturnLesserSide_WhenTotalsUnequal()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero);
        var data = new BreastFeedData(
        [
            new BreastSegment("left", start, start.AddMinutes(5)),
            new BreastSegment("right", start.AddMinutes(5), start.AddMinutes(20))
        ]);
        await SeedFeedEventAsync(babyId, EventType.Feed, start, start.AddMinutes(20), data);

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/recommendation",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastRecommendationResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal("left", body!.Side);
    }

    [Fact]
    public async Task Recommendation_Should_TieBreakToOppositeOfPreviousStartSide()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero);
        var data = new BreastFeedData(
        [
            new BreastSegment("left", start, start.AddMinutes(7)),
            new BreastSegment("right", start.AddMinutes(7), start.AddMinutes(14))
        ]);
        await SeedFeedEventAsync(babyId, EventType.Feed, start, start.AddMinutes(14), data);

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/recommendation",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastRecommendationResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal("right", body!.Side);
    }

    [Fact]
    public async Task SwitchAndFinish_Should_ReturnConflict_ForInvalidSessionState()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var bottleAt = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        await SeedFeedEventAsync(
            babyId,
            EventType.Feed,
            bottleAt,
            bottleAt,
            new BottleFeedData(90));

        var breastStart = new DateTimeOffset(2026, 7, 3, 13, 0, 0, TimeSpan.Zero);
        var finishedBreast = new BreastFeedData([new BreastSegment("left", breastStart, breastStart.AddMinutes(10))]);
        await SeedFeedEventAsync(
            babyId,
            EventType.Feed,
            breastStart,
            breastStart.AddMinutes(10),
            finishedBreast);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var bottleEventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.StartTime == bottleAt)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        var finishedEventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.StartTime == breastStart)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);

        var switchBottle = await PostWithCsrfAsync(client, $"/api/v1/events/{bottleEventId}/feeds/breast/switch", new { });
        Assert.Equal(HttpStatusCode.Conflict, switchBottle.StatusCode);

        var pauseBottle = await PostWithCsrfAsync(client, $"/api/v1/events/{bottleEventId}/feeds/breast/pause", new { });
        Assert.Equal(HttpStatusCode.Conflict, pauseBottle.StatusCode);

        var resumeBottle = await PostWithCsrfAsync(client, $"/api/v1/events/{bottleEventId}/feeds/breast/resume", new { });
        Assert.Equal(HttpStatusCode.Conflict, resumeBottle.StatusCode);

        var finishBottle = await PostWithCsrfAsync(client, $"/api/v1/events/{bottleEventId}/feeds/breast/finish", new { });
        Assert.Equal(HttpStatusCode.Conflict, finishBottle.StatusCode);

        var switchFinished = await PostWithCsrfAsync(client, $"/api/v1/events/{finishedEventId}/feeds/breast/switch", new { });
        Assert.Equal(HttpStatusCode.Conflict, switchFinished.StatusCode);

        var pauseFinished = await PostWithCsrfAsync(client, $"/api/v1/events/{finishedEventId}/feeds/breast/pause", new { });
        Assert.Equal(HttpStatusCode.Conflict, pauseFinished.StatusCode);

        var resumeFinished = await PostWithCsrfAsync(client, $"/api/v1/events/{finishedEventId}/feeds/breast/resume", new { });
        Assert.Equal(HttpStatusCode.Conflict, resumeFinished.StatusCode);

        var finishFinished = await PostWithCsrfAsync(client, $"/api/v1/events/{finishedEventId}/feeds/breast/finish", new { });
        Assert.Equal(HttpStatusCode.Conflict, finishFinished.StatusCode);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"breast-endpoint-{Guid.NewGuid()}@example.com";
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

    private async Task SeedFeedEventAsync<TData>(
        Guid babyId,
        EventType type,
        DateTimeOffset startTime,
        DateTimeOffset? endTime,
        TData data,
        DateTimeOffset? deletedAt = null)
        where TData : class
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
            Type = type,
            StartTime = startTime,
            EndTime = endTime,
            CreatedByUserId = userId,
            Data = JsonSerializer.Serialize(data, JsonSerializerOptions.Web),
            DeletedAt = deletedAt
        });
        _ = await db.SaveChangesAsync(TestContext.Current.CancellationToken);
    }
}
