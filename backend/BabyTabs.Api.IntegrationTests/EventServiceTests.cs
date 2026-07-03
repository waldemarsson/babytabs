namespace BabyTabs.Api.IntegrationTests;

using System.Net.Http.Json;
using System.Text.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Domain.Common;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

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

        var result = await service.GetTodayAsync(userId, babyId, TestContext.Current.CancellationToken);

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

        var result = await service.GetTodayAsync(userId, babyId, TestContext.Current.CancellationToken);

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

        var result = await service.GetTodayAsync(userId, babyId, TestContext.Current.CancellationToken);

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
        await SeedEventAsync(babyId, userId, EventType.Feed, at, at, SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, TestContext.Current.CancellationToken);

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
        await SeedEventAsync(babyId, userId, EventType.Feed, start, start.AddMinutes(16), SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        var breast = Assert.IsType<BreastFeedSummary>(summary.LastFeed);
        Assert.False(breast.IsActive);
        Assert.Equal(12, breast.LeftMinutes);
        Assert.Equal(4, breast.RightMinutes);
        Assert.Equal("right", summary.SuggestedNextBreastSide);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ExcludeActiveBreastfeedSession_FromRecommendation()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var start = DateTimeOffset.UtcNow.AddMinutes(-5);
        var data = new BreastFeedData([new BreastSegment("left", start, null)]);
        await SeedEventAsync(babyId, userId, EventType.Feed, start, null, SerializeBreastFeedData(data));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        var breast = Assert.IsType<BreastFeedSummary>(summary.LastFeed);
        Assert.True(breast.IsActive);
        Assert.Equal("left", breast.CurrentSide);
        _ = Assert.NotNull(breast.CurrentSideStartedAt);
        Assert.Null(summary.SuggestedNextBreastSide);
    }

    [Theory]
    [InlineData(true, false, "pee")]
    [InlineData(false, true, "poop")]
    [InlineData(true, true, "both")]
    [InlineData(false, false, "nothing")]
    public async Task GetTodayAsync_Should_MapDiaperTypeCorrectly(bool pee, bool poop, string expected)
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var at = DateTimeOffset.UtcNow.AddMinutes(-20);
        await SeedEventAsync(babyId, userId, EventType.Diaper, at, at, SerializeDiaperData(new DiaperData(pee, poop)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, babyId, TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var summary, out _));
        Assert.Equal(expected, summary.LastDiaper!.DiaperType);
    }

    [Fact]
    public async Task GetTodayAsync_Should_ComputeDiaperCounts_PerSection16_4Rules()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        // Anchored at UTC noon (not real "now") so subtracting a few hours can never cross a day
        // boundary and flake depending on what time of day the suite happens to run.
        var now = _factory.TimeProvider.GetUtcNow();
        var todayNoon = new DateTimeOffset(now.Year, now.Month, now.Day, 12, 0, 0, TimeSpan.Zero);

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

        var result = await service.GetTodayAsync(userId, babyId, TestContext.Current.CancellationToken);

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

        var result = await service.LogDiaperAsync(userId, babyId, pee: true, poop: false, changedAt: null, notes: "wet through", TestContext.Current.CancellationToken);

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

        var result = await service.LogDiaperAsync(userId, babyId, pee: false, poop: true, changedAt, notes: null, TestContext.Current.CancellationToken);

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

        var result = await service.LogDiaperAsync(userId, Guid.NewGuid(), true, false, null, null, TestContext.Current.CancellationToken);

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

        var result = await service.LogDiaperAsync(outsiderId, babyId, true, false, null, null, TestContext.Current.CancellationToken);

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
        Assert.Equal(EventType.Feed, record.Type);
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
        await SeedEventAsync(babyId, userId, EventType.Feed, bottleAt, bottleAt, SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var bottleEventId = await db.Events
            .Where(ev => ev.BabyId == babyId && ev.Type == EventType.Feed)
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
    public async Task GetTodayAsync_Should_ReturnNotFound_ForUnknownBaby()
    {
        var (userId, _) = await CreateUserWithBabyAsync();
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetTodayAsync(userId, Guid.NewGuid(), TestContext.Current.CancellationToken);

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

        var result = await service.GetTodayAsync(outsiderId, babyId, TestContext.Current.CancellationToken);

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
        await SeedEventAsync(babyId, userId, EventType.Feed, day.AddHours(12), day.AddHours(12), SerializeBottleFeedData(new BottleFeedData(90)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        Assert.Equal(3, events.Count);
        Assert.Equal(EventType.Feed, events[0].Type);
        Assert.Equal(EventType.Sleep, events[1].Type);
        Assert.Equal(EventType.Diaper, events[2].Type);
    }

    [Fact]
    public async Task GetEventsForDateAsync_Should_ExcludeEventsOutsideUtcDayBoundary()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();
        var dayStart = new DateTimeOffset(2026, 7, 2, 0, 0, 0, TimeSpan.Zero);
        await SeedEventAsync(babyId, userId, EventType.Diaper, dayStart.AddSeconds(-1), dayStart.AddSeconds(-1), SerializeDiaperData(new DiaperData(true, false)));
        await SeedEventAsync(babyId, userId, EventType.Diaper, dayStart.AddDays(1), dayStart.AddDays(1), SerializeDiaperData(new DiaperData(true, false)));
        using var scope = _factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<IEventService>();

        var result = await service.GetEventsForDateAsync(userId, babyId, new DateOnly(2026, 7, 2), TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out var events, out _));
        Assert.Empty(events);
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

    private async Task<(Guid UserId, Guid BabyId)> CreateUserWithBabyAsync()
    {
        var email = $"event-service-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var response = await client.PostAsJsonAsync("/api/v1/auth/request-link", new RequestLinkRequest(email));
        Assert.True(response.IsSuccessStatusCode);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var user = await db.Users.SingleAsync(existing => existing.Email == email);

        var householdService = scope.ServiceProvider.GetRequiredService<IHouseholdService>();
        var household = await householdService.CreateHouseholdAsync(user.Id);
        Assert.True(household.TryGetValue(out _, out _));
        var baby = await householdService.AddBabyAsync(user.Id, "Elsa", new DateOnly(2026, 6, 14), AvatarColor.Sage);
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
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        _ = db.Events.Add(new BabyEvent
        {
            BabyId = babyId,
            Type = type,
            StartTime = startTime,
            EndTime = endTime,
            CreatedByUserId = userId,
            Data = data,
            DeletedAt = deletedAt
        });
        _ = await db.SaveChangesAsync();
    }

    private static string SerializeDiaperData(DiaperData data) => JsonSerializer.Serialize(data, JsonSerializerOptions.Web);

    private static string SerializeBottleFeedData(BottleFeedData data) => JsonSerializer.Serialize(data, JsonSerializerOptions.Web);

    private static string SerializeBreastFeedData(BreastFeedData data) => JsonSerializer.Serialize(data, JsonSerializerOptions.Web);
}
