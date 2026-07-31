namespace BabyTabs.Api.IntegrationTests;

using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Microsoft.Extensions.DependencyInjection;

/// <summary>
/// Verifies <c>DropUserTimezone</c> is a column drop and nothing else. The rest of the suite only
/// ever sees a fully-migrated database, so it would stay green even if the migration rewrote or
/// discarded user rows on its way past — this drives the migrations by hand to put real data on
/// the far side of the old schema first.
/// </summary>
/// <remarks>
/// Deliberately never touches <see cref="Microsoft.AspNetCore.Mvc.Testing.WebApplicationFactory{TEntryPoint}.Services"/>
/// or <c>CreateClient()</c>: booting a host runs <c>MigrateDatabase()</c>, which would fast-forward
/// the container past the intermediate schema this test needs. Only the connection string is used,
/// and the class fixture gives this file its own container.
/// </remarks>
public class DropUserTimezoneMigrationTests : IClassFixture<AuthApiFactory>
{
    /// <summary>The migration immediately before the drop — the last one where <c>Users.Timezone</c> exists.</summary>
    private const string SchemaBeforeDrop = "20260707202544_AddUserProfileFields";

    private readonly AuthApiFactory _factory;

    public DropUserTimezoneMigrationTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public async Task DropUserTimezone_Should_LeaveUserRowsIntact_When_AppliedToASeededDatabase()
    {
        var ct = TestContext.Current.CancellationToken;
        await using var db = new AppDbContext(
            new DbContextOptionsBuilder<AppDbContext>().UseNpgsql(_factory.ConnectionString).Options);
        var migrator = db.GetService<IMigrator>();

        await migrator.MigrateAsync(SchemaBeforeDrop, ct);

        // Inserted as raw SQL, not through the entity: the model no longer has a Timezone property,
        // so this is the only way to write a row that genuinely carries the old column.
        var userId = Guid.NewGuid();
        var email = $"migration-{userId}@example.com";
        _ = await db.Database.ExecuteSqlInterpolatedAsync(
            $"""
            INSERT INTO "Users" ("Id", "Email", "Name", "Language", "Timezone", "CreatedAt")
            VALUES ({userId}, {email}, 'Ada', 'en', 'Europe/Stockholm', NOW())
            """,
            ct);

        await migrator.MigrateAsync(cancellationToken: ct);

        var survivor = await db.Users.AsNoTracking().SingleAsync(user => user.Id == userId, ct);
        Assert.Equal(email, survivor.Email);
        Assert.Equal("Ada", survivor.Name);
        Assert.Equal("en", survivor.Language);
    }
}
