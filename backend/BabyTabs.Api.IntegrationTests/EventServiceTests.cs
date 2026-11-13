namespace BabyTabs.Api.IntegrationTests;

using System.Globalization;
using System.Net.Http.Json;
using System.Text.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Time.Testing;

/// <summary>Integration tests for <see cref="IEventService"/> backed by EF Core + Postgres.</summary>
public class EventServiceTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public EventServiceTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task GetTodayAsync_Should_ReturnAllNull_ForBabyWithNoEvents()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Null(summary.LastSleep);
        Assert.Null(summary.LastFeed);
        Assert.Null(summary.LastDiaper);
        Assert.Null(summary.SuggestedNextBreastSide);
        Assert.Equal(new DiaperCounts(0, 0, 0, 0), summary.DiaperCounts);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReturnCompletedSleepSummary()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = DateTimeOffset.UtcNow.AddHours(-2);
        await SeedEventAsync(babyId, userId, EventType.Sleep, start, start.AddMinutes(55), "{}");
        using var verifyScope = _factory.Services.CreateScope();
        var verifyDb = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var sleepEventId = await verifyDb.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Sleep)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.NotNull(summary.LastSleep);
        Assert.Equal(sleepEventId, summary.LastSleep.EventId);
        Assert.False(summary.LastSleep.IsActive);
        Assert.Equal(55, summary.LastSleep.DurationMinutes);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReturnActiveSleepSummary_WithNullDuration()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = DateTimeOffset.UtcNow.AddMinutes(-30);
        await SeedEventAsync(babyId, userId, EventType.Sleep, start, null, "{}");
        using var verifyScope = _factory.Services.CreateScope();
        var verifyDb = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var sleepEventId = await verifyDb.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Sleep)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.True(summary.LastSleep!.IsActive);
        Assert.Equal(sleepEventId, summary.LastSleep.EventId);
        Assert.Null(summary.LastSleep.DurationMinutes);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReturnBottleFeedSummary()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = DateTimeOffset.UtcNow.AddMinutes(-15);
        await SeedEventAsync(babyId, userId, EventType.Bottle, at, at, SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        var bottle = Assert.IsType<BottleFeedSummary>(summary.LastFeed);
        Assert.Equal(90, bottle.AmountMl);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReturnBreastFeedSummary_AndRecommendation_ForCompletedSession()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = DateTimeOffset.UtcNow.AddHours(-1);
        var data = new BreastFeedData(
        [
            new BreastSegment("left", start, start.AddMinutes(12)),
            new BreastSegment("right", start.AddMinutes(12), start.AddMinutes(16))
        ]);
        await SeedEventAsync(babyId, userId, EventType.Breast, start, start.AddMinutes(16), SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        var breast = Assert.IsType<BreastFeedSummary>(summary.LastFeed);
        Assert.False(breast.IsActive);
        Assert.Equal(12, breast.LeftMinutes);
        Assert.Equal(4, breast.RightMinutes);
        Assert.Equal("right", summary.SuggestedNextBreastSide);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReportFeedEndTime_AsLastFeedTimestamp_ForCompletedBreastfeed()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = DateTimeOffset.UtcNow.AddHours(-1);
        var end = start.AddMinutes(30);
        var data = new BreastFeedData([new BreastSegment("left", start, end)]);
        await SeedEventAsync(babyId, userId, EventType.Breast, start, end, SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        var breast = Assert.IsType<BreastFeedSummary>(summary.LastFeed);
        // "Last feed" counts from when the feed stopped, not when it started — a 30-minute session
        // that just ended must not read as "30 min ago". Compared with a tolerance because Postgres
        // `timestamptz` keeps microseconds while `DateTimeOffset` keeps 100ns ticks; the two
        // candidate values are 30 minutes apart, so 1ms cannot blur them.
        Assert.Equal(end, breast.At, TimeSpan.FromMilliseconds(1));
    }

    [Fact]
    public async Task GetTodayAsync_Should_StillRecommendSide_WhenManyBottlesFollowTheLastBreastfeed()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var breastStart = DateTimeOffset.UtcNow.AddDays(-30);
        var data = new BreastFeedData(
        [
            new BreastSegment("left", breastStart, breastStart.AddMinutes(20)),
            new BreastSegment("right", breastStart.AddMinutes(20), breastStart.AddMinutes(24))
        ]);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            breastStart,
            breastStart.AddMinutes(24),
            SerializeBreastFeedData(data));

        // Bury it under more completed bottle feeds than the old fixed lookback window scanned.
        await SeedEventsAsync(Enumerable.Range(1, 60).Select(hoursLater =>
        {
            var bottleAt = breastStart.AddHours(hoursLater);
            return (EventType.Bottle, bottleAt, (DateTimeOffset?)bottleAt, SerializeBottleFeedData(new BottleFeedData(90)));
        }), babyId, userId);

        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Equal("right", summary.SuggestedNextBreastSide);
    }

    [Fact]
    public async Task GetTodayAsync_Should_FallBackToOlderSession_WhenNewestBreastfeedDataIsMalformed()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var goodStart = DateTimeOffset.UtcNow.AddHours(-4);
        var goodData = new BreastFeedData(
        [
            new BreastSegment("left", goodStart, goodStart.AddMinutes(20)),
            new BreastSegment("right", goodStart.AddMinutes(20), goodStart.AddMinutes(24))
        ]);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            goodStart,
            goodStart.AddMinutes(24),
            SerializeBreastFeedData(goodData));

        // Valid jsonb carrying the right discriminator — so it passes the SQL filter — but a shape
        // BreastFeedData cannot deserialize. One corrupt row must degrade to the previous session,
        // not wipe the recommendation out.
        var corruptStart = DateTimeOffset.UtcNow.AddHours(-1);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            corruptStart,
            corruptStart.AddMinutes(10),
            """{"segments":"oops"}""");

        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Equal("right", summary.SuggestedNextBreastSide);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ExcludeActiveBreastfeedSession_FromRecommendation()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = DateTimeOffset.UtcNow.AddMinutes(-5);
        var data = new BreastFeedData([new BreastSegment("left", start, null)]);
        await SeedEventAsync(babyId, userId, EventType.Breast, start, null, SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        var breast = Assert.IsType<BreastFeedSummary>(summary.LastFeed);
        Assert.True(breast.IsActive);
        Assert.Equal("left", breast.CurrentSide);
        _ = Assert.NotNull(breast.CurrentSideStartedAt);
        Assert.Null(summary.SuggestedNextBreastSide);
    }

    [Theory]
    [InlineData(true, false, "pee", DiaperSize.Small)]
    [InlineData(false, true, "poop", DiaperSize.Small)]
    [InlineData(true, true, "both", DiaperSize.Small)]
    [InlineData(false, false, "empty", null)]
    public async Task GetTodayAsync_Should_ProjectLegacyDiaperDataCorrectly(
        bool pee,
        bool poop,
        string expected,
        DiaperSize? expectedSize)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = DateTimeOffset.UtcNow.AddMinutes(-20);
        await SeedEventAsync(babyId, userId, EventType.Diaper, at, at, SerializeDiaperData(new DiaperData(pee, poop)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Equal(expected, summary.LastDiaper!.DiaperType);
        Assert.Equal(expectedSize, summary.LastDiaper.Size);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ComputeDiaperCounts_PerSection16_4Rules()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        // Anchored at noon (not real "now") so subtracting a few hours can never cross a day
        // boundary and flake depending on what time of day the suite happens to run. The anchor
        // date is the *Stockholm* one, because that is the day GetTodayAsync resolves: earlier
        // tests in this class advance the shared clock, and once it passes 22:00 UTC the UTC date
        // and the Stockholm date disagree — anchoring on the UTC date then seeds every event
        // outside the day being counted.
        var now = _factory.TimeProvider.GetUtcNow();
        var appDate = AppTimeZone.ToAppDate(now);
        var todayNoon = new DateTimeOffset(appDate.Year, appDate.Month, appDate.Day, 12, 0, 0, TimeSpan.Zero);

        await SeedEventAsync(babyId, userId, EventType.Diaper, todayNoon.AddHours(-3), todayNoon.AddHours(-3), SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, todayNoon.AddHours(-2), todayNoon.AddHours(-2), SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, todayNoon.AddHours(-1), todayNoon.AddHours(-1), SerializeDiaperData(new DiaperData(false, true)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, todayNoon.AddMinutes(-30), todayNoon.AddMinutes(-30), SerializeDiaperData(new DiaperData(true, true)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, todayNoon.AddMinutes(-10), todayNoon.AddMinutes(-10), SerializeDiaperData(new DiaperData(false, false)));
        // Excluded: yesterday, and a soft-deleted row from today.
        await SeedEventAsync(babyId, userId, EventType.Diaper, todayNoon.AddDays(-1), todayNoon.AddDays(-1), SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(
            babyId, userId, EventType.Diaper, todayNoon.AddMinutes(-5), todayNoon.AddMinutes(-5),
            SerializeDiaperData(new DiaperData(true, false)), deletedAt: DateTimeOffset.UtcNow);

        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Equal(new DiaperCounts(5, 3, 2, 1), summary.DiaperCounts);
    }

    [Fact]
    public async Task LogDiaperAsync_Should_PersistEvent_AndDefaultChangedAtToNow()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var expectedTimestamp = _factory.TimeProvider.GetUtcNow();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogDiaperAsync(
            userId,
            babyId,
            pee: true,
            poop: false,
            size: DiaperSize.Small,
            changedAt: null,
            notes: "wet through",
            ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(EventType.Diaper, record.Type);
        Assert.Equal(expectedTimestamp, record.StartTime);
        Assert.Equal(expectedTimestamp, record.EndTime);
        var detail = Assert.IsType<DiaperDetailRecord>(record.Detail);
        Assert.Equal("pee", detail.DiaperType);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(existing => existing.Id == record.Id, TestContext.Current.CancellationToken);
        Assert.Equal("wet through", persisted.Notes);
        Assert.Equal(userId, persisted.CreatedByUserId);
    }

    [Fact]
    public async Task LogDiaperAsync_Should_HonorExplicitChangedAt()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var changedAt = new DateTimeOffset(2026, 6, 20, 8, 0, 0, TimeSpan.Zero);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogDiaperAsync(
            userId,
            babyId,
            pee: false,
            poop: true,
            size: DiaperSize.Small,
            changedAt,
            notes: null,
            ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(changedAt, record.StartTime);
        Assert.Equal(changedAt, record.EndTime);
    }

    [Fact]
    public async Task LogDiaperAsync_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogDiaperAsync(
            userId,
            Guid.NewGuid(),
            true,
            false,
            DiaperSize.Small,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task LogDiaperAsync_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogDiaperAsync(
            outsiderId,
            babyId,
            true,
            false,
            DiaperSize.Small,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task LogBottleAsync_Should_PersistEvent_AndDefaultFedAtToNow()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var expectedTimestamp = _factory.TimeProvider.GetUtcNow();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogBottleAsync(userId, babyId, amountMl: 90, fedAt: null, notes: "full feed", TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(EventType.Bottle, record.Type);
        Assert.Equal(expectedTimestamp, record.StartTime);
        Assert.Equal(expectedTimestamp, record.EndTime);
        var detail = Assert.IsType<BottleDetailRecord>(record.Detail);
        Assert.Equal(90, detail.AmountMl);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(existing => existing.Id == record.Id, TestContext.Current.CancellationToken);
        Assert.Equal("full feed", persisted.Notes);
        Assert.Equal(userId, persisted.CreatedByUserId);
    }

    [Fact]
    public async Task LogBottleAsync_Should_HonorExplicitFedAt()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var fedAt = new DateTimeOffset(2026, 6, 20, 8, 0, 0, TimeSpan.Zero);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogBottleAsync(userId, babyId, amountMl: 90, fedAt, notes: null, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(fedAt, record.StartTime);
        Assert.Equal(fedAt, record.EndTime);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public async Task LogBottleAsync_Should_ReturnValidationError_WhenAmountIsNotPositive(int amountMl)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogBottleAsync(userId, babyId, amountMl, null, null, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("amountMl"));
    }

    [Fact]
    public async Task StartBreastAsync_Should_PersistOpenBreastfeedEvent_OnRequestedSide_WithRecommendedStartSide()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var previousStart = _factory.TimeProvider.GetUtcNow().AddHours(-1);
        var previousData = new BreastFeedData(
        [
            new BreastSegment("left", previousStart, previousStart.AddMinutes(12)),
            new BreastSegment("right", previousStart.AddMinutes(12), previousStart.AddMinutes(16))
        ]);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            previousStart,
            previousStart.AddMinutes(16),
            SerializeBreastFeedData(previousData));
        var expectedStart = _factory.TimeProvider.GetUtcNow();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        _ = Assert.NotNull(summary.EventId);
        Assert.Equal(expectedStart, summary.At);
        Assert.True(summary.IsActive);
        Assert.Equal(0, summary.LeftMinutes);
        Assert.Equal(0, summary.RightMinutes);
        Assert.Equal("left", summary.CurrentSide);
        Assert.Equal(expectedStart, summary.CurrentSideStartedAt);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(existing => existing.Id == summary.EventId, TestContext.Current.CancellationToken);
        Assert.Equal(EventType.Breast, persisted.Type);
        Assert.Null(persisted.EndTime);
        Assert.Equal(userId, persisted.CreatedByUserId);

        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.NotNull(data);
        Assert.Equal("right", data.RecommendedStartSide);
        _ = Assert.Single(data.Segments);
        Assert.Equal("left", data.Segments[0].Side);
        Assert.Equal(expectedStart, data.Segments[0].StartedAt);
        Assert.Null(data.Segments[0].EndedAt);
    }

    [Fact]
    public async Task StartBreastAsync_Should_ReturnValidationError_WhenSideIsInvalid()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.StartBreastAsync(userId, babyId, "middle", TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("side"));
    }

    [Fact]
    public async Task SwitchBreastAsync_Should_CloseCurrentSegment_OpenOpposite_AndKeepPreviousSegments()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var switchedAt = _factory.TimeProvider.GetUtcNow();
        var start = switchedAt.AddMinutes(-15);
        var eventData = new BreastFeedData(
        [
            new BreastSegment("left", start, start.AddMinutes(7)),
            new BreastSegment("right", start.AddMinutes(7), null)
        ]);
        await SeedEventAsync(babyId, userId, EventType.Breast, start, null, SerializeBreastFeedData(eventData));
        using var setupScope = _factory.Services.CreateScope();
        var setupDb = setupScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var eventId = await setupDb.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Breast && ev.EndTime == null)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.SwitchBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Equal(eventId, summary.EventId);
        Assert.True(summary.IsActive);
        Assert.Equal(7, summary.LeftMinutes);
        Assert.Equal(8, summary.RightMinutes);
        Assert.Equal("left", summary.CurrentSide);
        Assert.Equal(switchedAt, summary.CurrentSideStartedAt);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.NotNull(data);
        Assert.Equal(3, data.Segments.Count);
        Assert.Equal("left", data.Segments[0].Side);
        Assert.Equal(start.AddMinutes(7), data.Segments[0].EndedAt);
        Assert.Equal("right", data.Segments[1].Side);
        Assert.Equal(switchedAt, data.Segments[1].EndedAt);
        Assert.Equal("left", data.Segments[2].Side);
        Assert.Equal(switchedAt, data.Segments[2].StartedAt);
        Assert.Null(data.Segments[2].EndedAt);
    }

    [Fact]
    public async Task SwitchBreastAsync_Should_ReturnNotFound_ForUnknownEvent()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.SwitchBreastAsync(userId, Guid.NewGuid(), TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task SwitchBreastAsync_Should_ReturnForbidden_ForEventInAnotherHousehold()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var setupScope = _factory.Services.CreateScope();
        var setupService = setupScope.ServiceProvider.GetRequiredService<IEventService>();
        var started = await setupService.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        using var outsiderScope = _factory.Services.CreateScope();
        var outsiderService = outsiderScope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await outsiderService.SwitchBreastAsync(outsiderId, startedSummary.EventId!.Value, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task SwitchBreastAsync_Should_ReturnConflict_ForNonBreastfeedEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = _factory.TimeProvider.GetUtcNow().AddMinutes(-5);
        await SeedEventAsync(babyId, userId, EventType.Bottle, at, null, SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var eventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Bottle && ev.EndTime == null)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.SwitchBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);
    }

    [Fact]
    public async Task SwitchBreastAsync_Should_ReturnConflict_WhenSessionAlreadyFinished()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = _factory.TimeProvider.GetUtcNow().AddMinutes(-20);
        var finishedData = new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(10))]);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(10),
            SerializeBreastFeedData(finishedData));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var eventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Breast && ev.EndTime != null)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.SwitchBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);
    }

    [Fact]
    public async Task PauseBreastAsync_Should_CloseOpenSegment_LeaveEndTimeNull_AndReturnPausedSummary()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var started = await service.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        var eventId = startedSummary.EventId!.Value;

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(4));
        var pausedAt = _factory.TimeProvider.GetUtcNow();

        var result = await service.PauseBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Equal(eventId, summary.EventId);
        Assert.True(summary.IsActive);
        Assert.True(summary.IsPaused);
        Assert.Equal("left", summary.CurrentSide);
        Assert.Null(summary.CurrentSideStartedAt);
        Assert.Equal(4, summary.LeftMinutes);
        Assert.Equal(0, summary.RightMinutes);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        Assert.Null(persisted.EndTime);
        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.NotNull(data);
        _ = Assert.Single(data.Segments);
        Assert.Equal("left", data.Segments[0].Side);
        Assert.Equal(pausedAt, data.Segments[0].EndedAt);
    }

    [Fact]
    public async Task ResumeBreastAsync_Should_AppendOpenSegment_OnSameSide_AndReturnRunningSummary()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var started = await service.StartBreastAsync(userId, babyId, "right", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        var eventId = startedSummary.EventId!.Value;

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(3));
        var paused = await service.PauseBreastAsync(userId, eventId, TestContext.Current.CancellationToken);
        Assert.True(paused.TryGetValue(out _, out _));

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(10));
        var resumedAt = _factory.TimeProvider.GetUtcNow();

        var result = await service.ResumeBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.True(summary.IsActive);
        Assert.False(summary.IsPaused);
        Assert.Equal("right", summary.CurrentSide);
        Assert.Equal(resumedAt, summary.CurrentSideStartedAt);
        Assert.Equal(0, summary.LeftMinutes);
        Assert.Equal(3, summary.RightMinutes);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        Assert.Null(persisted.EndTime);
        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.NotNull(data);
        Assert.Equal(2, data.Segments.Count);
        Assert.Equal("right", data.Segments[0].Side);
        _ = Assert.NotNull(data.Segments[0].EndedAt);
        Assert.Equal("right", data.Segments[1].Side);
        Assert.Equal(resumedAt, data.Segments[1].StartedAt);
        Assert.Null(data.Segments[1].EndedAt);
    }

    [Fact]
    public async Task PauseThenResumeThenFinish_Should_ExcludePauseGap_FromTotals_AndSetFinishTimeAsEndTime()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var started = await service.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        var eventId = startedSummary.EventId!.Value;

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(4));
        var paused = await service.PauseBreastAsync(userId, eventId, TestContext.Current.CancellationToken);
        Assert.True(paused.TryGetValue(out _, out _));

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(10));
        var resumed = await service.ResumeBreastAsync(userId, eventId, TestContext.Current.CancellationToken);
        Assert.True(resumed.TryGetValue(out _, out _));

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(1));
        var finishedAt = _factory.TimeProvider.GetUtcNow();

        var finished = await service.FinishBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.True(finished.TryGetValue(out var record, out _));
        Assert.Equal(finishedAt, record.EndTime);
        var detail = Assert.IsType<BreastfeedDetailRecord>(record.Detail);
        Assert.Equal(5, detail.LeftMinutes);
        Assert.Equal(0, detail.RightMinutes);
        Assert.Equal(5, detail.DurationMinutes);
        Assert.False(detail.IsActive);
    }

    [Fact]
    public async Task FinishBreastAsync_Should_SucceedDirectlyFromPausedState_WithoutResume_AndExcludeTrailingPause()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = _factory.TimeProvider.GetUtcNow();
        var pausedData = new BreastFeedData(
        [
            new BreastSegment("left", start, start.AddMinutes(5))
        ]);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Breast, start, null, SerializeBreastFeedData(pausedData));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(10));

        var result = await service.FinishBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        // The 10 paused minutes before finishing are trimmed off the window, not kept as padding.
        Assert.Equal(start.AddMinutes(5), record.EndTime);
        var detail = Assert.IsType<BreastfeedDetailRecord>(record.Detail);
        Assert.Equal(5, detail.LeftMinutes);
        Assert.Equal(0, detail.RightMinutes);
        Assert.Equal(5, detail.DurationMinutes);
        Assert.False(detail.IsActive);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        Assert.Equal(start, persisted.StartTime);
        Assert.Equal(start.AddMinutes(5), persisted.EndTime);
        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.NotNull(data);
        _ = Assert.Single(data.Segments);
        Assert.Equal(start.AddMinutes(5), data.Segments[0].EndedAt);
    }

    [Fact]
    public async Task PauseBreastAsync_Should_ReturnConflict_WhenAlreadyPaused_AndLeaveSegmentsUnchanged()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var started = await service.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        var eventId = startedSummary.EventId!.Value;
        var firstPause = await service.PauseBreastAsync(userId, eventId, TestContext.Current.CancellationToken);
        Assert.True(firstPause.TryGetValue(out _, out _));

        using var beforeScope = _factory.Services.CreateScope();
        var beforeDb = beforeScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var beforeData = (await beforeDb.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken)).Data;

        var result = await service.PauseBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var conflict = Assert.IsType<ConflictException>(error);
        Assert.Equal("Breastfeed session is already paused.", conflict.Message);

        using var afterScope = _factory.Services.CreateScope();
        var afterDb = afterScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var afterData = (await afterDb.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken)).Data;
        Assert.Equal(beforeData, afterData);
    }

    [Fact]
    public async Task ResumeBreastAsync_Should_ReturnConflict_WhenSessionIsRunning_AndLeaveSegmentsUnchanged()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var started = await service.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        var eventId = startedSummary.EventId!.Value;

        using var beforeScope = _factory.Services.CreateScope();
        var beforeDb = beforeScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var beforeData = (await beforeDb.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken)).Data;

        var result = await service.ResumeBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var conflict = Assert.IsType<ConflictException>(error);
        Assert.Equal("Breastfeed session is not paused.", conflict.Message);

        using var afterScope = _factory.Services.CreateScope();
        var afterDb = afterScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var afterData = (await afterDb.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken)).Data;
        Assert.Equal(beforeData, afterData);
    }

    [Fact]
    public async Task ResumeBreastAsync_Should_ReturnConflict_WhenSessionHasNoSegmentToResume()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = _factory.TimeProvider.GetUtcNow().AddMinutes(-1);
        var emptyData = new BreastFeedData([]);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Breast, start, null, SerializeBreastFeedData(emptyData));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.ResumeBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var conflict = Assert.IsType<ConflictException>(error);
        Assert.Equal("Breastfeed session has no segment to resume.", conflict.Message);
    }

    [Fact]
    public async Task PauseBreastAsync_Should_ReturnDistinctConflict_ForSegmentLessActiveEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = _factory.TimeProvider.GetUtcNow().AddMinutes(-1);
        var emptyData = new BreastFeedData([]);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Breast, start, null, SerializeBreastFeedData(emptyData));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.PauseBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var conflict = Assert.IsType<ConflictException>(error);
        Assert.Equal("Breastfeed session has no segments to pause.", conflict.Message);
    }

    [Fact]
    public async Task PauseBreastAsync_Should_ProduceZeroMinuteSegment_WhenPausedImmediatelyAfterStart()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var started = await service.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        var eventId = startedSummary.EventId!.Value;

        var result = await service.PauseBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.True(summary.IsPaused);
        Assert.Equal(0, summary.LeftMinutes);
        Assert.Equal(0, summary.RightMinutes);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.NotNull(data);
        _ = Assert.Single(data.Segments);
        Assert.Equal(data.Segments[0].StartedAt, data.Segments[0].EndedAt);
    }

    [Fact]
    public async Task BreastFeedData_Should_ParseIdentically_WhenSessionHasNoPause()
    {
        // Guards AC10: a session that is started, switched and finished without ever pausing must
        // still produce exactly today's Data shape — two segments, no pause-related fields, same
        // side/timestamps as before this feature existed. Compared field-by-field (not as a raw
        // stored string) because Postgres' `jsonb` column type re-normalises key order/whitespace
        // independently of this change, so a byte-for-byte string compare against the stored column
        // would be asserting a Postgres storage detail, not this feature's behavior.
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var started = await service.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        var eventId = startedSummary.EventId!.Value;

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(5));
        var switched = await service.SwitchBreastAsync(userId, eventId, TestContext.Current.CancellationToken);
        Assert.True(switched.TryGetValue(out _, out _));

        _factory.TimeProvider.Advance(TimeSpan.FromMinutes(5));
        var finished = await service.FinishBreastAsync(userId, eventId, TestContext.Current.CancellationToken);
        Assert.True(finished.TryGetValue(out _, out _));

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);

        Assert.NotNull(data);
        Assert.Null(data.RecommendedStartSide);
        Assert.Equal(2, data.Segments.Count);
        Assert.Equal("left", data.Segments[0].Side);
        Assert.Equal(startedSummary.At, data.Segments[0].StartedAt);
        Assert.Equal(startedSummary.At.AddMinutes(5), data.Segments[0].EndedAt);
        Assert.Equal("right", data.Segments[1].Side);
        Assert.Equal(startedSummary.At.AddMinutes(5), data.Segments[1].StartedAt);
        Assert.Equal(startedSummary.At.AddMinutes(10), data.Segments[1].EndedAt);
    }

    [Fact]
    public async Task FinishBreastAsync_Should_CloseCurrentSegment_SetEndTime_AndReturnCompletedDetail()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var endedAt = _factory.TimeProvider.GetUtcNow();
        var start = endedAt.AddMinutes(-10);
        var activeData = new BreastFeedData(
        [
            new BreastSegment("left", start, start.AddMinutes(6)),
            new BreastSegment("right", start.AddMinutes(6), null)
        ]);
        await SeedEventAsync(babyId, userId, EventType.Breast, start, null, SerializeBreastFeedData(activeData));
        using var setupScope = _factory.Services.CreateScope();
        var setupDb = setupScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var eventId = await setupDb.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Breast && ev.EndTime == null)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.FinishBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(eventId, record.Id);
        _ = Assert.NotNull(record.EndTime);
        Assert.True((record.EndTime.Value - endedAt).Duration() < TimeSpan.FromMilliseconds(1));
        var detail = Assert.IsType<BreastfeedDetailRecord>(record.Detail);
        Assert.Equal(10, detail.DurationMinutes);
        Assert.Equal(6, detail.LeftMinutes);
        Assert.Equal(4, detail.RightMinutes);
        Assert.False(detail.IsActive);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        _ = Assert.NotNull(persisted.EndTime);
        Assert.True((persisted.EndTime.Value - endedAt).Duration() < TimeSpan.FromMilliseconds(1));
        var data = JsonSerializer.Deserialize<BreastFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.NotNull(data);
        var segmentEndedAt = Assert.NotNull(data.Segments[1].EndedAt);
        Assert.True((segmentEndedAt - endedAt).Duration() < TimeSpan.FromMilliseconds(1));
    }

    [Fact]
    public async Task FinishBreastAsync_Should_ReturnNotFound_ForUnknownEvent()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.FinishBreastAsync(userId, Guid.NewGuid(), TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task FinishBreastAsync_Should_ReturnForbidden_ForEventInAnotherHousehold()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var setupScope = _factory.Services.CreateScope();
        var setupService = setupScope.ServiceProvider.GetRequiredService<IEventService>();
        var started = await setupService.StartBreastAsync(userId, babyId, "left", TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var startedSummary, out _));
        using var outsiderScope = _factory.Services.CreateScope();
        var outsiderService = outsiderScope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await outsiderService.FinishBreastAsync(outsiderId, startedSummary.EventId!.Value, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task FinishBreastAsync_Should_ReturnConflict_ForNonBreastfeedEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = _factory.TimeProvider.GetUtcNow().AddMinutes(-5);
        await SeedEventAsync(babyId, userId, EventType.Bottle, at, null, SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var eventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Bottle && ev.EndTime == null)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.FinishBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);
    }

    [Fact]
    public async Task FinishBreastAsync_Should_ReturnConflict_WhenSessionAlreadyFinished()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = _factory.TimeProvider.GetUtcNow().AddMinutes(-20);
        var finishedData = new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(10))]);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(10),
            SerializeBreastFeedData(finishedData));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var eventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Breast && ev.EndTime != null)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.FinishBreastAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);
    }

    [Fact]
    public async Task GetBreastRecommendationAsync_Should_ReturnNull_WhenNoCompletedBreastfeedsExist()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetBreastRecommendationAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var recommendation, out _));
        Assert.Null(recommendation.Side);
    }

    [Fact]
    public async Task GetBreastRecommendationAsync_Should_UseLastCompletedSession_AndIgnoreActiveOne()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var completedStart = _factory.TimeProvider.GetUtcNow().AddHours(-1);
        var completedData = new BreastFeedData(
        [
            new BreastSegment("left", completedStart, completedStart.AddMinutes(12)),
            new BreastSegment("right", completedStart.AddMinutes(12), completedStart.AddMinutes(20))
        ]);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            completedStart,
            completedStart.AddMinutes(20),
            SerializeBreastFeedData(completedData));

        var activeStart = _factory.TimeProvider.GetUtcNow().AddMinutes(-5);
        var activeData = new BreastFeedData([new BreastSegment("left", activeStart, null)]);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            activeStart,
            null,
            SerializeBreastFeedData(activeData));

        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetBreastRecommendationAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var recommendation, out _));
        Assert.Equal("right", recommendation.Side);
    }

    [Fact]
    public async Task StartSleepAsync_Should_PersistOpenSleepEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var expectedStart = _factory.TimeProvider.GetUtcNow();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.StartSleepAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(EventType.Sleep, record.Type);
        Assert.Equal(expectedStart, record.StartTime);
        Assert.Null(record.EndTime);
        var detail = Assert.IsType<SleepDetailRecord>(record.Detail);
        Assert.True(detail.IsActive);
    }

    [Fact]
    public async Task StartSleepAsync_Should_ReturnConflict_WhenAlreadyActive()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var first = await service.StartSleepAsync(userId, babyId, TestContext.Current.CancellationToken);
        var second = await service.StartSleepAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(first.TryGetValue(out _, out _));
        Assert.False(second.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var activeCount = await db.Events.CountAsync(
            ev => ev.BabyId == babyId && ev.Type == EventType.Sleep && ev.EndTime == null && ev.DeletedAt == null,
            TestContext.Current.CancellationToken);
        Assert.Equal(1, activeCount);
    }

    [Fact]
    public async Task StartSleepAsync_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.StartSleepAsync(userId, Guid.NewGuid(), TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task StartSleepAsync_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.StartSleepAsync(outsiderId, babyId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task StopSleepAsync_Should_CloseActiveSleepEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var expectedEnd = _factory.TimeProvider.GetUtcNow();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var started = await service.StartSleepAsync(userId, babyId, TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var activeEvent, out _));

        var stopped = await service.StopSleepAsync(userId, activeEvent.Id, TestContext.Current.CancellationToken);

        Assert.True(stopped.TryGetValue(out var record, out _));
        Assert.Equal(activeEvent.Id, record.Id);
        Assert.Equal(expectedEnd, record.EndTime);
        var detail = Assert.IsType<SleepDetailRecord>(record.Detail);
        Assert.False(detail.IsActive);
    }

    [Fact]
    public async Task StopSleepAsync_Should_ReturnNotFound_ForUnknownEvent()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.StopSleepAsync(userId, Guid.NewGuid(), TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task StopSleepAsync_Should_ReturnNotFound_ForNonSleepEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var bottleAt = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.Bottle, bottleAt, bottleAt, SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var bottleEventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Bottle)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.StopSleepAsync(userId, bottleEventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task StopSleepAsync_Should_ReturnConflict_WhenSleepAlreadyClosed()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.Sleep, start, start.AddMinutes(30), "{}");
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var eventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Sleep)
            .Select(ev => ev.Id)
            .SingleAsync(TestContext.Current.CancellationToken);
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.StopSleepAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);
    }

    [Fact]
    public async Task StopSleepAsync_Should_ReturnForbidden_ForEventInAnotherHousehold()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var setupScope = _factory.Services.CreateScope();
        var setupService = setupScope.ServiceProvider.GetRequiredService<IEventService>();
        var started = await setupService.StartSleepAsync(userId, babyId, TestContext.Current.CancellationToken);
        Assert.True(started.TryGetValue(out var sleepEvent, out _));

        using var outsiderScope = _factory.Services.CreateScope();
        var outsiderService = outsiderScope.ServiceProvider.GetRequiredService<IEventService>();
        var result = await outsiderService.StopSleepAsync(outsiderId, sleepEvent.Id, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task DeleteEventAsync_Should_SoftDeleteEvent_AndExcludeItFromReadModels()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var now = _factory.TimeProvider.GetUtcNow();
        var changedAt = new DateTimeOffset(now.Year, now.Month, now.Day, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Diaper,
            changedAt,
            changedAt,
            SerializeDiaperData(new DiaperData(true, false)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var expectedDeletedAt = _factory.TimeProvider.GetUtcNow();

        var deleteResult = await service.DeleteEventAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.True(deleteResult.TryGetValue(out var deleted, out _));
        Assert.True(deleted);
        var dateResult = await service.GetEventsForDateAsync(
            userId,
            babyId,
            DateOnly.FromDateTime(changedAt.UtcDateTime),
            TestContext.Current.CancellationToken);
        Assert.True(dateResult.TryGetValue(out var dayEvents, out _));
        Assert.Empty(dayEvents);
        var todayResult = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);
        Assert.True(todayResult.TryGetValue(out var summary, out _));
        Assert.Null(summary.LastDiaper);
        Assert.Equal(new DiaperCounts(0, 0, 0, 0), summary.DiaperCounts);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        _ = Assert.NotNull(persisted.DeletedAt);
        Assert.True((persisted.DeletedAt.Value - expectedDeletedAt).Duration() < TimeSpan.FromMilliseconds(1));
        Assert.True((persisted.UpdatedAt - expectedDeletedAt).Duration() < TimeSpan.FromMilliseconds(1));
    }

    [Fact]
    public async Task DeleteEventAsync_Should_ReturnNotFound_ForUnknownEvent()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.DeleteEventAsync(userId, Guid.NewGuid(), TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task DeleteEventAsync_Should_ReturnForbidden_ForEventInAnotherHousehold()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Bottle,
            new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero),
            SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.DeleteEventAsync(outsiderId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task DeleteEventAsync_Should_ReturnNotFound_ForAlreadyDeletedEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Sleep,
            new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero),
            new DateTimeOffset(2026, 7, 3, 10, 30, 0, TimeSpan.Zero),
            "{}",
            deletedAt: DateTimeOffset.UtcNow);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.DeleteEventAsync(userId, eventId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task DeleteEventAsync_Should_RecomputeLastFeedToNull_WhenDeletingOnlyBottleEventToday()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var now = _factory.TimeProvider.GetUtcNow();
        var fedAt = new DateTimeOffset(now.Year, now.Month, now.Day, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Bottle,
            fedAt,
            fedAt,
            SerializeBottleFeedData(new BottleFeedData(120)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var deleted = await service.DeleteEventAsync(userId, eventId, TestContext.Current.CancellationToken);
        Assert.True(deleted.TryGetValue(out _, out _));
        var today = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(today.TryGetValue(out var summary, out _));
        Assert.Null(summary.LastFeed);
    }

    [Fact]
    public async Task EditEventAsync_Should_UpdateDiaperFields_AndRecomputeTodayCounts()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var now = _factory.TimeProvider.GetUtcNow();
        // Anchored on the Stockholm date (`GetTodayAsync`'s day scope), not the UTC one — see the
        // same reasoning on `LogWeightAsync_Should_RejectMeasuredOnInTheFuture_NamingMeasuredOn`.
        var appToday = AppTimeZone.ToAppDate(now);
        var changedAt = new DateTimeOffset(appToday.ToDateTime(new TimeOnly(9, 0)), TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Diaper,
            changedAt,
            changedAt,
            SerializeDiaperData(new DiaperData(true, false)));
        var expectedUpdatedAt = _factory.TimeProvider.GetUtcNow();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            string.Empty,
            false,
            false,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(string.Empty, updated.Notes);
        var detail = Assert.IsType<DiaperDetailRecord>(updated.Detail);
        Assert.Equal("empty", detail.DiaperType);
        Assert.Null(detail.Size);

        var today = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);
        Assert.True(today.TryGetValue(out var summary, out _));
        Assert.Equal("empty", summary.LastDiaper!.DiaperType);
        Assert.Equal(new DiaperCounts(1, 0, 0, 1), summary.DiaperCounts);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        Assert.True((persisted.UpdatedAt - expectedUpdatedAt).Duration() < TimeSpan.FromMilliseconds(1));
        Assert.Null(persisted.DeletedAt);
    }

    [Fact]
    public async Task EditEventAsync_Should_ChangeDiaperSizeAndContents()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = _factory.TimeProvider.GetUtcNow();
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Diaper,
            at,
            at,
            SerializeDiaperData(new DiaperData(true, false, DiaperSize.Large)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var smallPoop = await service.EditEventAsync(
            userId,
            eventId,
            startTime: null,
            endTime: null,
            notes: null,
            pee: false,
            poop: true,
            amountMl: null,
            measuredOn: null,
            grams: null,
            segments: null,
            diaperSize: DiaperSize.Small,
            ct: TestContext.Current.CancellationToken);

        Assert.True(smallPoop.TryGetValue(out var smallRecord, out _));
        var smallDetail = Assert.IsType<DiaperDetailRecord>(smallRecord.Detail);
        Assert.Equal("poop", smallDetail.DiaperType);
        Assert.Equal(DiaperSize.Small, smallDetail.Size);

        var largeBoth = await service.EditEventAsync(
            userId,
            eventId,
            startTime: null,
            endTime: null,
            notes: null,
            pee: true,
            poop: true,
            amountMl: null,
            measuredOn: null,
            grams: null,
            segments: null,
            diaperSize: DiaperSize.Large,
            ct: TestContext.Current.CancellationToken);

        Assert.True(largeBoth.TryGetValue(out var largeRecord, out _));
        var largeDetail = Assert.IsType<DiaperDetailRecord>(largeRecord.Detail);
        Assert.Equal("both", largeDetail.DiaperType);
        Assert.Equal(DiaperSize.Large, largeDetail.Size);
    }

    [Fact]
    public async Task EditEventAsync_Should_RequireSizeWhenChangingEmptyDiaperToNonEmptyAndClearItWhenEmpty()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = _factory.TimeProvider.GetUtcNow();
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Diaper,
            at,
            at,
            SerializeDiaperData(new DiaperData(false, false, DiaperSize.Large)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var missingSize = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            true,
            null,
            null,
            null,
            null,
            null,
            diaperSize: null,
            ct: TestContext.Current.CancellationToken);

        Assert.False(missingSize.TryGetValue(out _, out var missingSizeError));
        var validation = Assert.IsType<ValidationException>(missingSizeError);
        Assert.True(validation.Failures?.ContainsKey("size"));

        var largePee = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            true,
            null,
            null,
            null,
            null,
            null,
            diaperSize: DiaperSize.Large,
            ct: TestContext.Current.CancellationToken);
        Assert.True(largePee.TryGetValue(out _, out _));

        var emptied = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            false,
            false,
            null,
            null,
            null,
            null,
            diaperSize: null,
            ct: TestContext.Current.CancellationToken);

        Assert.True(emptied.TryGetValue(out var emptyRecord, out _));
        var detail = Assert.IsType<DiaperDetailRecord>(emptyRecord.Detail);
        Assert.Equal("empty", detail.DiaperType);
        Assert.Null(detail.Size);
    }

    [Fact]
    public async Task EditEventAsync_Should_UpdateBottleAmountAndNotes_AndReflectInToday()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var fedAt = new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Bottle,
            fedAt,
            fedAt,
            SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            "after nap",
            null,
            null,
            120,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal("after nap", updated.Notes);
        var detail = Assert.IsType<BottleDetailRecord>(updated.Detail);
        Assert.Equal(120, detail.AmountMl);

        var today = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);
        Assert.True(today.TryGetValue(out var summary, out _));
        var bottle = Assert.IsType<BottleFeedSummary>(summary.LastFeed);
        Assert.Equal(120, bottle.AmountMl);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public async Task EditEventAsync_Should_ReturnValidationError_WhenBottleAmountIsNotPositive(int amountMl)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var fedAt = new DateTimeOffset(2026, 7, 3, 10, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Bottle,
            fedAt,
            fedAt,
            SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            amountMl,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("amountMl"));

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        var data = JsonSerializer.Deserialize<BottleFeedData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.Equal(90, data!.AmountMl);
    }

    [Fact]
    public async Task EditEventAsync_Should_UpdateCompletedSleepTimes_AndDuration()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Sleep, start, start.AddMinutes(60), "{}");
        var updatedStart = start.AddMinutes(10);
        var updatedEnd = start.AddMinutes(70);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            updatedStart,
            updatedEnd,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(updatedStart, updated.StartTime);
        Assert.Equal(updatedEnd, updated.EndTime);
        var detail = Assert.IsType<SleepDetailRecord>(updated.Detail);
        Assert.Equal(60, detail.DurationMinutes);

        var today = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);
        Assert.True(today.TryGetValue(out var summary, out _));
        Assert.Equal(60, summary.LastSleep!.DurationMinutes);
    }

    [Fact]
    public async Task EditEventAsync_Should_ReturnValidationError_WhenSleepEndBeforeStart()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Sleep, start, start.AddMinutes(60), "{}");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            start.AddMinutes(30),
            start.AddMinutes(20),
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("endTime"));
    }

    [Fact]
    public async Task EditEventAsync_Should_RejectEditingEndTime_ForActiveSleepSession()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Sleep, start, null, "{}");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            start.AddMinutes(10),
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("endTime"));
    }

    [Fact]
    public async Task EditEventAsync_Should_AllowEditingStartTime_ForActiveSleepSession()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 8, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Sleep, start, null, "{}");
        var updatedStart = start.AddMinutes(-15);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            updatedStart,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(updatedStart, updated.StartTime);
        Assert.Null(updated.EndTime);
    }

    [Fact]
    public async Task EditEventAsync_Should_RejectStartTimeInTheFuture_ForSleep()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = DateTimeOffset.UtcNow.AddHours(-1);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Sleep, start, null, "{}");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            DateTimeOffset.UtcNow.AddHours(1),
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("startTime"));
    }

    [Fact]
    public async Task EditEventAsync_Should_ReturnValidationError_ForFieldIllegalForEventType()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var diaperId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Diaper,
            at,
            at,
            SerializeDiaperData(new DiaperData(true, false)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            diaperId,
            null,
            null,
            null,
            null,
            null,
            45,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("amountMl"));
    }

    [Fact]
    public async Task EditEventAsync_Should_UpdateNotes_ForBreastfeedEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var data = new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(12))]);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(12),
            SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            "sleepy feed",
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal("sleepy feed", updated.Notes);

        // Notes alone must not disturb the session: leaving segments null means the window and the
        // side split are exactly what they were.
        Assert.Equal(start, updated.StartTime);
        Assert.Equal(start.AddMinutes(12), updated.EndTime);
        var detail = Assert.IsType<BreastfeedDetailRecord>(updated.Detail);
        Assert.Equal(12, detail.LeftMinutes);
        _ = Assert.Single(detail.Segments);
    }

    [Fact]
    public async Task EditEventAsync_Should_ClearNotes_ForBreastfeedEvent_WhenGivenEmptyString()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(12),
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(12))])),
            notes: "to be cleared");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            string.Empty,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(string.Empty, updated.Notes);
    }

    [Fact]
    public async Task EditEventAsync_Should_ReplaceBreastfeedSegments_AndDeriveWindowFromThem()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(12),
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(12))])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        // The caregiver started the timer 10 minutes late and forgot the switch to the right side.
        var correctedStart = start.AddMinutes(-10);
        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [
                new BreastSegment("left", correctedStart, start.AddMinutes(12)),
                new BreastSegment("right", start.AddMinutes(12), start.AddMinutes(20))
            ],
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(correctedStart, updated.StartTime);
        Assert.Equal(start.AddMinutes(20), updated.EndTime);

        var detail = Assert.IsType<BreastfeedDetailRecord>(updated.Detail);
        Assert.Equal(22, detail.LeftMinutes);
        Assert.Equal(8, detail.RightMinutes);
        Assert.Equal(30, detail.DurationMinutes);
        Assert.Equal(2, detail.Segments.Count);
    }

    [Fact]
    public async Task EditEventAsync_Should_DropBreastfeedSegments_WhenReplacementIsShorter()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(20),
            SerializeBreastFeedData(new BreastFeedData(
            [
                new BreastSegment("left", start, start.AddMinutes(10)),
                new BreastSegment("right", start.AddMinutes(10), start.AddMinutes(20))
            ])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        // Switch fired by accident — the right-side segment never happened.
        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [new BreastSegment("left", start, start.AddMinutes(10))],
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(start.AddMinutes(10), updated.EndTime);
        var detail = Assert.IsType<BreastfeedDetailRecord>(updated.Detail);
        _ = Assert.Single(detail.Segments);
        Assert.Equal(0, detail.RightMinutes);
    }

    [Fact]
    public async Task EditEventAsync_Should_FlipBreastfeedSegmentSide_InPlace()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(12),
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(12))])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [new BreastSegment("right", start, start.AddMinutes(12))],
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        var detail = Assert.IsType<BreastfeedDetailRecord>(updated.Detail);
        Assert.Equal(0, detail.LeftMinutes);
        Assert.Equal(12, detail.RightMinutes);
        Assert.Equal("right", Assert.Single(detail.Segments).Side);
    }

    [Fact]
    public async Task EditEventAsync_Should_PreserveBreastfeedPauseGap_BetweenSegments()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(10),
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(10))])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        // A 10-minute burping pause between two feeding stretches: legal, and excluded from totals
        // because totals only ever sum segments, never the gaps between them.
        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [
                new BreastSegment("left", start, start.AddMinutes(10)),
                new BreastSegment("left", start.AddMinutes(20), start.AddMinutes(30))
            ],
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(start, updated.StartTime);
        Assert.Equal(start.AddMinutes(30), updated.EndTime);

        var detail = Assert.IsType<BreastfeedDetailRecord>(updated.Detail);
        Assert.Equal(20, detail.LeftMinutes);
        Assert.Equal(start.AddMinutes(10), detail.Segments[0].EndedAt);
        Assert.Equal(start.AddMinutes(20), detail.Segments[1].StartedAt);
    }

    /// <summary>One segment list per validation rule, each breaking only its own rule. Selected by
    /// name rather than passed as data because xUnit can't serialize a <see cref="BreastSegment"/>
    /// array into a test case (xUnit1044) — the name is what shows up in a failure, which is the
    /// more useful label anyway.</summary>
    private static BreastSegment[] InvalidSegmentList(string rule)
    {
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        return rule switch
        {
            // Delete the event instead of leaving it with no window.
            "empty" => [],
            "over-max" => [.. Enumerable.Range(0, 21).Select(i =>
                new BreastSegment("left", start.AddMinutes(i * 2), start.AddMinutes((i * 2) + 1)))],
            "bad-side" => [new BreastSegment("middle", start, start.AddMinutes(5))],
            // Editing is completed-sessions only, so an open segment can't be expressed.
            "open-segment" => [new BreastSegment("left", start, null)],
            "ends-before-start" => [new BreastSegment("left", start.AddMinutes(10), start)],
            "overlapping" =>
            [
                new BreastSegment("left", start, start.AddMinutes(10)),
                new BreastSegment("right", start.AddMinutes(5), start.AddMinutes(15))
            ],
            _ => throw new ArgumentOutOfRangeException(nameof(rule), rule, "Unknown invalid-segment rule.")
        };
    }

    [Theory]
    [InlineData("empty")]
    [InlineData("over-max")]
    [InlineData("bad-side")]
    [InlineData("open-segment")]
    [InlineData("ends-before-start")]
    [InlineData("overlapping")]
    public async Task EditEventAsync_Should_ReturnValidationError_ForInvalidSegmentList(string rule)
    {
        var segments = InvalidSegmentList(rule);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(12),
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(12))])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            segments,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("segments"));

        // A rejected edit leaves the stored session exactly as it was.
        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        Assert.Equal(start.AddMinutes(12), persisted.EndTime);
    }

    [Theory]
    // Before the baby was born (birth date is 2026-06-14).
    [InlineData("2026-06-01T10:00:00Z", "2026-06-01T10:20:00Z")]
    // Comfortably in the future — a mistyped year, which would otherwise pin the next-side
    // recommendation and misplace the session on the history chart until someone re-edited it.
    [InlineData("2062-07-03T10:00:00Z", "2062-07-03T10:20:00Z")]
    public async Task EditEventAsync_Should_RejectSegments_OutsideTheBabysLifetime(string startedAt, string endedAt)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(12),
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(12))])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [
                new BreastSegment(
                    "left",
                    DateTimeOffset.Parse(startedAt, CultureInfo.InvariantCulture),
                    DateTimeOffset.Parse(endedAt, CultureInfo.InvariantCulture))
            ],
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("segments"));
    }

    [Fact]
    public async Task EditEventAsync_Should_AcceptSegments_OnTheBirthDateAndToday()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            start.AddMinutes(12),
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", start, start.AddMinutes(12))])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        // Both ends of the accepted range in one list: the birth day itself and the current
        // Stockholm day. Inclusive bounds, matching the weight arm's measuredOn rule.
        var birthDay = new DateTimeOffset(2026, 6, 14, 10, 0, 0, TimeSpan.Zero);
        var todayInApp = AppTimeZone.ToAppDate(_factory.TimeProvider.GetUtcNow());
        var todayMidday = new DateTimeOffset(todayInApp.Year, todayInApp.Month, todayInApp.Day, 10, 0, 0, TimeSpan.Zero);

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [
                new BreastSegment("left", birthDay, birthDay.AddMinutes(10)),
                new BreastSegment("right", todayMidday, todayMidday.AddMinutes(10))
            ],
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(birthDay, updated.StartTime);
        Assert.Equal(todayMidday.AddMinutes(10), updated.EndTime);
    }

    [Fact]
    public async Task EditEventAsync_Should_RejectSegments_ForActiveBreastfeedSession()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Breast,
            start,
            null,
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", start)])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [new BreastSegment("left", start, start.AddMinutes(10))],
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("segments"));
    }

    [Fact]
    public async Task EditEventAsync_Should_RejectSegments_ForBottleFeed()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Bottle,
            at,
            at,
            """{"amountMl":120}""");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [new BreastSegment("left", at, at.AddMinutes(10))],
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("segments"));
    }

    [Theory]
    [InlineData(EventType.Diaper, """{"pee":true,"poop":false}""")]
    [InlineData(EventType.Sleep, "{}")]
    [InlineData(EventType.Weight, """{"grams":4200}""")]
    [InlineData(EventType.VitaminD, """{"drops":5}""")]
    public async Task EditEventAsync_Should_RejectSegments_ForNonFeedEventTypes(EventType type, string data)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, type, at, at.AddMinutes(10), data);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            [new BreastSegment("left", at, at.AddMinutes(10))],
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("segments"));
    }

    [Fact]
    public async Task EditEventAsync_Should_ReturnNotFound_ForUnknownEvent()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            Guid.NewGuid(),
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task EditEventAsync_Should_ReturnForbidden_ForEventInAnotherHousehold()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Diaper,
            at,
            at,
            SerializeDiaperData(new DiaperData(true, false)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            outsiderId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task EditEventAsync_Should_ReturnNotFound_ForAlreadyDeletedEvent()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Diaper,
            at,
            at,
            SerializeDiaperData(new DiaperData(true, false)),
            deletedAt: DateTimeOffset.UtcNow);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task EditEventAsync_Should_SucceedForEmptyPatch_AndOnlyBumpUpdatedAt()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var eventId = await SeedEventAndGetIdAsync(
            babyId,
            userId,
            EventType.Diaper,
            at,
            at,
            SerializeDiaperData(new DiaperData(true, false)));
        using var beforeScope = _factory.Services.CreateScope();
        var beforeDb = beforeScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var before = await beforeDb.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        var expectedUpdatedAt = _factory.TimeProvider.GetUtcNow();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.EditEventAsync(
            userId,
            eventId,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(before.StartTime, updated.StartTime);
        Assert.Equal(before.EndTime, updated.EndTime);
        Assert.Equal(before.Notes, updated.Notes);
        var detail = Assert.IsType<DiaperDetailRecord>(updated.Detail);
        Assert.Equal("pee", detail.DiaperType);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == eventId, TestContext.Current.CancellationToken);
        Assert.Equal(before.StartTime, persisted.StartTime);
        Assert.Equal(before.EndTime, persisted.EndTime);
        Assert.Equal(before.Notes, persisted.Notes);
        Assert.True((persisted.UpdatedAt - expectedUpdatedAt).Duration() < TimeSpan.FromMilliseconds(1));
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, Guid.NewGuid(), ct: TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(outsiderId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_ReturnEventsOrderedDescending_AcrossMixedTypes()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var day = new DateTimeOffset(2026, 7, 2, 0, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.Diaper, day.AddHours(8), day.AddHours(8), SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(babyId, userId, EventType.Sleep, day.AddHours(10), day.AddHours(11), "{}");
        await SeedEventAsync(babyId, userId, EventType.Bottle, day.AddHours(12), day.AddHours(12), SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        Assert.Equal(3, events.Count);
        Assert.Equal(EventType.Bottle, events[0].Type);
        Assert.Equal(EventType.Sleep, events[1].Type);
        Assert.Equal(EventType.Diaper, events[2].Type);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_ExcludeEventsOutsideStockholmDayBoundary()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (dayStart, dayEnd) = AppTimeZone.DayRange(new DateOnly(2026, 7, 2));
        await SeedEventAsync(babyId, userId, EventType.Diaper, dayStart.AddSeconds(-1), dayStart.AddSeconds(-1), SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, dayEnd, dayEnd, SerializeDiaperData(new DiaperData(true, false)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        Assert.Empty(events);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_IncludeLateEveningUtcEvent_When_ItIsAfterStockholmMidnight()
    {
        // 23:30 UTC on 2026-07-01 is 01:30 Stockholm on 2026-07-02 (CEST) — the window where the
        // UTC date and the Stockholm date disagree, and the one the old UTC-day query got wrong.
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 1, 23, 30, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.Diaper, at, at, SerializeDiaperData(new DiaperData(true, false)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var onStockholmDay = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);
        var onUtcDay = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 1), TestContext.Current.CancellationToken);

        Assert.True(onStockholmDay.TryGetValue(out var stockholmEvents, out _));
        Assert.True(onUtcDay.TryGetValue(out var utcEvents, out _));
        _ = Assert.Single(stockholmEvents);
        Assert.Empty(utcEvents);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_IncludeLateStockholmEvening_When_ItIsStillTheSameStockholmDay()
    {
        // 21:30 UTC is 23:30 Stockholm on the same date — it must not leak into the next day.
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 2, 21, 30, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.Diaper, at, at, SerializeDiaperData(new DiaperData(true, false)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var sameDay = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);
        var nextDay = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 3), TestContext.Current.CancellationToken);

        Assert.True(sameDay.TryGetValue(out var sameDayEvents, out _));
        Assert.True(nextDay.TryGetValue(out var nextDayEvents, out _));
        _ = Assert.Single(sameDayEvents);
        Assert.Empty(nextDayEvents);
    }

    [Theory]
    [InlineData(2026, 7, 2)]
    [InlineData(2026, 1, 15)]
    [InlineData(2026, 3, 29)]
    [InlineData(2026, 10, 25)]
    public async Task GetEventsForDateAsync_Should_TreatBothStockholmMidnightsAsHalfOpen(int year, int month, int day)
    {
        var date = new DateOnly(year, month, day);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (dayStart, dayEnd) = AppTimeZone.DayRange(date);
        await SeedEventAsync(babyId, userId, EventType.Diaper, dayStart, dayStart, SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, dayEnd.AddMilliseconds(-1), dayEnd.AddMilliseconds(-1), SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, dayEnd, dayEnd, SerializeDiaperData(new DiaperData(false, true)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetEventsForDateAsync(userId, babyId, date, TestContext.Current.CancellationToken);
        var nextResult = await service.GetEventsForDateAsync(userId, babyId, date.AddDays(1), TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        Assert.True(nextResult.TryGetValue(out var nextEvents, out _));
        Assert.Equal(2, events.Count);
        _ = Assert.Single(nextEvents);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_ReturnOvernightSleepOnBothDays_WithEachDaysMinutes()
    {
        var day1 = new DateOnly(2026, 7, 1);
        var day2 = day1.AddDays(1);
        var (midnight, _) = AppTimeZone.DayRange(day2);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        // 22:00 -> 06:00 Stockholm.
        var sleepId = await SeedEventAndGetIdAsync(babyId, userId, EventType.Sleep, midnight.AddHours(-2), midnight.AddHours(6), "{}");
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, midnight.AddDays(2));

        var first = await service.GetEventsForDateAsync(userId, babyId, day1, TestContext.Current.CancellationToken);
        var second = await service.GetEventsForDateAsync(userId, babyId, day2, TestContext.Current.CancellationToken);

        Assert.True(first.TryGetValue(out var firstEvents, out _));
        Assert.True(second.TryGetValue(out var secondEvents, out _));
        var onFirst = Assert.Single(firstEvents);
        var onSecond = Assert.Single(secondEvents);
        Assert.Equal(sleepId, onFirst.Id);
        Assert.Equal(sleepId, onSecond.Id);
        Assert.Equal(120, onFirst.DayMinutes);
        Assert.Equal(360, onSecond.DayMinutes);
        // The row itself still describes the whole session.
        Assert.Equal(480, Assert.IsType<SleepDetailRecord>(onSecond.Detail).DurationMinutes);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_CountOnlyTodaysMinutes_When_RunningSleepStartedYesterday()
    {
        var today = new DateOnly(2026, 7, 2);
        var (midnight, _) = AppTimeZone.DayRange(today);
        var now = midnight.AddMinutes(197);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        await SeedEventAsync(babyId, userId, EventType.Sleep, midnight.AddHours(-2), null, "{}");
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, now);

        var onToday = await service.GetEventsForDateAsync(userId, babyId, today, TestContext.Current.CancellationToken);
        var onYesterday = await service.GetEventsForDateAsync(userId, babyId, today.AddDays(-1), TestContext.Current.CancellationToken);

        Assert.True(onToday.TryGetValue(out var todayEvents, out _));
        Assert.True(onYesterday.TryGetValue(out var yesterdayEvents, out _));
        Assert.Equal(197, Assert.Single(todayEvents).DayMinutes);
        Assert.Equal(120, Assert.Single(yesterdayEvents).DayMinutes);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_ClampRunningSleepToZero_When_RequestedDayStartsAfterNow()
    {
        var tomorrow = new DateOnly(2026, 7, 2);
        var (midnight, _) = AppTimeZone.DayRange(tomorrow);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        await SeedEventAsync(babyId, userId, EventType.Sleep, midnight.AddHours(-1), null, "{}");
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, midnight.AddMinutes(-30));

        var result = await service.GetEventsForDateAsync(userId, babyId, tomorrow, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        Assert.Equal(0, Assert.Single(events).DayMinutes);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_SplitBreastfeedSegmentsAtMidnight_AndSkipThePause()
    {
        var day1 = new DateOnly(2026, 7, 1);
        var day2 = day1.AddDays(1);
        var (midnight, _) = AppTimeZone.DayRange(day2);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var data = new BreastFeedData(
        [
            new BreastSegment("left", midnight.AddMinutes(-10), midnight.AddMinutes(5)),
            new BreastSegment("right", midnight.AddMinutes(10), midnight.AddMinutes(20)),
        ]);
        await SeedEventAsync(babyId, userId, EventType.Breast, midnight.AddMinutes(-10), midnight.AddMinutes(20), SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, midnight.AddDays(1));

        var first = await service.GetEventsForDateAsync(userId, babyId, day1, TestContext.Current.CancellationToken);
        var second = await service.GetEventsForDateAsync(userId, babyId, day2, TestContext.Current.CancellationToken);

        Assert.True(first.TryGetValue(out var firstEvents, out _));
        Assert.True(second.TryGetValue(out var secondEvents, out _));
        Assert.Equal(10, Assert.Single(firstEvents).DayMinutes);
        Assert.Equal(15, Assert.Single(secondEvents).DayMinutes);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_CountNothingForPausedBreastfeed_AfterMidnight()
    {
        var day1 = new DateOnly(2026, 7, 1);
        var day2 = day1.AddDays(1);
        var (midnight, _) = AppTimeZone.DayRange(day2);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        // Active (EndTime null) but paused: the only segment is closed before midnight.
        var data = new BreastFeedData([new BreastSegment("left", midnight.AddMinutes(-30), midnight.AddMinutes(-10))]);
        await SeedEventAsync(babyId, userId, EventType.Breast, midnight.AddMinutes(-30), null, SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, midnight.AddHours(1));

        var first = await service.GetEventsForDateAsync(userId, babyId, day1, TestContext.Current.CancellationToken);
        var second = await service.GetEventsForDateAsync(userId, babyId, day2, TestContext.Current.CancellationToken);

        Assert.True(first.TryGetValue(out var firstEvents, out _));
        Assert.True(second.TryGetValue(out var secondEvents, out _));
        Assert.Equal(20, Assert.Single(firstEvents).DayMinutes);
        Assert.Equal(0, Assert.Single(secondEvents).DayMinutes);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_MatchDurationMinutes_When_BreastfeedIsInsideTheDay()
    {
        // Per-side rounding: left 10m40s -> 11, right 5m40s -> 6, so 17 — while the raw 16m20s
        // total would round to 16. dayMinutes must round the same way as durationMinutes.
        var date = new DateOnly(2026, 7, 2);
        var (dayStart, _) = AppTimeZone.DayRange(date);
        var start = dayStart.AddHours(10);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var data = new BreastFeedData(
        [
            new BreastSegment("left", start, start.AddSeconds(640)),
            new BreastSegment("right", start.AddSeconds(640), start.AddSeconds(980)),
        ]);
        await SeedEventAsync(babyId, userId, EventType.Breast, start, start.AddSeconds(980), SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, dayStart.AddDays(1));

        var result = await service.GetEventsForDateAsync(userId, babyId, date, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        var breast = Assert.Single(events);
        var detail = Assert.IsType<BreastfeedDetailRecord>(breast.Detail);
        Assert.Equal(17, detail.DurationMinutes);
        Assert.Equal(detail.DurationMinutes, breast.DayMinutes);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_OmitSessions_When_TheyStartedMoreThan24HoursBeforeTheDay_OrEndAtItsStart()
    {
        var date = new DateOnly(2026, 7, 2);
        var (dayStart, _) = AppTimeZone.DayRange(date);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var tooOld = dayStart.AddHours(-24).AddMinutes(-1);
        await SeedEventAsync(babyId, userId, EventType.Sleep, tooOld, null, "{}");
        await SeedEventAsync(babyId, userId, EventType.Sleep, tooOld, dayStart.AddHours(1), "{}");
        var openBreast = new BreastFeedData([new BreastSegment("left", tooOld, null)]);
        await SeedEventAsync(babyId, userId, EventType.Breast, tooOld, null, SerializeBreastFeedData(openBreast));
        await SeedEventAsync(babyId, userId, EventType.Sleep, dayStart.AddHours(-3), dayStart, "{}");
        var endsAtMidnight = new BreastFeedData([new BreastSegment("right", dayStart.AddMinutes(-20), dayStart)]);
        await SeedEventAsync(babyId, userId, EventType.Breast, dayStart.AddMinutes(-20), dayStart, SerializeBreastFeedData(endsAtMidnight));
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, dayStart.AddHours(2));

        var result = await service.GetEventsForDateAsync(userId, babyId, date, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        Assert.Empty(events);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_ReturnInstantsOnlyOnTheirOwnDay_WithNullDayMinutes()
    {
        var date = new DateOnly(2026, 7, 2);
        var (dayStart, _) = AppTimeZone.DayRange(date);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var atMidnight = await SeedEventAndGetIdAsync(babyId, userId, EventType.Diaper, dayStart, dayStart, SerializeDiaperData(new DiaperData(true, false)));
        var lastTick = dayStart.AddMilliseconds(-1);
        var beforeMidnight = await SeedEventAndGetIdAsync(babyId, userId, EventType.Bottle, lastTick, lastTick, SerializeBottleFeedData(new BottleFeedData(90)));
        var zeroLengthSleep = await SeedEventAndGetIdAsync(babyId, userId, EventType.Sleep, lastTick, lastTick, "{}");
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, dayStart.AddHours(2));

        var onDay = await service.GetEventsForDateAsync(userId, babyId, date, TestContext.Current.CancellationToken);
        var onPrevious = await service.GetEventsForDateAsync(userId, babyId, date.AddDays(-1), TestContext.Current.CancellationToken);

        Assert.True(onDay.TryGetValue(out var dayEvents, out _));
        Assert.True(onPrevious.TryGetValue(out var previousEvents, out _));
        var diaper = Assert.Single(dayEvents);
        Assert.Equal(atMidnight, diaper.Id);
        Assert.Null(diaper.DayMinutes);
        Assert.Equal(
            new[] { zeroLengthSleep, beforeMidnight }.Order(),
            previousEvents.Select(ev => ev.Id).Order());
        Assert.Null(previousEvents.Single(ev => ev.Id == beforeMidnight).DayMinutes);
        Assert.Equal(0, previousEvents.Single(ev => ev.Id == zeroLengthSleep).DayMinutes);
    }

    [Theory]
    [InlineData("2026-03-28T21:00:00Z", "2026-03-29T04:00:00Z", "2026-03-29", 120, 300)]
    [InlineData("2026-10-24T20:00:00Z", "2026-10-25T05:00:00Z", "2026-10-25", 120, 420)]
    public async Task GetEventsForDateAsync_Should_SplitAcrossDstMidnight(
        string startUtc,
        string endUtc,
        string dstDate,
        int previousDayMinutes,
        int dstDayMinutes)
    {
        // 22:00 -> 06:00 Stockholm into a 23-hour (spring) or 25-hour (autumn) day.
        var date = DateOnly.Parse(dstDate, CultureInfo.InvariantCulture);
        var start = DateTimeOffset.Parse(startUtc, CultureInfo.InvariantCulture);
        var end = DateTimeOffset.Parse(endUtc, CultureInfo.InvariantCulture);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        await SeedEventAsync(babyId, userId, EventType.Sleep, start, end, "{}");
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, end.AddDays(2));

        var previous = await service.GetEventsForDateAsync(userId, babyId, date.AddDays(-1), TestContext.Current.CancellationToken);
        var onDst = await service.GetEventsForDateAsync(userId, babyId, date, TestContext.Current.CancellationToken);

        Assert.True(previous.TryGetValue(out var previousEvents, out _));
        Assert.True(onDst.TryGetValue(out var dstEvents, out _));
        Assert.Equal(previousDayMinutes, Assert.Single(previousEvents).DayMinutes);
        Assert.Equal(dstDayMinutes, Assert.Single(dstEvents).DayMinutes);
    }

    [Fact]
    public async Task GetTodayAsync_Should_CountTheSameDiapers_AsTheTimeline_When_ClockIsPastStockholmMidnight()
    {
        // 22:30 UTC on 2026-07-01 is already 2026-07-02 in Stockholm but still 2026-07-01 in UTC:
        // the hours in which a UTC-day tally and a Stockholm-day timeline disagree.
        var now = new DateTimeOffset(2026, 7, 1, 22, 30, 0, TimeSpan.Zero);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        await SeedEventAsync(babyId, userId, EventType.Diaper, now.AddMinutes(-10), now.AddMinutes(-10), SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, now.AddMinutes(-5), now.AddMinutes(-5), SerializeDiaperData(new DiaperData(false, true)));
        // Earlier on the *UTC* day but on the previous Stockholm day — counted by neither.
        await SeedEventAsync(babyId, userId, EventType.Diaper, now.AddHours(-6), now.AddHours(-6), SerializeDiaperData(new DiaperData(true, true)));
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, now);

        var today = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);
        var timeline = await service.GetEventsForDateAsync(
            userId,
            babyId,
            AppTimeZone.ToAppDate(now),
            TestContext.Current.CancellationToken);

        Assert.True(today.TryGetValue(out var summary, out _));
        Assert.True(timeline.TryGetValue(out var events, out _));
        Assert.Equal(2, summary.DiaperCounts.Total);
        Assert.Equal(summary.DiaperCounts.Total, events.Count(ev => ev.Type == EventType.Diaper));
    }

    [Fact]
    public async Task GetTodayAsync_Should_CountTheRequestedDate_When_ItDisagreesWithTheServerClock()
    {
        // The client asks `/events` for a date resolved from *its* clock; if that clock is off, a
        // server-resolved tally would describe a different day than the rows beneath it. Passing
        // the date makes the two agree by construction.
        var serverNow = new DateTimeOffset(2026, 7, 2, 12, 0, 0, TimeSpan.Zero);
        var clientDate = new DateOnly(2026, 7, 1);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var onClientDate = new DateTimeOffset(2026, 7, 1, 9, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.Diaper, onClientDate, onClientDate, SerializeDiaperData(new DiaperData(true, false)));
        var onServerDate = new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.Diaper, onServerDate, onServerDate, SerializeDiaperData(new DiaperData(false, true)));
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, serverNow);

        var requested = await service.GetTodayAsync(userId, babyId, clientDate, TestContext.Current.CancellationToken);
        var timeline = await service.GetEventsForDateAsync(userId, babyId, clientDate, TestContext.Current.CancellationToken);

        Assert.True(requested.TryGetValue(out var summary, out _));
        Assert.True(timeline.TryGetValue(out var events, out _));
        Assert.Equal(new DiaperCounts(1, 1, 0, 0), summary.DiaperCounts);
        Assert.Equal(summary.DiaperCounts.Total, events.Count(ev => ev.Type == EventType.Diaper));
    }

    [Fact]
    public async Task GetTodayAsync_Should_FallBackToTheServerStockholmToday_When_NoDateIsRequested()
    {
        var serverNow = new DateTimeOffset(2026, 7, 1, 22, 30, 0, TimeSpan.Zero);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        // 00:30 Stockholm on 2026-07-02 — the server's Stockholm today at that instant.
        await SeedEventAsync(babyId, userId, EventType.Diaper, serverNow, serverNow, SerializeDiaperData(new DiaperData(true, false)));
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, serverNow);

        var result = await service.GetTodayAsync(userId, babyId, null, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Equal(new DiaperCounts(1, 1, 0, 0), summary.DiaperCounts);
    }

    [Fact]
    public async Task LogWeightAsync_Should_AcceptTheNewStockholmDate_When_ClockIsPastStockholmMidnightButBeforeUtcMidnight()
    {
        var now = new DateTimeOffset(2026, 7, 1, 22, 30, 0, TimeSpan.Zero);
        var stockholmToday = AppTimeZone.ToAppDate(now);
        Assert.Equal(new DateOnly(2026, 7, 2), stockholmToday);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, now);

        var accepted = await service.LogWeightAsync(userId, babyId, stockholmToday, 4200, null, TestContext.Current.CancellationToken);
        var rejected = await service.LogWeightAsync(userId, babyId, stockholmToday.AddDays(1), 4200, null, TestContext.Current.CancellationToken);

        Assert.True(accepted.TryGetValue(out var record, out _));
        Assert.Equal(stockholmToday, record.MeasuredOn);
        Assert.False(rejected.TryGetValue(out _, out var error));
        _ = Assert.IsType<ValidationException>(error);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_ExcludeSoftDeletedEvents()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Diaper,
            at,
            at,
            SerializeDiaperData(new DiaperData(true, false)),
            deletedAt: DateTimeOffset.UtcNow);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        Assert.Empty(events);
    }

    [Fact]
    public async Task LogWeightAsync_Should_PersistEvent_WithUtcMidnightStartTime_NullEndTime_AndCreatedByUserId()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var measuredOn = new DateOnly(2026, 7, 1);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogWeightAsync(userId, babyId, measuredOn, 4200, "checkup", TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(measuredOn, record.MeasuredOn);
        Assert.Equal(4200, record.Grams);
        Assert.Equal("checkup", record.Notes);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == record.Id, TestContext.Current.CancellationToken);
        Assert.Equal(EventType.Weight, persisted.Type);
        Assert.Equal(new DateTimeOffset(2026, 7, 1, 0, 0, 0, TimeSpan.Zero), persisted.StartTime);
        Assert.Null(persisted.EndTime);
        Assert.Equal(userId, persisted.CreatedByUserId);
        var data = JsonSerializer.Deserialize<WeightData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.Equal(4200, data!.Grams);
    }

    [Theory]
    [InlineData(200)]
    [InlineData(30000)]
    public async Task LogWeightAsync_Should_AcceptGramsAtBoundaries(int grams)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 7, 1), grams, null, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(grams, record.Grams);
    }

    [Theory]
    [InlineData(199)]
    [InlineData(30001)]
    public async Task LogWeightAsync_Should_RejectGramsOutsideBoundaries_NamingGrams(int grams)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 7, 1), grams, null, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("grams"));
    }

    [Fact]
    public async Task LogWeightAsync_Should_AcceptMeasuredOn_AtBirthDate_AndToday()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var today = DateOnly.FromDateTime(_factory.TimeProvider.GetUtcNow().UtcDateTime);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var birthDateResult = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 6, 14), 3500, null, TestContext.Current.CancellationToken);
        var todayResult = await service.LogWeightAsync(userId, babyId, today, 4000, null, TestContext.Current.CancellationToken);

        Assert.True(birthDateResult.TryGetValue(out _, out _));
        Assert.True(todayResult.TryGetValue(out _, out _));
    }

    [Fact]
    public async Task LogWeightAsync_Should_RejectMeasuredOnInTheFuture_NamingMeasuredOn()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        // Anchored on the Stockholm date, not the UTC one: the shared FakeTimeProvider only ever
        // advances, so once other tests push it past ~22:00 UTC the two dates disagree, and a
        // UTC-anchored "tomorrow" can land on what the service still considers Stockholm "today".
        var tomorrow = AppTimeZone.ToAppDate(_factory.TimeProvider.GetUtcNow()).AddDays(1);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogWeightAsync(userId, babyId, tomorrow, 3500, null, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("measuredOn"));
    }

    [Fact]
    public async Task LogWeightAsync_Should_RejectMeasuredOnBeforeBirthDate_NamingMeasuredOn()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 6, 13), 3500, null, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("measuredOn"));
    }

    [Fact]
    public async Task LogWeightAsync_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogWeightAsync(userId, Guid.NewGuid(), new DateOnly(2026, 7, 1), 3500, null, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task LogWeightAsync_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogWeightAsync(outsiderId, babyId, new DateOnly(2026, 7, 1), 3500, null, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Fact]
    public async Task GetWeightsAsync_Should_ReturnOldestFirst_BreakingSameDateTiesByCreatedAtThenId()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var baseCreatedAt = _factory.TimeProvider.GetUtcNow();
        var laterId = await SeedWeightEventAsync(babyId, userId, new DateOnly(2026, 7, 10), 3800, baseCreatedAt);
        var earlierId = await SeedWeightEventAsync(babyId, userId, new DateOnly(2026, 7, 1), 3500, baseCreatedAt.AddMinutes(-5));
        // Same StartTime and same CreatedAt as "tieB" — only their Id differs (fixed, known-ordered
        // Guids) so the third tie-break level is exercised deterministically.
        var sameDateSameCreatedAt = new DateOnly(2026, 7, 5);
        var tieCreatedAt = baseCreatedAt.AddMinutes(-2);
        var tieLowId = await SeedWeightEventAsync(
            babyId, userId, sameDateSameCreatedAt, 3600, tieCreatedAt, id: new Guid("00000000-0000-0000-0000-000000000001"));
        var tieHighId = await SeedWeightEventAsync(
            babyId, userId, sameDateSameCreatedAt, 3650, tieCreatedAt, id: new Guid("00000000-0000-0000-0000-000000000002"));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetWeightsAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var weights, out _));
        Assert.Equal([earlierId, tieLowId, tieHighId, laterId], weights.Select(w => w.Id));
    }

    [Fact]
    public async Task GetWeightsAsync_Should_ExcludeSoftDeletedWeights_AndOtherBabysWeights()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (_, otherBabyId) = await CreateUserWithBabyAsync();
        var visibleId = await SeedWeightEventAsync(babyId, userId, new DateOnly(2026, 7, 1), 3500, _factory.TimeProvider.GetUtcNow());
        _ = await SeedWeightEventAsync(
            babyId, userId, new DateOnly(2026, 7, 2), 3600, _factory.TimeProvider.GetUtcNow(), deletedAt: DateTimeOffset.UtcNow);
        _ = await SeedWeightEventAsync(otherBabyId, userId, new DateOnly(2026, 7, 1), 3700, _factory.TimeProvider.GetUtcNow());
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetWeightsAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var weights, out _));
        var single = Assert.Single(weights);
        Assert.Equal(visibleId, single.Id);
    }

    [Fact]
    public async Task EditEventAsync_Should_MoveWeightStartTime_WhenMeasuredOnChanges()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var logged = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 7, 1), 3500, null, TestContext.Current.CancellationToken);
        Assert.True(logged.TryGetValue(out var record, out _));

        var result = await service.EditEventAsync(
            userId, record.Id, null, null, null, null, null, null, new DateOnly(2026, 7, 5), null, null, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        Assert.Equal(new DateTimeOffset(2026, 7, 5, 0, 0, 0, TimeSpan.Zero), updated.StartTime);
        var detail = Assert.IsType<WeightDetailRecord>(updated.Detail);
        Assert.Equal(3500, detail.Grams);
    }

    [Fact]
    public async Task EditEventAsync_Should_RewriteWeightData_WhenGramsChanges()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var logged = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 7, 1), 3500, null, TestContext.Current.CancellationToken);
        Assert.True(logged.TryGetValue(out var record, out _));

        var result = await service.EditEventAsync(
            userId, record.Id, null, null, null, null, null, null, null, 3600, null, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var updated, out _));
        var detail = Assert.IsType<WeightDetailRecord>(updated.Detail);
        Assert.Equal(3600, detail.Grams);

        using var verifyScope = _factory.Services.CreateScope();
        var db = verifyScope.ServiceProvider.GetRequiredService<AppDbContext>();
        var persisted = await db.Events.SingleAsync(ev => ev.Id == record.Id, TestContext.Current.CancellationToken);
        var data = JsonSerializer.Deserialize<WeightData>(persisted.Data, JsonSerializerOptions.Web);
        Assert.Equal(3600, data!.Grams);
    }

    [Theory]
    [InlineData(199)]
    [InlineData(30001)]
    public async Task EditEventAsync_Should_ValidateGramsBoundary_ForWeightEdit(int grams)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var logged = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 7, 1), 3500, null, TestContext.Current.CancellationToken);
        Assert.True(logged.TryGetValue(out var record, out _));

        var result = await service.EditEventAsync(
            userId, record.Id, null, null, null, null, null, null, null, grams, null, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("grams"));
    }

    [Fact]
    public async Task EditEventAsync_Should_ValidateMeasuredOnBoundary_ForWeightEdit()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var logged = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 7, 1), 3500, null, TestContext.Current.CancellationToken);
        Assert.True(logged.TryGetValue(out var record, out _));

        var result = await service.EditEventAsync(
            userId, record.Id, null, null, null, null, null, null, new DateOnly(2026, 6, 1), null, null, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey("measuredOn"));
    }

    [Theory]
    [InlineData("startTime")]
    [InlineData("endTime")]
    [InlineData("pee")]
    [InlineData("poop")]
    [InlineData("amountMl")]
    public async Task EditEventAsync_Should_RejectIllegalFields_ForWeight(string field)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var logged = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 7, 1), 3500, null, TestContext.Current.CancellationToken);
        Assert.True(logged.TryGetValue(out var record, out _));
        var now = _factory.TimeProvider.GetUtcNow();

        var result = await service.EditEventAsync(
            userId,
            record.Id,
            field == "startTime" ? now : null,
            field == "endTime" ? now : null,
            null,
            field == "pee" ? true : null,
            field == "poop" ? true : null,
            field == "amountMl" ? 90 : null,
            null,
            null,
            null,
            TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        var validation = Assert.IsType<ValidationException>(error);
        Assert.NotNull(validation.Failures);
        Assert.True(validation.Failures.ContainsKey(field));
    }

    [Theory]
    [InlineData(EventType.Sleep)]
    [InlineData(EventType.Bottle)]
    [InlineData(EventType.Breast)]
    [InlineData(EventType.Diaper)]
    public async Task EditEventAsync_Should_RejectMeasuredOnAndGrams_ForNonWeightKinds(EventType eventType)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 3, 12, 0, 0, TimeSpan.Zero);
        var data = eventType switch
        {
            EventType.Sleep => "{}",
            EventType.Bottle => SerializeBottleFeedData(new BottleFeedData(90)),
            EventType.Breast => SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", at, at)])),
            _ => SerializeDiaperData(new DiaperData(true, false))
        };
        var eventId = await SeedEventAndGetIdAsync(babyId, userId, eventType, at, at, data);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var measuredOnResult = await service.EditEventAsync(
            userId, eventId, null, null, null, null, null, null, new DateOnly(2026, 7, 1), null, null, TestContext.Current.CancellationToken);
        var gramsResult = await service.EditEventAsync(
            userId, eventId, null, null, null, null, null, null, null, 3500, null, TestContext.Current.CancellationToken);

        Assert.False(measuredOnResult.TryGetValue(out _, out var measuredOnError));
        Assert.True(Assert.IsType<ValidationException>(measuredOnError).Failures!.ContainsKey("measuredOn"));
        Assert.False(gramsResult.TryGetValue(out _, out var gramsError));
        Assert.True(Assert.IsType<ValidationException>(gramsError).Failures!.ContainsKey("grams"));
    }

    [Fact]
    public async Task ExistingWeights_Should_BeLeftAlone_WhenBirthDateEditedLater_ButNewWritesValidateAgainstIt()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var householdService = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        // Logged while the birth date is still 2026-06-14.
        var loggedBeforeMove = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 6, 20), 3200, null, TestContext.Current.CancellationToken);
        Assert.True(loggedBeforeMove.TryGetValue(out var oldRecord, out _));

        var updateBaby = await householdService.UpdateBabyAsync(
            userId, babyId, "Elsa", new DateOnly(2026, 7, 1), dueDate: null, AvatarColor.Sage, TestContext.Current.CancellationToken);
        Assert.True(updateBaby.TryGetValue(out _, out _));

        // The existing weight (dated before the new birth date) must still be readable, unchanged.
        var weights = await service.GetWeightsAsync(userId, babyId, TestContext.Current.CancellationToken);
        Assert.True(weights.TryGetValue(out var weightList, out _));
        Assert.Contains(weightList, w => w.Id == oldRecord.Id && w.MeasuredOn == new DateOnly(2026, 6, 20));

        // A brand-new write at that same old date is now rejected against the new birth date.
        var newWrite = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 6, 20), 3300, null, TestContext.Current.CancellationToken);
        Assert.False(newWrite.TryGetValue(out _, out var newWriteError));
        Assert.True(Assert.IsType<ValidationException>(newWriteError).Failures!.ContainsKey("measuredOn"));
    }

    [Fact]
    public async Task EditEventAsync_Should_AllowGramsOnlyEdit_ButRejectMeasuredOnEdit_ForWeightDatedBeforeAMovedBirthDate()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var householdService = scope.ServiceProvider.GetRequiredService<IHouseholdService>();

        // Logged while the birth date is still 2026-06-14.
        var logged = await service.LogWeightAsync(userId, babyId, new DateOnly(2026, 6, 20), 3200, null, TestContext.Current.CancellationToken);
        Assert.True(logged.TryGetValue(out var record, out _));

        // Birth date moves later than the weight's own date.
        var updateBaby = await householdService.UpdateBabyAsync(
            userId, babyId, "Elsa", new DateOnly(2026, 7, 1), dueDate: null, AvatarColor.Sage, TestContext.Current.CancellationToken);
        Assert.True(updateBaby.TryGetValue(out _, out _));

        // A grams-only edit of the pre-existing (now pre-birth-date) weight still succeeds.
        var gramsEdit = await service.EditEventAsync(
            userId, record.Id, null, null, null, null, null, null, null, 3250, null, TestContext.Current.CancellationToken);
        Assert.True(gramsEdit.TryGetValue(out var updated, out _));
        var detail = Assert.IsType<WeightDetailRecord>(updated.Detail);
        Assert.Equal(3250, detail.Grams);

        // Explicitly editing measuredOn to a value before the new birth date is still rejected.
        var measuredOnEdit = await service.EditEventAsync(
            userId, record.Id, null, null, null, null, null, null, new DateOnly(2026, 6, 15), null, null, TestContext.Current.CancellationToken);
        Assert.False(measuredOnEdit.TryGetValue(out _, out var measuredOnError));
        Assert.True(Assert.IsType<ValidationException>(measuredOnError).Failures!.ContainsKey("measuredOn"));
    }

    [Fact]
    public async Task LogVitaminDAsync_Should_PersistEvent_WithFiveDrops_ServerTime_AndLoggerName()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var userService = scope.ServiceProvider.GetRequiredService<IUserService>();
        var updateProfile = await userService.UpdateProfileAsync(userId, "Alice", "en", TestContext.Current.CancellationToken);
        Assert.True(updateProfile.TryGetValue(out _, out _));
        var expectedTimestamp = _factory.TimeProvider.GetUtcNow();

        var result = await service.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var record, out _));
        Assert.Equal(EventType.VitaminD, record.Type);
        Assert.Equal(expectedTimestamp, record.StartTime);
        Assert.Equal(expectedTimestamp, record.EndTime);
        var detail = Assert.IsType<VitaminDDetailRecord>(record.Detail);
        Assert.Equal(VitaminDData.DailyDrops, detail.Drops);
        Assert.Equal("Alice", record.LoggedByName);

        var today = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);
        Assert.True(today.TryGetValue(out var summary, out _));
        Assert.NotNull(summary.VitaminD);
        Assert.Equal(record.Id, summary.VitaminD.EventId);
        // Round-tripped through Postgres (which truncates to microseconds), so compared with a
        // tolerance well below the values this test needs to tell apart — see EfEventService's
        // testing conventions on comparing a round-tripped DateTimeOffset.
        Assert.Equal(expectedTimestamp, summary.VitaminD.At, TimeSpan.FromMilliseconds(1));
        Assert.Equal("Alice", summary.VitaminD.LoggedByName);
    }

    [Fact]
    public async Task LogVitaminDAsync_Should_ReturnConflict_ForSecondDoseTheSameStockholmDay()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var first = await service.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);
        Assert.True(first.TryGetValue(out _, out _));

        var second = await service.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.False(second.TryGetValue(out _, out var error));
        _ = Assert.IsType<ConflictException>(error);

        var count = await CountVitaminDEventsAsync(babyId, includeDeleted: false);
        Assert.Equal(1, count);
    }

    [Fact]
    public async Task LogVitaminDAsync_Should_NotConflict_ForAnotherBaby()
    {
        var (userId, firstBabyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var householdService = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var secondBaby = await householdService.AddBabyAsync(userId, "Otto", new DateOnly(2026, 6, 14), dueDate: null, AvatarColor.Sage, TestContext.Current.CancellationToken);
        Assert.True(secondBaby.TryGetValue(out var secondBabyRecord, out _));
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var first = await service.LogVitaminDAsync(userId, firstBabyId, TestContext.Current.CancellationToken);
        var second = await service.LogVitaminDAsync(userId, secondBabyRecord.Id, TestContext.Current.CancellationToken);

        Assert.True(first.TryGetValue(out _, out _));
        Assert.True(second.TryGetValue(out _, out _));
    }

    [Fact]
    public async Task LogVitaminDAsync_Should_NotConflict_WhenExistingDoseIsSoftDeleted()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var first = await service.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);
        Assert.True(first.TryGetValue(out var firstRecord, out _));
        var deleted = await service.DeleteEventAsync(userId, firstRecord.Id, TestContext.Current.CancellationToken);
        Assert.True(deleted.TryGetValue(out _, out _));

        var second = await service.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(second.TryGetValue(out _, out _));
        var count = await CountVitaminDEventsAsync(babyId, includeDeleted: false);
        Assert.Equal(1, count);
    }

    [Fact]
    public async Task DeleteEventAsync_Should_ClearVitaminDSummary_AndPermitRelog()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();
        var logged = await service.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);
        Assert.True(logged.TryGetValue(out var record, out _));

        var deleted = await service.DeleteEventAsync(userId, record.Id, TestContext.Current.CancellationToken);
        Assert.True(deleted.TryGetValue(out _, out _));

        var today = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);
        Assert.True(today.TryGetValue(out var summary, out _));
        Assert.Null(summary.VitaminD);

        var relogged = await service.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);
        Assert.True(relogged.TryGetValue(out _, out _));
    }

    [Fact]
    public async Task LogVitaminDAsync_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogVitaminDAsync(userId, Guid.NewGuid(), TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task LogVitaminDAsync_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.LogVitaminDAsync(outsiderId, babyId, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    [Theory]
    [InlineData(2026, 7, 2)]
    [InlineData(2026, 1, 15)]
    [InlineData(2026, 3, 29)]
    [InlineData(2026, 10, 25)]
    public async Task LogVitaminDAsync_Should_TreatBothStockholmMidnightsAsHalfOpen_ForTheConflictCheck(int year, int month, int day)
    {
        var date = new DateOnly(year, month, day);
        var (dayStart, dayEnd) = AppTimeZone.DayRange(date);
        var (userId, babyId) = await CreateUserWithBabyAsync();

        using (var startScope = _factory.Services.CreateScope())
        {
            var startService = CreateServiceWithClock(startScope, dayStart);
            var atStart = await startService.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);
            Assert.True(atStart.TryGetValue(out _, out _));
        }

        using (var lastMomentScope = _factory.Services.CreateScope())
        {
            var lastMomentService = CreateServiceWithClock(lastMomentScope, dayEnd.AddMilliseconds(-1));
            var stillSameDay = await lastMomentService.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);
            Assert.False(stillSameDay.TryGetValue(out _, out var conflictError));
            _ = Assert.IsType<ConflictException>(conflictError);
        }

        using (var nextDayScope = _factory.Services.CreateScope())
        {
            var nextDayService = CreateServiceWithClock(nextDayScope, dayEnd);
            var nextDay = await nextDayService.LogVitaminDAsync(userId, babyId, TestContext.Current.CancellationToken);
            Assert.True(nextDay.TryGetValue(out _, out _));
        }
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReturnVitaminDSummary_ForTheRequestedDate_OverridingTheServerClock()
    {
        var serverNow = new DateTimeOffset(2026, 7, 2, 12, 0, 0, TimeSpan.Zero);
        var clientDate = new DateOnly(2026, 7, 1);
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var onClientDate = new DateTimeOffset(2026, 7, 1, 9, 0, 0, TimeSpan.Zero);
        var vitaminDEventId = await SeedEventAndGetIdAsync(babyId, userId, EventType.VitaminD, onClientDate, onClientDate, SerializeVitaminDData(new VitaminDData(5)));
        using var scope = _factory.Services.CreateScope();
        var service = CreateServiceWithClock(scope, serverNow);

        var result = await service.GetTodayAsync(userId, babyId, clientDate, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.NotNull(summary.VitaminD);
        Assert.Equal(vitaminDEventId, summary.VitaminD.EventId);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ReturnNullVitaminD_WhenNoDoseExistsForTheRequestedDate()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var otherDay = new DateTimeOffset(2026, 7, 1, 9, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.VitaminD, otherDay, otherDay, SerializeVitaminDData(new VitaminDData(5)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Null(summary.VitaminD);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_FallBackToZeroDrops_ForMalformedVitaminDData()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = new DateTimeOffset(2026, 7, 2, 9, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.VitaminD, at, at, """{"drops":"oops"}""");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        var only = Assert.Single(events);
        var detail = Assert.IsType<VitaminDDetailRecord>(only.Detail);
        Assert.Equal(0, detail.Drops);
    }

    [Theory]
    [InlineData(7)]
    [InlineData(30)]
    [InlineData(90)]
    public async Task GetSleepHistoryAsync_Should_ReturnExactlyNZeroFilledRows_EndingAtEndDate(int days)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var endDate = new DateOnly(2026, 7, 10);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(userId, babyId, endDate, days, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var history, out _));
        Assert.Equal(days, history.Count);
        Assert.Equal(endDate.AddDays(-(days - 1)), history[0].Date);
        Assert.Equal(endDate, history[^1].Date);
        Assert.Equal(
            [.. Enumerable.Range(0, days).Select(offset => history[0].Date.AddDays(offset))],
            [.. history.Select(day => day.Date)]);
        Assert.All(history, day => Assert.Equal(0, day.TotalMinutes));
    }

    [Fact]
    public async Task GetSleepHistoryAsync_Should_CountBoundaryDays_AndIgnoreSleepsOutsideTheRange()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();

        // days=7, endDate=2026-07-10 -> 2026-07-04..2026-07-10. One sleep on each boundary day, one
        // just outside each end.
        await SeedSleepOnDayAsync(babyId, userId, new DateOnly(2026, 7, 3), hour: 13, minutes: 30);
        await SeedSleepOnDayAsync(babyId, userId, new DateOnly(2026, 7, 4), hour: 13, minutes: 45);
        await SeedSleepOnDayAsync(babyId, userId, new DateOnly(2026, 7, 10), hour: 13, minutes: 90);
        await SeedSleepOnDayAsync(babyId, userId, new DateOnly(2026, 7, 11), hour: 13, minutes: 30);
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(userId, babyId, new DateOnly(2026, 7, 10), 7, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var history, out _));
        Assert.Equal([45, 0, 0, 0, 0, 0, 90], [.. history.Select(day => day.TotalMinutes)]);
    }

    [Fact]
    public async Task GetSleepHistoryAsync_Should_SplitOvernightSleep_AtStockholmMidnight()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();

        // 22:00 on 2026-07-05 -> 06:00 on 2026-07-06, Stockholm wall clock: 2 h before midnight,
        // 6 h after.
        var (midnight, _) = AppTimeZone.DayRange(new DateOnly(2026, 7, 6));
        await SeedEventAsync(babyId, userId, EventType.Sleep, midnight.AddHours(-2), midnight.AddHours(6), "{}");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(userId, babyId, new DateOnly(2026, 7, 6), 7, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var history, out _));
        Assert.Equal(120, history.Single(day => day.Date == new DateOnly(2026, 7, 5)).TotalMinutes);
        Assert.Equal(360, history.Single(day => day.Date == new DateOnly(2026, 7, 6)).TotalMinutes);
        Assert.Equal(480, history.Sum(day => day.TotalMinutes));
    }

    [Fact]
    public async Task GetSleepHistoryAsync_Should_SplitAcrossThreeDays_When_SleepSpansTwoMidnights()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();

        // 23:00 on 07-05 -> 01:00 on 07-07: 1 h, the whole of 07-06, then 1 h.
        var (firstMidnight, secondMidnight) = AppTimeZone.DayRange(new DateOnly(2026, 7, 6));
        await SeedEventAsync(babyId, userId, EventType.Sleep, firstMidnight.AddHours(-1), secondMidnight.AddHours(1), "{}");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(userId, babyId, new DateOnly(2026, 7, 7), 7, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var history, out _));
        Assert.Equal(60, history.Single(day => day.Date == new DateOnly(2026, 7, 5)).TotalMinutes);
        Assert.Equal(1440, history.Single(day => day.Date == new DateOnly(2026, 7, 6)).TotalMinutes);
        Assert.Equal(60, history.Single(day => day.Date == new DateOnly(2026, 7, 7)).TotalMinutes);
    }

    [Theory]
    [InlineData("2026-03-29", 300, 1380)]
    [InlineData("2026-10-25", 420, 1500)]
    public async Task GetSleepHistoryAsync_Should_SplitByStockholmDayLength_On_DstTransitionDays(
        string dstDate,
        int expectedMinutesUntilSixAm,
        int expectedWholeDayMinutes)
    {
        var date = DateOnly.Parse(dstDate, CultureInfo.InvariantCulture);
        var (midnight, nextMidnight) = AppTimeZone.DayRange(date);
        var sixAm = new DateTimeOffset(TimeZoneInfo.ConvertTimeToUtc(date.ToDateTime(new TimeOnly(6, 0)), AppTimeZone.Zone));

        // Baby A: 22:00 the evening before -> 06:00 wall clock on the transition day, which is 5 h
        // (spring forward) or 7 h (fall back) of real time after midnight.
        var (userA, babyA) = await CreateUserWithBabyAsync();
        await SeedEventAsync(babyA, userA, EventType.Sleep, midnight.AddHours(-2), sixAm, "{}");

        // Baby B: asleep across the whole transition day — a 23 h or 25 h day, never a fixed 24 h.
        var (userB, babyB) = await CreateUserWithBabyAsync();
        await SeedEventAsync(babyB, userB, EventType.Sleep, midnight.AddHours(-1), nextMidnight.AddHours(1), "{}");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var resultA = await service.GetSleepHistoryAsync(userA, babyA, date, 7, TestContext.Current.CancellationToken);
        var resultB = await service.GetSleepHistoryAsync(userB, babyB, date.AddDays(1), 7, TestContext.Current.CancellationToken);

        Assert.True(resultA.TryGetValue(out var historyA, out _));
        Assert.Equal(120, historyA.Single(day => day.Date == date.AddDays(-1)).TotalMinutes);
        Assert.Equal(expectedMinutesUntilSixAm, historyA.Single(day => day.Date == date).TotalMinutes);
        Assert.True(resultB.TryGetValue(out var historyB, out _));
        Assert.Equal(expectedWholeDayMinutes, historyB.Single(day => day.Date == date).TotalMinutes);
    }

    [Fact]
    public async Task GetSleepHistoryAsync_Should_CountTheInWindowPart_When_SleepStartedTheDayBeforeTheWindow()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();

        // Window starts 2026-06-30; the sleep runs 21:00 on 06-29 -> 04:00 on 06-30.
        var (midnight, _) = AppTimeZone.DayRange(new DateOnly(2026, 6, 30));
        await SeedEventAsync(babyId, userId, EventType.Sleep, midnight.AddHours(-3), midnight.AddHours(4), "{}");

        // Started more than the 24 h lookback before the window — accepted as not counted.
        await SeedEventAsync(babyId, userId, EventType.Sleep, midnight.AddHours(-26), midnight.AddMinutes(30), "{}");
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(userId, babyId, new DateOnly(2026, 7, 6), 7, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var history, out _));
        Assert.Equal(new DateOnly(2026, 6, 30), history[0].Date);
        Assert.Equal(240, history[0].TotalMinutes);
        Assert.Equal(240, history.Sum(day => day.TotalMinutes));
    }

    [Fact]
    public async Task GetSleepHistoryAsync_Should_SumSleepsOnTheSameDay_AndRoundOncePerDay()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var date = new DateOnly(2026, 7, 5);
        var (dayStart, _) = AppTimeZone.DayRange(date);

        // Three 20 min 24 s naps: 61.2 raw minutes -> 61. Rounding each nap first would give 60.
        foreach (var hour in new[] { 9, 13, 16 })
        {
            var start = dayStart.AddHours(hour);
            await SeedEventAsync(babyId, userId, EventType.Sleep, start, start.AddSeconds((20 * 60) + 24), "{}");
        }

        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(userId, babyId, date, 7, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var history, out _));
        Assert.Equal(61, history.Single(day => day.Date == date).TotalMinutes);
    }

    [Fact]
    public async Task GetSleepHistoryAsync_Should_IgnoreRunningDeletedAndNonSleepEvents()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var (dayStart, _) = AppTimeZone.DayRange(new DateOnly(2026, 7, 5));
        var at = dayStart.AddHours(10);

        // Running sleep — no EndTime.
        await SeedEventAsync(babyId, userId, EventType.Sleep, at, null, "{}");

        // Completed but soft-deleted sleep.
        await SeedEventAsync(babyId, userId, EventType.Sleep, at.AddHours(1), at.AddHours(2), "{}", deletedAt: at.AddHours(3));

        // Completed breastfeed with a window — a different event type.
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Breast,
            at.AddHours(4),
            at.AddHours(4).AddMinutes(15),
            SerializeBreastFeedData(new BreastFeedData([new BreastSegment("left", at.AddHours(4), at.AddHours(4).AddMinutes(15))])));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(userId, babyId, new DateOnly(2026, 7, 5), 7, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var history, out _));
        Assert.All(history, day => Assert.Equal(0, day.TotalMinutes));
    }

    [Fact]
    public async Task GetSleepHistoryAsync_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(userId, Guid.NewGuid(), new DateOnly(2026, 7, 5), 7, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<NotFoundException>(error);
    }

    [Fact]
    public async Task GetSleepHistoryAsync_Should_ReturnForbidden_ForBabyInAnotherHousehold()
    {
        var (_, babyId) = await CreateUserWithBabyAsync();
        var (outsiderId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetSleepHistoryAsync(outsiderId, babyId, new DateOnly(2026, 7, 5), 7, TestContext.Current.CancellationToken);

        Assert.False(result.TryGetValue(out _, out var error));
        _ = Assert.IsType<ForbiddenException>(error);
    }

    /// <summary>Seeds a completed sleep starting at <paramref name="hour"/>:00 Stockholm time on
    /// <paramref name="date"/>, lasting <paramref name="minutes"/>.</summary>
    private Task SeedSleepOnDayAsync(Guid babyId, Guid userId, DateOnly date, int hour, int minutes)
    {
        var (dayStart, _) = AppTimeZone.DayRange(date);
        var start = dayStart.AddHours(hour);
        return SeedEventAsync(babyId, userId, EventType.Sleep, start, start.AddMinutes(minutes), "{}");
    }

    private async Task<int> CountVitaminDEventsAsync(Guid babyId, bool includeDeleted)
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        return await db.Events.CountAsync(
            ev => ev.BabyId == babyId && ev.Type == EventType.VitaminD && (includeDeleted || ev.DeletedAt == null),
            TestContext.Current.CancellationToken);
    }

    private static string SerializeVitaminDData(VitaminDData data) => JsonSerializer.Serialize(data, JsonSerializerOptions.Web);

    private async Task<Guid> SeedWeightEventAsync(
        Guid babyId,
        Guid userId,
        DateOnly measuredOn,
        int grams,
        DateTimeOffset createdAt,
        Guid? id = null,
        DateTimeOffset? deletedAt = null)
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var seeded = new BabyEvent
        {
            Id = id ?? Guid.NewGuid(),
            BabyId = babyId,
            Type = EventType.Weight,
            StartTime = new DateTimeOffset(measuredOn.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero),
            EndTime = null,
            CreatedByUserId = userId,
            CreatedAt = createdAt,
            Data = JsonSerializer.Serialize(new WeightData(grams), JsonSerializerOptions.Web),
            DeletedAt = deletedAt
        };
        _ = db.Events.Add(seeded);
        _ = await db.SaveChangesAsync();
        return seeded.Id;
    }

    /// <summary>An event service whose clock is pinned to <paramref name="now"/>, for the cases that
    /// turn on where "now" sits relative to Stockholm midnight. The factory's shared
    /// <see cref="FakeTimeProvider"/> can't be moved backwards, so those tests get their own.</summary>
    private static EfEventService CreateServiceWithClock(IServiceScope scope, DateTimeOffset now) =>
        new(
            scope.ServiceProvider.GetRequiredService<AppDbContext>(),
            new FakeTimeProvider(now),
            NullLogger<EfEventService>.Instance);

    private async Task<(Guid UserId, Guid BabyId)> CreateUserWithBabyAsync()
    {
        var email = $"event-service-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var response = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email));
        Assert.True(response.IsSuccessStatusCode);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var user = await db.Users.SingleAsync(existing => existing.Email == email);

        var householdService = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var household = await householdService.CreateHouseholdAsync(user.Id);
        Assert.True(household.TryGetValue(out _, out _));
        var baby = await householdService.AddBabyAsync(user.Id, "Elsa", new DateOnly(2026, 6, 14), dueDate: null, AvatarColor.Sage);
        Assert.True(baby.TryGetValue(out var babyRecord, out _));

        return (user.Id, babyRecord.Id);
    }

    private async Task SeedEventAsync(
        Guid babyId,
        Guid userId,
        EventType type,
        DateTimeOffset startTime,
        DateTimeOffset? endTime,
        string data,
        DateTimeOffset? deletedAt = null)
        => _ = await SeedEventAndGetIdAsync(babyId, userId, type, startTime, endTime, data, deletedAt);

    /// <summary>Seeds a batch of events in one scope and one round trip — for tests that need bulk
    /// volume rather than distinct per-event setup.</summary>
    private async Task SeedEventsAsync(
        IEnumerable<(EventType Type, DateTimeOffset StartTime, DateTimeOffset? EndTime, string Data)> events,
        Guid babyId,
        Guid userId)
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        db.Events.AddRange(events.Select(seed => new BabyEvent
        {
            BabyId = babyId,
            Type = seed.Type,
            StartTime = seed.StartTime,
            EndTime = seed.EndTime,
            CreatedByUserId = userId,
            Data = seed.Data
        }));
        _ = await db.SaveChangesAsync();
    }

    private async Task<Guid> SeedEventAndGetIdAsync(
        Guid babyId,
        Guid userId,
        EventType type,
        DateTimeOffset startTime,
        DateTimeOffset? endTime,
        string data,
        DateTimeOffset? deletedAt = null,
        string? notes = null)
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var seeded = new BabyEvent
        {
            BabyId = babyId,
            Type = type,
            StartTime = startTime,
            EndTime = endTime,
            CreatedByUserId = userId,
            Data = data,
            DeletedAt = deletedAt,
            Notes = notes
        };
        _ = db.Events.Add(seeded);
        _ = await db.SaveChangesAsync();
        return seeded.Id;
    }

    private static string SerializeDiaperData(DiaperData data) => JsonSerializer.Serialize(data, JsonSerializerOptions.Web);

    private static string SerializeBottleFeedData(BottleFeedData data) => JsonSerializer.Serialize(data, JsonSerializerOptions.Web);

    private static string SerializeBreastFeedData(BreastFeedData data) => JsonSerializer.Serialize(data, JsonSerializerOptions.Web);
}
