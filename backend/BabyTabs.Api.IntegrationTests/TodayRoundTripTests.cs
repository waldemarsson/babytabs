namespace BabyTabs.Api.IntegrationTests;

using System.Data.Common;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;

/// <summary>
/// Guards the round-trip budget of the Today read. <c>GET /today</c> was collapsed from 7 sequential
/// queries to 3 because each one costs a network hop to a managed Postgres — behaviour the rest of
/// the suite verifies, but query *count* nothing else would notice regressing. Splitting the
/// UNION ALL reads back apart, or reintroducing a second auth query, leaves every other test green.
/// Vitamin D's dose-plus-logger-name read was folded into the existing second UNION ALL rather than
/// adding a fourth command; this test seeds a dose alongside sleep/feed/diaper so a regression there
/// is caught too.
/// </summary>
public class TodayRoundTripTests : IClassFixture<AuthApiFactory>
{
    private const int ExpectedTodayCommandCount = 3;

    private readonly AuthApiFactory _factory;

    public TodayRoundTripTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task GetTodayAsync_Should_IssueExactlyThreeDatabaseCommands()
    {
        var (userId, babyId) = await CreateUserWithBabyAsync();

        // Seed one event of each type so no read short-circuits on an empty table.
        var at = DateTimeOffset.UtcNow.AddHours(-1);
        await SeedEventAsync(babyId, userId, EventType.Sleep, at, at.AddMinutes(40), "{}");
        await SeedEventAsync(babyId, userId, EventType.Diaper, at, at, """{"pee":true,"poop":false}""");
        await SeedEventAsync(
            babyId,
            userId,
            EventType.Feed,
            at,
            at.AddMinutes(20),
            """{"feedType":"breast","segments":[{"side":"left","startedAt":"2026-07-29T10:00:00+00:00","endedAt":"2026-07-29T10:20:00+00:00"}]}""");
        await SeedEventAsync(babyId, userId, EventType.VitaminD, at, at, """{"drops":5}""");

        var counter = new CommandCounter();
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseNpgsql(_factory.ConnectionString)
            .AddInterceptors(counter)
            .Options;
        await using var db = new AppDbContext(options);
        var service = new EfEventService(db, TimeProvider.System, NullLogger<EfEventService>.Instance);

        var result = await service.GetTodayAsync(userId, babyId, ct: TestContext.Current.CancellationToken);

        Assert.True(result.TryGetValue(out _, out _));
        Assert.Equal(ExpectedTodayCommandCount, counter.Count);
    }

    private async Task<(Guid UserId, Guid BabyId)> CreateUserWithBabyAsync()
    {
        var email = $"today-round-trip-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var response = await client.PostAsJsonAsync("/api/v1/auth/request-code", new RequestCodeRequest(email));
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
        string data)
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
            Data = data
        });
        _ = await db.SaveChangesAsync();
    }

    private sealed class CommandCounter : DbCommandInterceptor
    {
        public int Count { get; private set; }

        public override InterceptionResult<DbDataReader> ReaderExecuting(
            DbCommand command,
            CommandEventData eventData,
            InterceptionResult<DbDataReader> result)
        {
            Count++;
            return result;
        }

        public override ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(
            DbCommand command,
            CommandEventData eventData,
            InterceptionResult<DbDataReader> result,
            CancellationToken cancellationToken = default)
        {
            Count++;
            return ValueTask.FromResult(result);
        }
    }
}
