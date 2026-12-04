namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Events;
using BabyTabs.Api.Households;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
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

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Null(body!.LastSleep);
        Assert.Null(body.LastFeed);
        Assert.Null(body.LastDiaper);
        Assert.Null(body.SuggestedNextBreastSide);
    }

    [Fact]
    public async Task GetToday_Should_ReturnSeededSummary_AndRoundTripKindDiscriminator()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var now = DateTimeOffset.UtcNow;
        var sleepEventId = await SeedEventAsync(babyId, EventType.Sleep, now.AddMinutes(-30), now.AddMinutes(-5), "{}");
        _ = await SeedEventAsync(babyId, EventType.Diaper, now.AddMinutes(-10), now.AddMinutes(-10), """{"pee":true,"poop":false}""");
        _ = await SeedEventAsync(babyId, EventType.Bottle, now.AddMinutes(-5), now.AddMinutes(-5), """{"amountMl":90}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(sleepEventId, body!.LastSleep!.EventId);
        Assert.Equal("pee", body!.LastDiaper!.DiaperType);
        var lastFeed = Assert.IsType<BottleFeedSummaryResponse>(body.LastFeed);
        Assert.Equal(90, lastFeed.AmountMl);
    }

    [Fact]
    public async Task GetToday_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (client, _) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}/today", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }

    [Fact]
    public async Task GetToday_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await SignInWithBabyAsync();
        var (outsider, _) = await SignInWithBabyAsync();

        var response = await outsider.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task GetToday_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}/today", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task GetToday_Should_ScopeDiaperCountsToTheRequestedDate()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero);
        _ = await SeedEventAsync(babyId, EventType.Diaper, at, at, """{"pee":true,"poop":false}""");

        var onThatDate = await client.GetAsync($"/api/v1/babies/{babyId}/today?date=2026-07-02", TestContext.Current.CancellationToken);
        var onAnotherDate = await client.GetAsync($"/api/v1/babies/{babyId}/today?date=2026-07-03", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, onThatDate.StatusCode);
        var counted = await onThatDate.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var notCounted = await onAnotherDate.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(1, counted!.DiaperCounts.Total);
        Assert.Equal(0, notCounted!.DiaperCounts.Total);
    }

    [Fact]
    public async Task GetToday_Should_IncludeVitaminD_ForTheRequestedDate_MatchingTheTimeline()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(babyId, EventType.VitaminD, at, at, """{"drops":5}""");

        var today = await client.GetAsync($"/api/v1/babies/{babyId}/today?date=2026-07-02", TestContext.Current.CancellationToken);
        var events = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, today.StatusCode);
        var todayBody = await today.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.NotNull(todayBody!.VitaminD);
        Assert.Equal(eventId, todayBody.VitaminD.EventId);
        Assert.Equal(at, todayBody.VitaminD.At);

        Assert.Equal(HttpStatusCode.OK, events.StatusCode);
        var eventsBody = await events.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var timelineRow = Assert.Single(eventsBody!);
        Assert.Equal(EventType.VitaminD, timelineRow.Type);
        var detail = Assert.IsType<VitaminDDetailResponse>(timelineRow.Detail);
        Assert.Equal(5, detail.Drops);
    }

    [Fact]
    public async Task GetToday_Should_ReturnNullVitaminD_WhenNoDoseIsLoggedForTheRequestedDate()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/today?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Null(body!.VitaminD);
    }

    [Fact]
    public async Task GetToday_Should_ReturnValidationProblem_When_DateIsMalformed()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/today?date=not-a-date", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey("date"));
    }

    [Fact]
    public async Task GetToday_Should_Succeed_When_NoDateIsSupplied()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(0, body!.DiaperCounts.Total);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnEmptyArray_ForDayWithNoEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Empty(body!);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnBreastfeedSegments_InStoredOrder()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var day = new DateTimeOffset(2026, 7, 2, 0, 0, 0, TimeSpan.Zero);
        _ = await SeedEventAsync(
            babyId,
            EventType.Breast,
            day.AddHours(9),
            day.AddHours(9).AddMinutes(25),
            """{"segments":[{"side":"left","startedAt":"2026-07-02T09:00:00Z","endedAt":"2026-07-02T09:15:00Z"},{"side":"right","startedAt":"2026-07-02T09:15:00Z","endedAt":"2026-07-02T09:25:00Z"}]}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var events = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var detail = Assert.IsType<BreastfeedDetailResponse>(Assert.Single(events!).Detail);
        Assert.Collection(
            detail.Segments,
            first =>
            {
                Assert.Equal("left", first.Side);
                Assert.Equal(new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero), first.StartedAt);
                Assert.Equal(new DateTimeOffset(2026, 7, 2, 9, 15, 0, TimeSpan.Zero), first.EndedAt);
            },
            second =>
            {
                Assert.Equal("right", second.Side);
                Assert.Equal(new DateTimeOffset(2026, 7, 2, 9, 15, 0, TimeSpan.Zero), second.StartedAt);
                Assert.Equal(new DateTimeOffset(2026, 7, 2, 9, 25, 0, TimeSpan.Zero), second.EndedAt);
            });

        // The aggregates this task did not touch still describe the same session.
        Assert.Equal(15, detail.LeftMinutes);
        Assert.Equal(10, detail.RightMinutes);
        Assert.Equal(25, detail.DurationMinutes);
        Assert.False(detail.IsActive);
    }

    [Fact]
    public async Task GetEvents_Should_ServeDayMinutesPerDay_ButNullOnMutationResponses()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var (midnight, _) = AppTimeZone.DayRange(new DateOnly(2026, 7, 2));
        var sleepId = await SeedEventAsync(babyId, EventType.Sleep, midnight.AddHours(-2), midnight.AddHours(6), "{}");
        var diaperAt = midnight.AddHours(7);
        _ = await SeedEventAsync(babyId, EventType.Diaper, diaperAt, diaperAt, """{"pee":true,"poop":false}""");

        var day1 = await client.GetFromJsonAsync<EventResponse[]>(
            $"/api/v1/babies/{babyId}/events?date=2026-07-01", AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var day2 = await client.GetFromJsonAsync<EventResponse[]>(
            $"/api/v1/babies/{babyId}/events?date=2026-07-02", AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{sleepId}", new { });

        Assert.Equal(120, Assert.Single(day1!).DayMinutes);
        Assert.Equal(2, day2!.Length);
        Assert.Equal(360, day2.Single(ev => ev.Id == sleepId).DayMinutes);
        Assert.Null(day2.Single(ev => ev.Type == EventType.Diaper).DayMinutes);
        Assert.Equal(HttpStatusCode.OK, patch.StatusCode);
        using var patched = await JsonDocument.ParseAsync(
            await patch.Content.ReadAsStreamAsync(TestContext.Current.CancellationToken),
            cancellationToken: TestContext.Current.CancellationToken);
        Assert.Equal(JsonValueKind.Null, patched.RootElement.GetProperty("dayMinutes").ValueKind);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnOpenSegmentWithNullEnd_ForActiveBreastfeed()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        // An active session is not editable, but the read shape still has to describe it honestly —
        // an omitted segment would make the row look like it had never started a side.
        _ = await SeedEventAsync(
            babyId,
            EventType.Breast,
            new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero),
            null,
            """{"segments":[{"side":"left","startedAt":"2026-07-02T09:00:00Z","endedAt":null}]}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        var events = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var detail = Assert.IsType<BreastfeedDetailResponse>(Assert.Single(events!).Detail);
        var segment = Assert.Single(detail.Segments);
        Assert.Equal("left", segment.Side);
        Assert.Null(segment.EndedAt);
        Assert.True(detail.IsActive);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnBothSegments_ForPausedThenFinishedBreastfeed()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        // The 10-minute gap between the two segments is the pause. It is implied by the segment
        // boundaries, never stored as a field — so the read path has to carry both segments for a
        // client to be able to see it at all.
        _ = await SeedEventAsync(
            babyId,
            EventType.Breast,
            new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 7, 2, 9, 30, 0, TimeSpan.Zero),
            """{"segments":[{"side":"left","startedAt":"2026-07-02T09:00:00Z","endedAt":"2026-07-02T09:10:00Z"},{"side":"left","startedAt":"2026-07-02T09:20:00Z","endedAt":"2026-07-02T09:30:00Z"}]}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        var events = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var detail = Assert.IsType<BreastfeedDetailResponse>(Assert.Single(events!).Detail);
        Assert.Equal(2, detail.Segments.Count);
        Assert.Equal(new DateTimeOffset(2026, 7, 2, 9, 10, 0, TimeSpan.Zero), detail.Segments[0].EndedAt);
        Assert.Equal(new DateTimeOffset(2026, 7, 2, 9, 20, 0, TimeSpan.Zero), detail.Segments[1].StartedAt);

        // 30 minutes of wall clock, 20 of feeding — the pause is excluded from the totals.
        Assert.Equal(20, detail.LeftMinutes);
        Assert.Equal(0, detail.RightMinutes);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnSeededEventsOrderedDescending()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var day = new DateTimeOffset(2026, 7, 2, 0, 0, 0, TimeSpan.Zero);
        _ = await SeedEventAsync(babyId, EventType.Diaper, day.AddHours(10), day.AddHours(10), """{"pee":true,"poop":false}""");
        _ = await SeedEventAsync(babyId, EventType.Diaper, day.AddHours(15), day.AddHours(15), """{"pee":false,"poop":true}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var events = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(2, events!.Length);
        var firstDetail = Assert.IsType<DiaperDetailResponse>(events[0].Detail);
        var secondDetail = Assert.IsType<DiaperDetailResponse>(events[1].Detail);
        Assert.Equal("poop", firstDetail.DiaperType);
        Assert.Equal("pee", secondDetail.DiaperType);
        Assert.Equal(EventType.Diaper, events[0].Type);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnDistinctLoggedByNames_ForDifferentCreators()
    {
        var (ownerClient, ownerUserId) = await SignInAsync("timeline-owner");
        await SetMyNameAsync(ownerClient, "Alice");
        var household = await PostWithCsrfAsync(ownerClient, "/api/v1/households", new { });
        var householdBody = await household.Content.ReadFromJsonAsync<HouseholdResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var (partnerClient, _) = await SignInAsync("timeline-partner");
        await SetMyNameAsync(partnerClient, "Bob");
        var join = await PostWithCsrfAsync(partnerClient, "/api/v1/households/join", new { code = householdBody!.InviteCode });
        Assert.Equal(HttpStatusCode.OK, join.StatusCode);

        var createBaby = await PostWithCsrfAsync(ownerClient, "/api/v1/babies", new
        {
            name = "Elsa",
            birthDate = "2026-06-14",
            avatarColor = "sage"
        });
        var baby = await createBaby.Content.ReadFromJsonAsync<BabyResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);

        var first = await PostWithCsrfAsync(
            ownerClient,
            $"/api/v1/babies/{baby!.Id}/diapers",
            new { pee = true, poop = false, size = "small", changedAt = "2026-07-02T08:00:00Z" });
        Assert.Equal(HttpStatusCode.OK, first.StatusCode);

        var second = await PostWithCsrfAsync(
            partnerClient,
            $"/api/v1/babies/{baby.Id}/diapers",
            new { pee = false, poop = true, size = "small", changedAt = "2026-07-02T09:00:00Z" });
        Assert.Equal(HttpStatusCode.OK, second.StatusCode);

        var response = await ownerClient.GetAsync($"/api/v1/babies/{baby.Id}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var events = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal(2, events!.Length);
        Assert.Contains(events, ev => ev.LoggedByName == "Alice");
        Assert.Contains(events, ev => ev.LoggedByName == "Bob");
        Assert.DoesNotContain(events, ev => ev.LoggedByName == null);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var ownerCreatedCount = await db.Events.CountAsync(
            ev => ev.BabyId == baby.Id && ev.CreatedByUserId == ownerUserId,
            TestContext.Current.CancellationToken);
        Assert.Equal(1, ownerCreatedCount);
    }

    [Fact]
    public async Task GetEvents_Should_ExcludeEventsOutsideStockholmDayBoundary()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var (dayStart, dayEnd) = AppTimeZone.DayRange(new DateOnly(2026, 7, 2));
        _ = await SeedEventAsync(babyId, EventType.Diaper, dayStart.AddSeconds(-1), dayStart.AddSeconds(-1), """{"pee":true,"poop":false}""");
        _ = await SeedEventAsync(babyId, EventType.Diaper, dayEnd, dayEnd, """{"pee":true,"poop":false}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        var body = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Empty(body!);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnEventFromThePreviousUtcDay_When_ItFallsInTheStockholmDay()
    {
        // 22:30 UTC on 2026-07-01 is 00:30 Stockholm on 2026-07-02: the client asks for a Stockholm
        // date and the API answers with the Stockholm day, end to end.
        var (client, babyId) = await SignInWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 1, 22, 30, 0, TimeSpan.Zero);
        _ = await SeedEventAsync(babyId, EventType.Diaper, at, at, """{"pee":true,"poop":false}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var body = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        _ = Assert.Single(body!);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnNullLoggedByName_WhenCreatorUserDoesNotResolve()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var day = new DateTimeOffset(2026, 7, 2, 0, 0, 0, TimeSpan.Zero);
        _ = await SeedEventAsync(babyId, EventType.Diaper, day.AddHours(10), day.AddHours(10), """{"pee":true,"poop":false}""");

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var events = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var only = Assert.Single(events!);
        Assert.Null(only.LoggedByName);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnNullLoggedByName_WhenCreatorNameIsNull()
    {
        var (client, babyId, userId) = await SignInWithBabyAndUserAsync();
        var at = new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero);
        _ = await SeedEventAsync(
            babyId,
            EventType.Diaper,
            at,
            at,
            """{"pee":true,"poop":false}""",
            createdByUserId: userId);

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var events = await response.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var only = Assert.Single(events!);
        Assert.Null(only.LoggedByName);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnValidationProblem_ForMalformedDate()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=not-a-date", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnValidationProblem_WhenDateMissing()
    {
        var (client, babyId) = await SignInWithBabyAsync();

        var response = await client.GetAsync($"/api/v1/babies/{babyId}/events", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
    }

    [Fact]
    public async Task GetEvents_Should_ReturnUnauthorized_WhenNotAuthenticated()
    {
        var client = _factory.CreateClient();

        var response = await client.GetAsync($"/api/v1/babies/{Guid.NewGuid()}/events?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task DeleteEvent_Should_ReturnNoContent_AndExcludeEventFromTodayAndDateEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var timestamp = new DateTimeOffset(2026, 7, 2, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Diaper,
            timestamp,
            timestamp,
            """{"pee":true,"poop":false}""");

        var delete = await DeleteWithCsrfAsync(client, $"/api/v1/events/{eventId}");

        Assert.Equal(HttpStatusCode.NoContent, delete.StatusCode);
        var today = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, today.StatusCode);
        var todayBody = await today.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Null(todayBody!.LastDiaper);
        Assert.Equal(0, todayBody.DiaperCounts.Total);

        var events = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, events.StatusCode);
        var eventsBody = await events.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Empty(eventsBody!);
    }

    [Fact]
    public async Task PatchEvent_Should_ReturnOk_AndReflectUpdatedFieldsInTodayAndEvents()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var fedAt = new DateTimeOffset(2026, 7, 2, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Bottle,
            fedAt,
            fedAt,
            """{"amountMl":90}""");

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new { amountMl = 120, notes = "edited" });

        Assert.Equal(HttpStatusCode.OK, patch.StatusCode);
        var updated = await patch.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal("edited", updated!.Notes);
        var detail = Assert.IsType<BottleDetailResponse>(updated.Detail);
        Assert.Equal(120, detail.AmountMl);

        var today = await client.GetAsync($"/api/v1/babies/{babyId}/today", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, today.StatusCode);
        var todayBody = await today.Content.ReadFromJsonAsync<TodayResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var lastFeed = Assert.IsType<BottleFeedSummaryResponse>(todayBody!.LastFeed);
        Assert.Equal(120, lastFeed.AmountMl);

        var events = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, events.StatusCode);
        var eventsBody = await events.Content.ReadFromJsonAsync<EventResponse[]>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        var updatedEvent = Assert.Single(eventsBody!);
        Assert.Equal("edited", updatedEvent.Notes);
        var updatedDetail = Assert.IsType<BottleDetailResponse>(updatedEvent.Detail);
        Assert.Equal(120, updatedDetail.AmountMl);
    }

    [Fact]
    public async Task PatchEvent_Should_EditDiaperSizeAndReturnStructuredDiaperDetail()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var timestamp = new DateTimeOffset(2026, 7, 2, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Diaper,
            timestamp,
            timestamp,
            """{"pee":true,"poop":false}""");

        var largeBoth = await PatchWithCsrfAsync(
            client,
            $"/api/v1/events/{eventId}",
            new { pee = true, poop = true, size = "large" });

        Assert.Equal(HttpStatusCode.OK, largeBoth.StatusCode);
        var largeBody = await largeBoth.Content.ReadFromJsonAsync<EventResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var largeDetail = Assert.IsType<DiaperDetailResponse>(largeBody!.Detail);
        Assert.Equal("both", largeDetail.DiaperType);
        Assert.Equal(DiaperSize.Large, largeDetail.Size);

        var empty = await PatchWithCsrfAsync(
            client,
            $"/api/v1/events/{eventId}",
            new { pee = false, poop = false, size = (string?)null });

        Assert.Equal(HttpStatusCode.OK, empty.StatusCode);
        var emptyBody = await empty.Content.ReadFromJsonAsync<EventResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var emptyDetail = Assert.IsType<DiaperDetailResponse>(emptyBody!.Detail);
        Assert.Equal("empty", emptyDetail.DiaperType);
        Assert.Null(emptyDetail.Size);
    }

    [Fact]
    public async Task PatchEvent_Should_UpdateOnlyDiaperSize_ForExistingPeeDiaper()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var timestamp = new DateTimeOffset(2026, 7, 2, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Diaper,
            timestamp,
            timestamp,
            """{"pee":true,"poop":false}""");

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new { size = "large" });

        Assert.Equal(HttpStatusCode.OK, patch.StatusCode);
        var body = await patch.Content.ReadFromJsonAsync<EventResponse>(
            AuthApiFactory.JsonOptions,
            TestContext.Current.CancellationToken);
        var detail = Assert.IsType<DiaperDetailResponse>(body!.Detail);
        Assert.Equal("pee", detail.DiaperType);
        Assert.Equal(DiaperSize.Large, detail.Size);
    }

    [Fact]
    public async Task PatchEvent_Should_ReturnValidationProblem_ForIllegalField()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var changedAt = new DateTimeOffset(2026, 7, 2, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Diaper,
            changedAt,
            changedAt,
            """{"pee":true,"poop":false}""");

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new { amountMl = 30 });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patch.StatusCode);
        var problem = await patch.Content.ReadFromJsonAsync<ValidationProblemDetails>(cancellationToken: TestContext.Current.CancellationToken);
        Assert.NotNull(problem);
        Assert.True(problem.Errors.ContainsKey("amountMl"));
    }

    [Fact]
    public async Task PatchEvent_Should_ReplaceBreastfeedSegments_AndDeriveWindow()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 2, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Breast,
            start,
            start.AddMinutes(10),
            """{"segments":[{"side":"left","startedAt":"2026-07-02T08:00:00Z","endedAt":"2026-07-02T08:10:00Z"}]}""");

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new
        {
            notes = "edited",
            segments = new[]
            {
                new { side = "left", startedAt = "2026-07-02T07:50:00Z", endedAt = "2026-07-02T08:10:00Z" },
                new { side = "right", startedAt = "2026-07-02T08:10:00Z", endedAt = "2026-07-02T08:25:00Z" }
            }
        });

        Assert.Equal(HttpStatusCode.OK, patch.StatusCode);
        var updated = await patch.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.Equal("edited", updated!.Notes);
        Assert.Equal(new DateTimeOffset(2026, 7, 2, 7, 50, 0, TimeSpan.Zero), updated.StartTime);
        Assert.Equal(new DateTimeOffset(2026, 7, 2, 8, 25, 0, TimeSpan.Zero), updated.EndTime);

        var detail = Assert.IsType<BreastfeedDetailResponse>(updated.Detail);
        Assert.Equal(20, detail.LeftMinutes);
        Assert.Equal(15, detail.RightMinutes);
        Assert.Equal(35, detail.DurationMinutes);
        Assert.Equal(2, detail.Segments.Count);
    }

    [Fact]
    public async Task PatchEvent_Should_ReturnValidationProblem_ForOutOfOrderBreastfeedSegments()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 2, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Breast,
            start,
            start.AddMinutes(10),
            """{"segments":[{"side":"left","startedAt":"2026-07-02T08:00:00Z","endedAt":"2026-07-02T08:10:00Z"}]}""");

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new
        {
            segments = new[]
            {
                new { side = "left", startedAt = "2026-07-02T08:00:00Z", endedAt = "2026-07-02T08:10:00Z" },
                new { side = "right", startedAt = "2026-07-02T08:05:00Z", endedAt = "2026-07-02T08:20:00Z" }
            }
        });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patch.StatusCode);
        var problem = await patch.Content.ReadFromJsonAsync<ValidationProblemDetails>(cancellationToken: TestContext.Current.CancellationToken);
        Assert.NotNull(problem);
        Assert.True(problem.Errors.ContainsKey("segments"));
    }

    /// <summary>A null entry in the segment list is a field error, not a server error.</summary>
    [Fact]
    public async Task PatchEvent_Should_ReturnValidationProblem_WhenASegmentIsNull()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 2, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Breast,
            start,
            start.AddMinutes(10),
            """{"segments":[{"side":"left","startedAt":"2026-07-02T08:00:00Z","endedAt":"2026-07-02T08:10:00Z"}]}""");

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new { segments = new object?[] { null } });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patch.StatusCode);
        var problem = await patch.Content.ReadFromJsonAsync<ValidationProblemDetails>(cancellationToken: TestContext.Current.CancellationToken);
        Assert.NotNull(problem);
        Assert.True(problem.Errors.ContainsKey("segments"));
    }

    [Fact]
    public async Task PatchEvent_Should_ReturnValidationProblem_WhenBreastfeedSegmentHasNoEnd()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 2, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Breast,
            start,
            start.AddMinutes(10),
            """{"segments":[{"side":"left","startedAt":"2026-07-02T08:00:00Z","endedAt":"2026-07-02T08:10:00Z"}]}""");

        // endedAt is nullable on the wire purely so this lands as a 422 naming `segments` rather
        // than a deserialization failure.
        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new
        {
            segments = new[] { new { side = "left", startedAt = "2026-07-02T08:00:00Z", endedAt = (string?)null } }
        });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patch.StatusCode);
        var problem = await patch.Content.ReadFromJsonAsync<ValidationProblemDetails>(cancellationToken: TestContext.Current.CancellationToken);
        Assert.NotNull(problem);
        Assert.True(problem.Errors.ContainsKey("segments"));
    }

    [Fact]
    public async Task PatchEvent_Should_ReturnValidationProblem_WhenEditingEndTimeForActiveSleep()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 2, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(babyId, EventType.Sleep, start, null, "{}");

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new { endTime = "2026-07-02T08:15:00Z" });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, patch.StatusCode);
        var problem = await patch.Content.ReadFromJsonAsync<ValidationProblemDetails>(cancellationToken: TestContext.Current.CancellationToken);
        Assert.NotNull(problem);
        Assert.True(problem.Errors.ContainsKey("endTime"));
    }

    [Fact]
    public async Task PatchEvent_Should_SucceedForEmptyBody_AndOnlyBumpUpdatedAt()
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 2, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Diaper,
            at,
            at,
            """{"pee":true,"poop":false}""");

        using var beforeScope = _factory.Services.CreateScope();
        var beforeDb = beforeScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var before = await beforeDb.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        var expectedUpdatedAt = _factory.TimeProvider.GetUtcNow();

        var patch = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new { });

        Assert.Equal(HttpStatusCode.OK, patch.StatusCode);
        var updated = await patch.Content.ReadFromJsonAsync<EventResponse>(AuthApiFactory.JsonOptions, TestContext.Current.CancellationToken);
        Assert.NotNull(updated);
        Assert.Equal(before.StartTime, updated.StartTime);
        Assert.Equal(before.EndTime, updated.EndTime);
        Assert.Equal(before.Notes, updated.Notes);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        Assert.Equal(before.StartTime, persisted.StartTime);
        Assert.Equal(before.EndTime, persisted.EndTime);
        Assert.Equal(before.Notes, persisted.Notes);
        Assert.True((persisted.UpdatedAt - expectedUpdatedAt).Duration() < TimeSpan.FromMilliseconds(1));
    }

    [Fact]
    public async Task PatchEvent_Should_ReturnNotFoundForbiddenAndDeletedErrors()
    {
        var (client, babyId, userId) = await SignInWithBabyAndUserAsync();
        var (outsider, _) = await SignInWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 2, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAsync(
            babyId,
            EventType.Diaper,
            at,
            at,
            """{"pee":true,"poop":false}""",
            createdByUserId: userId);

        var unknown = await PatchWithCsrfAsync(client, $"/api/v1/events/{Guid.NewGuid()}", new { notes = "x" });
        Assert.Equal(HttpStatusCode.NotFound, unknown.StatusCode);

        var forbidden = await PatchWithCsrfAsync(outsider, $"/api/v1/events/{eventId}", new { notes = "x" });
        Assert.Equal(HttpStatusCode.Forbidden, forbidden.StatusCode);

        var deletedAt = DateTimeOffset.UtcNow;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            var existing = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
            db.Entry(existing).Property(ev => ev.DeletedAt).CurrentValue = deletedAt;
            _ = await db.SaveChangesAsync(TestContext.Current.CancellationToken);
        }

        var deleted = await PatchWithCsrfAsync(client, $"/api/v1/events/{eventId}", new { notes = "x" });
        Assert.Equal(HttpStatusCode.NotFound, deleted.StatusCode);
    }

    /// <summary>
    /// A completed sleep's new bounds must fall on Stockholm days between the baby's birth date and
    /// today, like breastfeed segments: a mistyped year would otherwise be counted by the sleep
    /// history and the Today card until someone found the row.
    /// </summary>
    [Theory]
    [InlineData("endTime", 400)]
    [InlineData("startTime", -1)]
    public async Task PatchSleep_Should_Return422_When_ABoundFallsOutsideBirthToToday(string field, int offsetDays)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var now = _factory.TimeProvider.GetUtcNow();
        var sleepId = await SeedEventAsync(babyId, EventType.Sleep, now.AddHours(-2), now.AddHours(-1), "{}");
        var outside = offsetDays > 0
            ? now.AddDays(offsetDays)
            : new DateTimeOffset(2026, 6, 13, 12, 0, 0, TimeSpan.Zero);

        var response = await PatchWithCsrfAsync(client, $"/api/v1/events/{sleepId}", new Dictionary<string, object> { [field] = outside });

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey(field));
    }

    /// <summary>
    /// A diaper or bottle logged on a day after today (or before birth) is rejected: the latest
    /// event by start time is what the Today card shows, so a mistyped future time would stay the
    /// "last diaper"/"last feed" until deleted, and neither type's time can be edited later.
    /// </summary>
    [Theory]
    [InlineData("diapers", "changedAt", 2)]
    [InlineData("diapers", "changedAt", -1)]
    [InlineData("feeds/bottle", "fedAt", 2)]
    [InlineData("feeds/bottle", "fedAt", -1)]
    public async Task LogInstantEvent_Should_Return422_When_TimeFallsOutsideBirthToToday(string path, string field, int offsetDays)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var at = offsetDays > 0
            ? _factory.TimeProvider.GetUtcNow().AddDays(offsetDays)
            : new DateTimeOffset(2026, 6, 13, 12, 0, 0, TimeSpan.Zero);
        var body = new Dictionary<string, object> { [field] = at, ["pee"] = true, ["size"] = "small", ["amountMl"] = 90 };

        var response = await PostWithCsrfAsync(client, $"/api/v1/babies/{babyId}/{path}", body);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        var problem = await response.Content.ReadFromJsonAsync<ValidationProblemDetails>(TestContext.Current.CancellationToken);
        Assert.True(problem!.Errors.ContainsKey(field));
    }

    /// <summary>
    /// A breastfeed row whose data is valid JSON in the wrong shape (passes the json_valid CHECK)
    /// is skipped like any other malformed row instead of failing the whole Today and timeline
    /// responses for every member of the household.
    /// </summary>
    [Theory]
    [InlineData("{}")]
    [InlineData("""{"segments":null}""")]
    [InlineData("""{"segments":[null]}""")]
    public async Task GetTodayAndEvents_Should_Succeed_When_ABreastfeedRowHasNoUsableSegments(string data)
    {
        var (client, babyId) = await SignInWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 2, 8, 0, 0, TimeSpan.Zero);
        _ = await SeedEventAsync(babyId, EventType.Breast, start, start.AddMinutes(10), data);

        var events = await client.GetAsync($"/api/v1/babies/{babyId}/events?date=2026-07-02", TestContext.Current.CancellationToken);
        var today = await client.GetAsync($"/api/v1/babies/{babyId}/today?date=2026-07-02", TestContext.Current.CancellationToken);

        Assert.Equal(HttpStatusCode.OK, events.StatusCode);
        Assert.Equal(HttpStatusCode.OK, today.StatusCode);
    }

    private async Task<(HttpClient Client, Guid BabyId)> SignInWithBabyAsync()
    {
        var (client, babyId, _) = await SignInWithBabyAndUserAsync();
        return (client, babyId);
    }

    private async Task<(HttpClient Client, Guid BabyId, Guid UserId)> SignInWithBabyAndUserAsync()
    {
        var email = $"event-endpoint-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var verify = await client.SignInAsync(_factory, email);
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

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var user = await db.Users.SingleAsync(existing => existing.Email == email, TestContext.Current.CancellationToken);

        return (client, baby!.Id, user.Id);
    }

    private async Task<(HttpClient Client, Guid UserId)> SignInAsync(string emailPrefix)
    {
        var email = $"{emailPrefix}-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var verify = await client.SignInAsync(_factory, email, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, verify.StatusCode);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var user = await db.Users.SingleAsync(existing => existing.Email == email, TestContext.Current.CancellationToken);
        return (client, user.Id);
    }

    private static async Task SetMyNameAsync(HttpClient client, string name)
    {
        var response = await PatchWithCsrfAsync(client, "/api/v1/auth/me", new { name, language = "en" });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    private static Task<HttpResponseMessage> PostWithCsrfAsync(HttpClient client, string path, object body) =>
        SendWithCsrfAsync(client, HttpMethod.Post, path, body);

    private static Task<HttpResponseMessage> PatchWithCsrfAsync(HttpClient client, string path, object body) =>
        SendWithCsrfAsync(client, HttpMethod.Patch, path, body);

    private static Task<HttpResponseMessage> DeleteWithCsrfAsync(HttpClient client, string path) =>
        SendWithCsrfAsync(client, HttpMethod.Delete, path);

    private static async Task<HttpResponseMessage> SendWithCsrfAsync(
        HttpClient client,
        HttpMethod method,
        string path,
        object? body = null)
    {
        var antiforgery = await client.GetFromJsonAsync<AntiforgeryTokenResponse>("/api/v1/auth/antiforgery");
        using var request = new HttpRequestMessage(method, path);
        if (body is not null)
        {
            request.Content = JsonContent.Create(body);
        }

        request.Headers.Add("X-CSRF-TOKEN", antiforgery!.Token);
        return await client.SendAsync(request);
    }

    private async Task<Guid> SeedEventAsync(
        Guid babyId,
        EventType type,
        DateTimeOffset startTime,
        DateTimeOffset? endTime,
        string data,
        Guid? createdByUserId = null)
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var seeded = new BabyEvent
        {
            BabyId = babyId,
            Type = type,
            StartTime = startTime,
            EndTime = endTime,
            CreatedByUserId = createdByUserId ?? Guid.NewGuid(),
            Data = data
        };
        _ = db.Events.Add(seeded);
        _ = await db.SaveChangesAsync();
        return seeded.Id;
    }
}
