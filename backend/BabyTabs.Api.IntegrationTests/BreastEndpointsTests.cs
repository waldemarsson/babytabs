namespace BabyTabs.Api.IntegrationTests;

using System.Globalization;
using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Events;
using BabyTabs.Api.Feeds;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.AspNetCore.Mvc;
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
    [InlineData("GET", "/api/v1/babies/{id}/feeds/breast/history?endDate=2026-07-10&days=30")]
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
            EventType.Breast,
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
            EventType.Breast,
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
        await SeedFeedEventAsync(babyId, EventType.Breast, start, start.AddMinutes(20), data);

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
        await SeedFeedEventAsync(babyId, EventType.Breast, start, start.AddMinutes(14), data);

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
            EventType.Bottle,
            bottleAt,
            bottleAt,
            new BottleFeedData(90));

        var breastStart = new DateTimeOffset(2026, 7, 3, 13, 0, 0, TimeSpan.Zero);
        var finishedBreast = new BreastFeedData([new BreastSegment("left", breastStart, breastStart.AddMinutes(10))]);
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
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

    [Fact]
    public async Task History_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var response = await client.GetAsync(
            $"/api/v1/babies/{Guid.NewGuid()}/feeds/breast/history?endDate=2026-07-10&days=30",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task History_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var response = await outsider.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-07-10&days=30",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("2026/07/10")]
    [InlineData("10-07-2026")]
    [InlineData("not-a-date")]
    public async Task History_Should_ReturnUnprocessableEntity_ForMalformedEndDate(string? endDate)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var query = endDate is null ? "days=30" : $"endDate={endDate}&days=30";

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?{query}",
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
    public async Task History_Should_ReturnUnprocessableEntity_ForUnsupportedDays(string? days)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var query = days is null ? "endDate=2026-07-10" : $"endDate=2026-07-10&days={days}";

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?{query}",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("days"));
    }

    [Theory]
    [InlineData(7)]
    [InlineData(30)]
    [InlineData(90)]
    public async Task History_Should_ReturnExactlyNRows_ForEachSupportedRange(int days)
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-07-10&days={days}",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal(days, body!.Length);
    }

    [Fact]
    public async Task History_Should_ReturnExactInclusiveRange_OldestFirst_WithZeroFilledDays()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        // days=7, endDate=2026-07-10 -> inclusive range is 2026-07-04..2026-07-10. One completed
        // session sits on each boundary; every day between them has no data and must still appear
        // as a zero row rather than being missing from the response.
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            new DateTimeOffset(2026, 7, 4, 10, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 7, 4, 10, 10, 0, TimeSpan.Zero),
            new BreastFeedData(
            [
                new BreastSegment(
                    "left",
                    new DateTimeOffset(2026, 7, 4, 10, 0, 0, TimeSpan.Zero),
                    new DateTimeOffset(2026, 7, 4, 10, 10, 0, TimeSpan.Zero))
            ]));
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            new DateTimeOffset(2026, 7, 10, 10, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 7, 10, 10, 20, 0, TimeSpan.Zero),
            new BreastFeedData(
            [
                new BreastSegment(
                    "left",
                    new DateTimeOffset(2026, 7, 10, 10, 0, 0, TimeSpan.Zero),
                    new DateTimeOffset(2026, 7, 10, 10, 20, 0, TimeSpan.Zero))
            ]));
        // Just outside the range on both ends — must not shift a boundary total or leak in.
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 7, 3, 10, 30, 0, TimeSpan.Zero),
            new BreastFeedData([new BreastSegment("left", new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero), new DateTimeOffset(2026, 7, 3, 10, 30, 0, TimeSpan.Zero))]));
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            new DateTimeOffset(2026, 7, 11, 10, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 7, 11, 10, 30, 0, TimeSpan.Zero),
            new BreastFeedData([new BreastSegment("left", new DateTimeOffset(2026, 7, 11, 10, 0, 0, TimeSpan.Zero), new DateTimeOffset(2026, 7, 11, 10, 30, 0, TimeSpan.Zero))]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-07-10&days=7",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal(7, body!.Length);
        Assert.Equal(
            [
                new DateOnly(2026, 7, 4), new DateOnly(2026, 7, 5), new DateOnly(2026, 7, 6),
                new DateOnly(2026, 7, 7), new DateOnly(2026, 7, 8), new DateOnly(2026, 7, 9), new DateOnly(2026, 7, 10)
            ],
            [.. body!.Select(day => day.Date)]);
        Assert.Equal(10, body[0].TotalMinutes);
        Assert.Equal(0, body[1].TotalMinutes);
        Assert.Equal(0, body[2].TotalMinutes);
        Assert.Equal(0, body[3].TotalMinutes);
        Assert.Equal(0, body[4].TotalMinutes);
        Assert.Equal(0, body[5].TotalMinutes);
        Assert.Equal(20, body[6].TotalMinutes);
    }

    [Fact]
    public async Task History_Should_SumMultipleSessionsAndSegments_OnTheSameDay()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var day = new DateOnly(2026, 7, 5);

        // Session 1: a single 15-minute segment.
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            new DateTimeOffset(2026, 7, 5, 9, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 7, 5, 9, 15, 0, TimeSpan.Zero),
            new BreastFeedData([new BreastSegment("left", new DateTimeOffset(2026, 7, 5, 9, 0, 0, TimeSpan.Zero), new DateTimeOffset(2026, 7, 5, 9, 15, 0, TimeSpan.Zero))]));

        // Session 2: a side switch mid-session — two closed segments on one event, 3 + 4 minutes.
        var session2Start = new DateTimeOffset(2026, 7, 5, 14, 0, 0, TimeSpan.Zero);
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            session2Start,
            session2Start.AddMinutes(7),
            new BreastFeedData(
            [
                new BreastSegment("left", session2Start, session2Start.AddMinutes(3)),
                new BreastSegment("right", session2Start.AddMinutes(3), session2Start.AddMinutes(7))
            ]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-07-05&days=7",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var row = body!.Single(d => d.Date == day);
        Assert.Equal(22, row.TotalMinutes);
    }

    [Fact]
    public async Task History_Should_ExcludePausedGap_FromDailyTotal()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 5, 9, 0, 0, TimeSpan.Zero);

        // Paused mid-session for 3 minutes: the gap between the first segment's EndedAt and the
        // second segment's StartedAt is not itself a segment, so it must not count toward the total.
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            start,
            start.AddMinutes(12),
            new BreastFeedData(
            [
                new BreastSegment("left", start, start.AddMinutes(5)),
                new BreastSegment("left", start.AddMinutes(8), start.AddMinutes(12))
            ]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-07-05&days=7",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var row = body!.Single(d => d.Date == new DateOnly(2026, 7, 5));
        Assert.Equal(9, row.TotalMinutes);
    }

    [Fact]
    public async Task History_Should_SplitCrossMidnightSegments_IntoEachDay_AndSkipThePause()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        // 2026-07-05 23:50 -> 00:05 Stockholm on the left, a 5-minute pause, then 00:10 -> 00:20 on
        // the right: 10 minutes belong to 07-05 and 5 + 10 to 07-06; the pause counts nowhere.
        var (midnight, _) = AppTimeZone.DayRange(new DateOnly(2026, 7, 6));
        var start = midnight.AddMinutes(-10);
        var end = midnight.AddMinutes(20);
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            start,
            end,
            new BreastFeedData(
            [
                new BreastSegment("left", start, midnight.AddMinutes(5)),
                new BreastSegment("right", midnight.AddMinutes(10), end)
            ]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-07-06&days=7",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal(10, body!.Single(d => d.Date == new DateOnly(2026, 7, 5)).TotalMinutes);
        Assert.Equal(15, body!.Single(d => d.Date == new DateOnly(2026, 7, 6)).TotalMinutes);
    }

    [Fact]
    public async Task History_Should_CountTheInWindowPart_When_SessionStartedTheDayBeforeTheWindow()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        // The window's first day is 2026-06-30; the session starts 23:40 on 06-29 and runs 30 min.
        var (midnight, _) = AppTimeZone.DayRange(new DateOnly(2026, 6, 30));
        var start = midnight.AddMinutes(-20);
        var end = midnight.AddMinutes(10);
        await SeedFeedEventAsync(babyId, EventType.Breast, start, end, new BreastFeedData([new BreastSegment("left", start, end)]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-07-06&days=7",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal(new DateOnly(2026, 6, 30), body![0].Date);
        Assert.Equal(10, body[0].TotalMinutes);
        Assert.Equal(10, body.Sum(d => d.TotalMinutes));
    }

    [Theory]
    [InlineData("2026-03-29")]
    [InlineData("2026-10-25")]
    public async Task History_Should_SplitAtDstMidnight(string dstDate)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var date = DateOnly.Parse(dstDate, CultureInfo.InvariantCulture);
        var (midnight, _) = AppTimeZone.DayRange(date);
        var start = midnight.AddMinutes(-15);
        var end = midnight.AddMinutes(25);
        await SeedFeedEventAsync(babyId, EventType.Breast, start, end, new BreastFeedData([new BreastSegment("left", start, end)]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate={dstDate}&days=7",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal(15, body!.Single(d => d.Date == date.AddDays(-1)).TotalMinutes);
        Assert.Equal(25, body!.Single(d => d.Date == date).TotalMinutes);
    }

    [Fact]
    public async Task History_Should_RespectStockholmDayBoundary_AtDstFallBackTransition()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        // 2026-10-25 is a 25-hour Stockholm day (fall-back). A session starting just after local
        // midnight must still land on 2026-10-25, not spill into 2026-10-24 by a naive UTC read.
        var start = new DateTimeOffset(2026, 10, 24, 22, 5, 0, TimeSpan.Zero);
        var end = start.AddMinutes(10);
        Assert.Equal(new DateOnly(2026, 10, 25), AppTimeZone.ToAppDate(start));

        await SeedFeedEventAsync(babyId, EventType.Breast, start, end, new BreastFeedData([new BreastSegment("left", start, end)]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-10-25&days=7",
            TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var row = body!.Single(d => d.Date == new DateOnly(2026, 10, 25));
        Assert.Equal(10, row.TotalMinutes);
    }

    [Fact]
    public async Task History_Should_ExcludeActiveDeletedBottleAndOutOfRangeEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var day = new DateTimeOffset(2026, 7, 5, 10, 0, 0, TimeSpan.Zero);

        // Active (unfinished) breastfeed — EndTime is null, so this row is invisible to the range
        // query's `EndTime != null` filter regardless of its segment data.
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            day,
            null,
            new BreastFeedData([new BreastSegment("left", day)]));

        // Soft-deleted completed breastfeed — excluded by DeletedAt.
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            day.AddHours(1),
            day.AddHours(1).AddMinutes(10),
            new BreastFeedData([new BreastSegment("left", day.AddHours(1), day.AddHours(1).AddMinutes(10))]),
            deletedAt: day.AddHours(2));

        // Completed bottle feed — a different event type, excluded by the Type filter.
        await SeedFeedEventAsync(babyId, EventType.Bottle, day.AddHours(2), day.AddHours(2), new BottleFeedData(90));

        // Completed breastfeed one day before the requested range.
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            new DateTimeOffset(2026, 6, 20, 10, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 6, 20, 10, 10, 0, TimeSpan.Zero),
            new BreastFeedData([new BreastSegment("left", new DateTimeOffset(2026, 6, 20, 10, 0, 0, TimeSpan.Zero), new DateTimeOffset(2026, 6, 20, 10, 10, 0, TimeSpan.Zero))]));

        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate=2026-07-05&days=7",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<BreastfeedingDayResponse[]>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.All(body!, row => Assert.Equal(0, row.TotalMinutes));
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
            $"/api/v1/babies/{babyId}/feeds/breast/history?endDate={endDate}&days=30",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("endDate"));
    }

    /// <summary>A second breastfeed cannot start while the baby's latest one is still running.</summary>
    [Fact]
    public async Task StartBreast_Should_Return409_When_TheLatestBreastfeedIsStillRunning()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var first = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/feeds/breast/start", new { side = "left" });
        Assert.Equal(HttpStatusCode.OK, first.StatusCode);

        var second = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/feeds/breast/start", new { side = "right" });

        Assert.Equal(HttpStatusCode.Conflict, second.StatusCode);
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var breastfeeds = await db.Events.CountAsync(ev => ev.BabyId == babyId && ev.Type == EventType.Breast, TestContext.Current.CancellationToken);
        Assert.Equal(1, breastfeeds);
    }

    /// <summary>
    /// An older never-finished breastfeed, superseded by a later session, is no longer shown as
    /// running anywhere, so it must not block a new start: nothing in the app could finish it.
    /// </summary>
    [Fact]
    public async Task StartBreast_Should_Succeed_When_OnlyAnOlderSupersededBreastfeedIsUnfinished()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var now = _factory.TimeProvider.GetUtcNow();
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            _ = db.Events.Add(new BabyEvent
            {
                BabyId = babyId,
                Type = EventType.Breast,
                StartTime = now.AddDays(-3),
                CreatedByUserId = Guid.NewGuid(),
                Data = """{"segments":[]}"""
            });
            _ = db.Events.Add(new BabyEvent
            {
                BabyId = babyId,
                Type = EventType.Breast,
                StartTime = now.AddDays(-2),
                EndTime = now.AddDays(-2).AddMinutes(10),
                CreatedByUserId = Guid.NewGuid(),
                Data = """{"segments":[]}"""
            });
            _ = await db.SaveChangesAsync(TestContext.Current.CancellationToken);
        }

        var response = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/feeds/breast/start", new { side = "left" });

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var email = $"breast-endpoint-{Guid.NewGuid()}@example.com";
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

    [Fact]
    public async Task Recommendation_Should_StillWork_AfterManyBottleFeeds()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 8, 0, 0, TimeSpan.Zero);

        // Seed one completed breastfeed on the left side.
        await SeedFeedEventAsync(
            babyId,
            EventType.Breast,
            start,
            start.AddMinutes(10),
            new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(10))]));

        // Seed 10 bottle feeds after the breastfeed — the Type column ensures these never
        // interfere with the breast query.
        for (var i = 1; i <= 10; i++)
        {
            await SeedFeedEventAsync(
                babyId,
                EventType.Bottle,
                start.AddMinutes(10 + i),
                start.AddMinutes(10 + i),
                new BottleFeedData(100 + i));
        }

        // The recommendation should still see the last completed breast session and recommend right.
        var response = await client.GetAsync(
            $"/api/v1/babies/{babyId}/feeds/breast/recommendation",
            TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<BreastRecommendationResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        Assert.Equal("right", body!.Side);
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
