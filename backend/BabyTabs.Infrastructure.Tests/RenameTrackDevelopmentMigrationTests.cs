namespace BabyTabs.Infrastructure.Tests;

using BabyTabs.Infrastructure.Persistence;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

/// <summary>
/// Pins the one irreversible step in merging leaps into the development surface: renaming the
/// <c>TrackLeaps</c> column to <c>TrackDevelopment</c>.
///
/// A rename preserves each household's value; a drop-and-add would silently switch the feature back
/// on for every household that had turned it off. The two are indistinguishable on a fresh database
/// and differ only against one that already holds rows — which is exactly the deploy that matters,
/// the single SQLite file with real households in it. So these tests migrate to the migration
/// before this one, write a household that has deliberately opted <em>out</em>, then migrate forward
/// and read the preference back.
/// </summary>
public sealed class RenameTrackDevelopmentMigrationTests : IDisposable
{
    /// <summary>The migration that introduced <c>TrackLeaps</c>, and the state this one upgrades from.</summary>
    private const string PreviousMigration = "20260906084332_AddDevelopmentLeaps";

    /// <summary>An arbitrary fixed instant in UTC ticks — no test here reads a timestamp.</summary>
    private const long SeedTicks = 638_000_000_000_000_000;

    private readonly string _databasePath = Path.Combine(
        Path.GetTempPath(),
        $"babytabs-rename-{Guid.NewGuid():N}.db");

    private AppDbContext CreateContext()
    {
        var options = new DbContextOptionsBuilder<AppDbContext>()
            .UseSqlite($"Data Source={_databasePath}")
            .Options;
        return new AppDbContext(options);
    }

    /// <summary>
    /// Brings the database up to the migration before this one and seeds two households: one that
    /// left leaps on, and one that switched them off. Written as raw SQL naming <c>TrackLeaps</c>
    /// explicitly, because the point is a row shaped by the <em>old</em> schema — saving through the
    /// current model would write the new column name and test nothing.
    /// </summary>
    private async Task<(Guid OptedOutId, Guid OptedInId)> SeedPreRenameDatabaseAsync(
        CancellationToken cancellationToken)
    {
        await using var context = CreateContext();
        await context.GetService<IMigrator>().MigrateAsync(PreviousMigration, cancellationToken);

        var optedOutId = Guid.NewGuid();
        var optedInId = Guid.NewGuid();

        _ = await context.Database.ExecuteSqlAsync(
            $"""
             INSERT INTO Households
                 (Id, InviteCode, CreatedAt, TrackSleep, TrackFeed, TrackDiaper, TrackVitaminD,
                  TrackLeaps, VitaminDWarningEnabled, VitaminDWarningHour)
             VALUES ({optedOutId}, 'OPTEDOUT', {SeedTicks}, 1, 1, 1, 1, 0, 1, 14)
             """,
            cancellationToken);

        _ = await context.Database.ExecuteSqlAsync(
            $"""
             INSERT INTO Households
                 (Id, InviteCode, CreatedAt, TrackSleep, TrackFeed, TrackDiaper, TrackVitaminD,
                  TrackLeaps, VitaminDWarningEnabled, VitaminDWarningHour)
             VALUES ({optedInId}, 'OPTEDIN', {SeedTicks}, 1, 1, 1, 1, 1, 1, 14)
             """,
            cancellationToken);

        return (optedOutId, optedInId);
    }

    /// <summary>The migration applies to a database that already holds households.</summary>
    [Fact]
    public async Task Migration_Should_Apply_When_DatabaseAlreadyHasHouseholds()
    {
        var token = TestContext.Current.CancellationToken;
        _ = await SeedPreRenameDatabaseAsync(token);

        await using var context = CreateContext();
        await context.Database.MigrateAsync(token);

        var applied = await context.Database.GetAppliedMigrationsAsync(token);
        Assert.Contains(
            applied,
            name => name.EndsWith("RenameTrackLeapsToTrackDevelopment", StringComparison.Ordinal));
    }

    /// <summary>
    /// The whole point: a household that had switched leaps off still has development off after the
    /// upgrade. This is the assertion that fails if the column is ever dropped and re-added.
    /// </summary>
    [Fact]
    public async Task Migration_Should_KeepTheValue_When_HouseholdHadOptedOut()
    {
        var token = TestContext.Current.CancellationToken;
        var (optedOutId, optedInId) = await SeedPreRenameDatabaseAsync(token);

        await using var context = CreateContext();
        await context.Database.MigrateAsync(token);

        var optedOut = await context.Households.SingleAsync(h => h.Id == optedOutId, token);
        var optedIn = await context.Households.SingleAsync(h => h.Id == optedInId, token);

        Assert.False(optedOut.TrackDevelopment);
        Assert.True(optedIn.TrackDevelopment);
    }

    /// <summary>The other tracking preferences are untouched by a rename that names one column.</summary>
    [Fact]
    public async Task Migration_Should_LeaveOtherPreferencesAlone()
    {
        var token = TestContext.Current.CancellationToken;
        var (optedOutId, _) = await SeedPreRenameDatabaseAsync(token);

        await using var context = CreateContext();
        await context.Database.MigrateAsync(token);

        var household = await context.Households.SingleAsync(h => h.Id == optedOutId, token);
        Assert.True(household.TrackSleep);
        Assert.True(household.TrackFeed);
        Assert.True(household.TrackDiaper);
        Assert.True(household.TrackVitaminD);
        Assert.True(household.VitaminDWarningEnabled);
        Assert.Equal(14, household.VitaminDWarningHour);
    }

    /// <summary>
    /// Down restores the old column name, so the migration is reversible rather than a one-way door.
    /// Asserted through the schema rather than the model, which only knows the new name.
    /// </summary>
    [Fact]
    public async Task Down_Should_RestoreTheOldColumnName()
    {
        var token = TestContext.Current.CancellationToken;
        _ = await SeedPreRenameDatabaseAsync(token);

        await using var context = CreateContext();
        await context.Database.MigrateAsync(token);
        await context.GetService<IMigrator>().MigrateAsync(PreviousMigration, token);

        var connection = (SqliteConnection)context.Database.GetDbConnection();
        await connection.OpenAsync(token);
        await using var command = connection.CreateCommand();
        // Matched on the invite code rather than the id: a Guid's storage format is the converter's
        // business, and this query goes around EF entirely. The column name is the assertion, so the
        // predicate should not be the interesting part of it.
        command.CommandText = "SELECT TrackLeaps FROM Households WHERE InviteCode = 'OPTEDOUT'";

        // SQLite hands an INTEGER column back as a boxed long, so this is a cast rather than a
        // locale-sensitive conversion. A null here means the column name was not restored.
        Assert.Equal(0L, (long)(await command.ExecuteScalarAsync(token))!);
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
