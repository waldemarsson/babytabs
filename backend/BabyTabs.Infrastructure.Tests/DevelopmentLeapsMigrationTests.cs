namespace BabyTabs.Infrastructure.Tests;

using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

/// <summary>
/// Pins the upgrade path of the development-leaps migration against a database that already holds
/// rows, rather than the empty one every other test builds.
///
/// A migration that only ever runs against a fresh schema proves nothing about the deploy that
/// matters: the single SQLite file on the NAS, which has households and babies in it already.
/// These tests migrate to the previous migration, insert rows shaped by that older schema, then
/// migrate forward and read the result back.
/// </summary>
public sealed class DevelopmentLeapsMigrationTests : IDisposable
{
    private const string PreviousMigration = "20260806213906_InitialSqlite";

    /// <summary>An arbitrary fixed instant in UTC ticks — these rows are never read for their
    /// timestamps, only for the columns the migration touches.</summary>
    private const long SeedTicks = 638_000_000_000_000_000;

    private readonly string _databasePath = Path.Combine(
        Path.GetTempPath(),
        $"babytabs-migration-{Guid.NewGuid():N}.db");

    private AppDbContext CreateContext()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseSqlite($"Data Source={_databasePath}")
            .Options;
        return new AppDbContext(options);
    }

    /// <summary>Brings the database up to the migration that shipped before this feature, then
    /// seeds one household and one baby the way that schema stored them.</summary>
    private async Task<(Guid HouseholdId, Guid BabyId, Guid UserId)> SeedPreMigrationDatabaseAsync(
        CancellationToken cancellationToken)
    {
        await using var context = CreateContext();
        await context.GetService<IMigrator>().MigrateAsync(PreviousMigration, cancellationToken);

        var householdId = Guid.NewGuid();
        var babyId = Guid.NewGuid();
        var userId = Guid.NewGuid();

        // Raw SQL naming every column, rather than the entity model: the point is to write rows
        // shaped by the *old* schema. Saving through the current model would populate the new
        // columns too and quietly test nothing.
        _ = await context.Database.ExecuteSqlAsync(
            $"""
             INSERT INTO Users (Id, Email, Name, Language, CreatedAt)
             VALUES ({userId}, 'pre@example.com', 'Pre', 'en', {SeedTicks})
             """,
            cancellationToken);

        _ = await context.Database.ExecuteSqlAsync(
            $"""
             INSERT INTO Households
                 (Id, InviteCode, CreatedAt, TrackSleep, TrackFeed, TrackDiaper, TrackVitaminD,
                  VitaminDWarningEnabled, VitaminDWarningHour)
             VALUES ({householdId}, 'PREEXIST', {SeedTicks}, 1, 1, 1, 1, 1, 14)
             """,
            cancellationToken);

        _ = await context.Database.ExecuteSqlAsync(
            $"""
             INSERT INTO Babies (Id, HouseholdId, Name, BirthDate, AvatarColor, CreatedAt)
             VALUES ({babyId}, {householdId}, 'Existing Baby', '2026-03-01', 'sage', {SeedTicks})
             """,
            cancellationToken);

        return (householdId, babyId, userId);
    }

    /// <summary>The migration applies to a populated database, not just an empty one.</summary>
    [Fact]
    public async Task Migration_Should_Apply_When_DatabaseAlreadyHasRows()
    {
        var token = TestContext.Current.CancellationToken;
        _ = await SeedPreMigrationDatabaseAsync(token);

        await using var context = CreateContext();
        await context.Database.MigrateAsync(token);

        var applied = await context.Database.GetAppliedMigrationsAsync(token);
        Assert.Contains(applied, name => name.EndsWith("AddDevelopmentLeaps", StringComparison.Ordinal));
    }

    /// <summary>An existing baby keeps its birth date and acquires a null due date, so leap timing
    /// falls back to the birth date rather than to a fabricated value.</summary>
    [Fact]
    public async Task Migration_Should_LeaveDueDateNull_When_BabyPredatesTheColumn()
    {
        var token = TestContext.Current.CancellationToken;
        var (_, babyId, _) = await SeedPreMigrationDatabaseAsync(token);

        await using var context = CreateContext();
        await context.Database.MigrateAsync(token);

        var baby = await context.Babies.SingleAsync(b => b.Id == babyId, token);
        Assert.Null(baby.DueDate);
        Assert.Equal(new DateOnly(2026, 3, 1), baby.BirthDate);
    }

    /// <summary>An existing household gets leaps switched on, so the feature is visible after the
    /// deploy without anyone opting in — matching how every other tracking toggle backfilled.</summary>
    [Fact]
    public async Task Migration_Should_EnableLeaps_When_HouseholdPredatesThePreference()
    {
        var token = TestContext.Current.CancellationToken;
        var (householdId, _, _) = await SeedPreMigrationDatabaseAsync(token);

        await using var context = CreateContext();
        await context.Database.MigrateAsync(token);

        var household = await context.Households.SingleAsync(h => h.Id == householdId, token);
        Assert.True(household.TrackDevelopment);
        Assert.Equal(HouseholdPreferences.Default.TrackDevelopment, household.ToPreferences().TrackDevelopment);
    }

    /// <summary>The unique index is real, not just modelled — a second mark for the same leap on the
    /// same baby is rejected by the database rather than by a read-then-write race in the service.</summary>
    [Fact]
    public async Task Migration_Should_RejectDuplicateMark_When_SameBabyAndLeap()
    {
        var token = TestContext.Current.CancellationToken;
        var (_, babyId, userId) = await SeedPreMigrationDatabaseAsync(token);

        await using var context = CreateContext();
        await context.Database.MigrateAsync(token);

        Task<int> InsertMarkAsync() => context.Database.ExecuteSqlAsync(
            $"""
             INSERT INTO BabyLeapMarks (Id, BabyId, LeapNumber, Mark, MarkedAt, MarkedByUserId)
             VALUES ({Guid.NewGuid()}, {babyId}, 5, 'InProgress', {SeedTicks}, {userId})
             """,
            token);

        _ = await InsertMarkAsync();

        _ = await Assert.ThrowsAsync<SqliteException>(InsertMarkAsync);
    }

    public void Dispose()
    {
        SqliteConnection.ClearAllPools();
        if (File.Exists(_databasePath))
        {
            File.Delete(_databasePath);
        }
    }
}
