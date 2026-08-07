namespace BabyTabs.Api.IntegrationTests;

using System.Globalization;
using BabyTabs.Domain.Events;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

/// <summary>
/// Validates the events table's simplified schema (a single required <c>Data TEXT</c> column
/// guarded by a JSON-validity CHECK, distinct bottle/breast event types), runtime version,
/// pragmas, and fresh-schema integrity against an isolated SQLite file.
/// </summary>
public class SqlitePersistenceTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public SqlitePersistenceTests(AuthApiFactory factory) => _factory = factory;

    [Fact]
    public void SqliteVersion_Should_BeAtLeast345()
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var connection = db.Database.GetDbConnection();
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText = "SELECT sqlite_version();";
        var version = Version.Parse((string)command.ExecuteScalar()!);

        Assert.True(version >= SqliteConnectionInterceptor.MinimumVersion,
            $"Expected SQLite >= {SqliteConnectionInterceptor.MinimumVersion}, got {version}");
    }

    [Fact]
    public void FreshMigration_Should_CreateAllExpectedTables()
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var connection = db.Database.GetDbConnection();
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText = "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name;";
        using var reader = command.ExecuteReader();

        var tables = new List<string>();
        while (reader.Read())
        {
            tables.Add(reader.GetString(0));
        }

        Assert.Contains("Events", tables);
        Assert.Contains("Users", tables);
        Assert.Contains("Babies", tables);
        Assert.Contains("Households", tables);
        Assert.Contains("HouseholdMembers", tables);
        Assert.Contains("LoginCodes", tables);
        Assert.Contains("DataProtectionKeys", tables);
    }

    [Fact]
    public void Pragmas_Should_EnforceForeignKeys()
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var connection = db.Database.GetDbConnection();
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText = "PRAGMA foreign_keys;";
        var fkEnabled = Convert.ToInt32(command.ExecuteScalar(), CultureInfo.InvariantCulture);

        Assert.Equal(1, fkEnabled);
    }

    [Fact]
    public void Pragmas_Should_UseWalMode()
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var connection = db.Database.GetDbConnection();
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText = "PRAGMA journal_mode;";
        var mode = (string)command.ExecuteScalar()!;

        Assert.Equal("wal", mode.ToLowerInvariant());
    }

    [Fact]
    public void Pragmas_Should_UseSynchronousFull()
    {
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var connection = db.Database.GetDbConnection();
        connection.Open();

        using var command = connection.CreateCommand();
        command.CommandText = "PRAGMA synchronous;";
        var sync = Convert.ToInt32(command.ExecuteScalar(), CultureInfo.InvariantCulture);

        // 2 = FULL
        Assert.Equal(2, sync);
    }

    [Fact]
    public async Task DistinctFeedTypes_Should_PersistAndFilter_WithoutInspectingData()
    {
        var ct = TestContext.Current.CancellationToken;
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var user = new Domain.Auth.User { Email = $"feedtype-{Guid.NewGuid()}@example.com" };
        _ = db.Set<Domain.Auth.User>().Add(user);
        var household = new Domain.Households.Household { InviteCode = $"FT{Guid.NewGuid():N}"[..8].ToUpperInvariant() };
        _ = db.Set<Domain.Households.Household>().Add(household);
        _ = db.Set<Domain.Households.HouseholdMember>().Add(new Domain.Households.HouseholdMember
        {
            HouseholdId = household.Id,
            UserId = user.Id,
            IsAdmin = true
        });
        var baby = new Domain.Households.Baby
        {
            HouseholdId = household.Id,
            Name = "FeedTypeBaby",
            BirthDate = new DateOnly(2026, 1, 1),
            AvatarColor = Domain.Households.AvatarColor.Sage
        };
        _ = db.Set<Domain.Households.Baby>().Add(baby);
        _ = await db.SaveChangesAsync(ct);

        var breastEvent = new BabyEvent
        {
            BabyId = baby.Id,
            Type = EventType.Breast,
            StartTime = DateTimeOffset.UtcNow,
            EndTime = DateTimeOffset.UtcNow,
            CreatedByUserId = user.Id,
            Data = """{"segments":[{"side":"left","startedAt":"2026-01-01T00:00:00Z","endedAt":"2026-01-01T00:05:00Z"}]}"""
        };
        _ = db.Events.Add(breastEvent);

        var bottleEvent = new BabyEvent
        {
            BabyId = baby.Id,
            Type = EventType.Bottle,
            StartTime = DateTimeOffset.UtcNow.AddMinutes(1),
            EndTime = DateTimeOffset.UtcNow.AddMinutes(1),
            CreatedByUserId = user.Id,
            Data = """{"amountMl":120}"""
        };
        _ = db.Events.Add(bottleEvent);
        _ = await db.SaveChangesAsync(ct);

        // Verify via raw SQL that the Type column alone (an ordinary indexed column, not a JSON
        // extraction) distinguishes bottle from breast rows.
        var connection = db.Database.GetDbConnection();
        if (connection.State != System.Data.ConnectionState.Open)
        {
            connection.Open();
        }

        using var cmd = connection.CreateCommand();
        cmd.CommandText = """SELECT "Type" FROM "Events" WHERE "Id" = @id""";
        var p = cmd.CreateParameter();
        p.ParameterName = "@id";
        p.Value = breastEvent.Id.ToString("D").ToUpperInvariant();
        _ = cmd.Parameters.Add(p);
        Assert.Equal("breast", (string)cmd.ExecuteScalar()!);

        using var cmd2 = connection.CreateCommand();
        cmd2.CommandText = """SELECT "Type" FROM "Events" WHERE "Id" = @id""";
        var p2 = cmd2.CreateParameter();
        p2.ParameterName = "@id";
        p2.Value = bottleEvent.Id.ToString("D").ToUpperInvariant();
        _ = cmd2.Parameters.Add(p2);
        Assert.Equal("bottle", (string)cmd2.ExecuteScalar()!);

        // Verify the EF query filters by the ordinary Type column, with no JSON extraction.
        var breastFeeds = await db.Events
            .Where(e => e.BabyId == baby.Id && e.Type == EventType.Breast)
            .ToListAsync(ct);
        var singleBreast = Assert.Single(breastFeeds);
        Assert.Equal(breastEvent.Id, singleBreast.Id);
    }

    [Fact]
    public async Task EventsData_Should_BeTheOnlyPhysicalPayloadColumn_RequiredTextWithJsonCheck()
    {
        var ct = TestContext.Current.CancellationToken;
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var user = new Domain.Auth.User { Email = $"jsonb-test-{Guid.NewGuid()}@example.com" };
        _ = db.Set<Domain.Auth.User>().Add(user);
        var household = new Domain.Households.Household { InviteCode = $"JTEST{Guid.NewGuid():N}"[..8].ToUpperInvariant() };
        _ = db.Set<Domain.Households.Household>().Add(household);
        _ = db.Set<Domain.Households.HouseholdMember>().Add(new Domain.Households.HouseholdMember
        {
            HouseholdId = household.Id,
            UserId = user.Id,
            IsAdmin = true
        });
        var baby = new Domain.Households.Baby
        {
            HouseholdId = household.Id,
            Name = "TestBaby",
            BirthDate = new DateOnly(2026, 1, 1),
            AvatarColor = Domain.Households.AvatarColor.Sage
        };
        _ = db.Set<Domain.Households.Baby>().Add(baby);
        _ = await db.SaveChangesAsync(ct);

        var ev = new BabyEvent
        {
            BabyId = baby.Id,
            Type = EventType.Diaper,
            StartTime = DateTimeOffset.UtcNow,
            EndTime = DateTimeOffset.UtcNow,
            CreatedByUserId = user.Id,
            Data = """{"pee":true,"poop":false}"""
        };
        _ = db.Events.Add(ev);
        _ = await db.SaveChangesAsync(ct);

        // AC1: Data has TEXT affinity, is NOT NULL, and is guarded by a valid-JSON CHECK. Assert by
        // specific event id: typeof("Data") = 'text' and json_valid("Data") = 1.
        var connection = db.Database.GetDbConnection();
        if (connection.State != System.Data.ConnectionState.Open)
        {
            connection.Open();
        }

        using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT typeof("Data"), json_valid("Data")
            FROM "Events" WHERE "Id" = @id
            """;
        var param = command.CreateParameter();
        param.ParameterName = "@id";
        param.Value = ev.Id.ToString("D").ToUpperInvariant();
        _ = command.Parameters.Add(param);
        using var reader = command.ExecuteReader();
        Assert.True(reader.Read());
        Assert.Equal("text", reader.GetString(0));
        Assert.Equal(1, reader.GetInt32(1));

        // AC1/AC2: Data is the only physical event-payload column — no JSONB shadow property, no
        // generated projection, and no generated feed discriminator column.
        using var colCmd = connection.CreateCommand();
        colCmd.CommandText = "PRAGMA table_info('Events')";
        using var colReader = colCmd.ExecuteReader();
        var columns = new List<string>();
        var notNullByColumn = new Dictionary<string, int>();
        while (colReader.Read())
        {
            var name = colReader.GetString(1);
            columns.Add(name);
            notNullByColumn[name] = colReader.GetInt32(3); // notnull flag
        }

        Assert.Contains("Data", columns);
        Assert.DoesNotContain("DataJsonb", columns);
        Assert.DoesNotContain("FeedType", columns);
        Assert.Equal(1, notNullByColumn["Data"]);

        // AC1: the CHECK constraint enforcing valid JSON is present on the table's DDL.
        using var ddlCmd = connection.CreateCommand();
        ddlCmd.CommandText = "SELECT sql FROM sqlite_master WHERE type='table' AND name='Events'";
        var tableSql = (string)ddlCmd.ExecuteScalar()!;
        Assert.Contains("json_valid(\"Data\")", tableSql);

        // Verify the Data column returns exactly the JSON text that was written — a plain column,
        // not a computed projection.
        using var command2 = connection.CreateCommand();
        command2.CommandText = "SELECT \"Data\" FROM \"Events\" WHERE \"Id\" = @id";
        var param2 = command2.CreateParameter();
        param2.ParameterName = "@id";
        param2.Value = ev.Id.ToString("D").ToUpperInvariant();
        _ = command2.Parameters.Add(param2);
        var dataText = (string)command2.ExecuteScalar()!;

        Assert.Equal("""{"pee":true,"poop":false}""", dataText);
    }

    [Fact]
    public async Task InvalidJson_Should_FailOnSave()
    {
        var ct = TestContext.Current.CancellationToken;
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var user = new Domain.Auth.User { Email = $"invalid-json-{Guid.NewGuid()}@example.com" };
        _ = db.Set<Domain.Auth.User>().Add(user);
        var household = new Domain.Households.Household { InviteCode = $"IJST{Guid.NewGuid():N}"[..8].ToUpperInvariant() };
        _ = db.Set<Domain.Households.Household>().Add(household);
        _ = db.Set<Domain.Households.HouseholdMember>().Add(new Domain.Households.HouseholdMember
        {
            HouseholdId = household.Id,
            UserId = user.Id,
            IsAdmin = true
        });
        var baby = new Domain.Households.Baby
        {
            HouseholdId = household.Id,
            Name = "TestBaby2",
            BirthDate = new DateOnly(2026, 1, 1),
            AvatarColor = Domain.Households.AvatarColor.Sage
        };
        _ = db.Set<Domain.Households.Baby>().Add(baby);
        _ = await db.SaveChangesAsync(ct);

        var ev = new BabyEvent
        {
            BabyId = baby.Id,
            Type = EventType.Diaper,
            StartTime = DateTimeOffset.UtcNow,
            EndTime = DateTimeOffset.UtcNow,
            CreatedByUserId = user.Id,
            Data = "not valid json {"
        };
        _ = db.Events.Add(ev);

        _ = await Assert.ThrowsAnyAsync<Exception>(() => db.SaveChangesAsync(ct));
    }

    [Fact]
    public async Task Timestamps_Should_PreserveOrderingAsUtcTicks()
    {
        var ct = TestContext.Current.CancellationToken;
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var user = new Domain.Auth.User { Email = $"ts-order-{Guid.NewGuid()}@example.com" };
        _ = db.Set<Domain.Auth.User>().Add(user);
        var household = new Domain.Households.Household { InviteCode = $"TSOD{Guid.NewGuid():N}"[..8].ToUpperInvariant() };
        _ = db.Set<Domain.Households.Household>().Add(household);
        _ = db.Set<Domain.Households.HouseholdMember>().Add(new Domain.Households.HouseholdMember
        {
            HouseholdId = household.Id,
            UserId = user.Id,
            IsAdmin = true
        });
        var baby = new Domain.Households.Baby
        {
            HouseholdId = household.Id,
            Name = "TsBaby",
            BirthDate = new DateOnly(2026, 1, 1),
            AvatarColor = Domain.Households.AvatarColor.Sage
        };
        _ = db.Set<Domain.Households.Baby>().Add(baby);
        _ = await db.SaveChangesAsync(ct);

        var earlier = new DateTimeOffset(2026, 3, 29, 1, 30, 0, TimeSpan.Zero);
        var later = new DateTimeOffset(2026, 3, 29, 3, 30, 0, TimeSpan.Zero);

        _ = db.Events.Add(new BabyEvent
        {
            BabyId = baby.Id,
            Type = EventType.Diaper,
            StartTime = later,
            EndTime = later,
            CreatedByUserId = user.Id,
            Data = """{"pee":true,"poop":false}"""
        });
        _ = db.Events.Add(new BabyEvent
        {
            BabyId = baby.Id,
            Type = EventType.Diaper,
            StartTime = earlier,
            EndTime = earlier,
            CreatedByUserId = user.Id,
            Data = """{"pee":false,"poop":true}"""
        });
        _ = await db.SaveChangesAsync(ct);

        var ordered = await db.Events
            .Where(e => e.BabyId == baby.Id)
            .OrderBy(e => e.StartTime)
            .ToListAsync(ct);

        Assert.True(ordered[0].StartTime < ordered[1].StartTime);
        Assert.Equal(earlier, ordered[0].StartTime);
        Assert.Equal(later, ordered[1].StartTime);
    }

    [Fact]
    public async Task EventsData_Should_ReturnExactlyWhatWasWritten_When_ReadBackThroughEf()
    {
        var ct = TestContext.Current.CancellationToken;
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var user = new Domain.Auth.User { Email = $"gen-col-{Guid.NewGuid()}@example.com" };
        _ = db.Set<Domain.Auth.User>().Add(user);
        var household = new Domain.Households.Household { InviteCode = $"GCOL{Guid.NewGuid():N}"[..8].ToUpperInvariant() };
        _ = db.Set<Domain.Households.Household>().Add(household);
        _ = db.Set<Domain.Households.HouseholdMember>().Add(new Domain.Households.HouseholdMember
        {
            HouseholdId = household.Id,
            UserId = user.Id,
            IsAdmin = true
        });
        var baby = new Domain.Households.Baby
        {
            HouseholdId = household.Id,
            Name = "GenBaby",
            BirthDate = new DateOnly(2026, 1, 1),
            AvatarColor = Domain.Households.AvatarColor.Sage
        };
        _ = db.Set<Domain.Households.Baby>().Add(baby);
        _ = await db.SaveChangesAsync(ct);

        var inputJson = """{"pee":true,"poop":false}""";
        var ev = new BabyEvent
        {
            BabyId = baby.Id,
            Type = EventType.Diaper,
            StartTime = DateTimeOffset.UtcNow,
            EndTime = DateTimeOffset.UtcNow,
            CreatedByUserId = user.Id,
            Data = inputJson
        };
        _ = db.Events.Add(ev);
        _ = await db.SaveChangesAsync(ct);

        var readBack = await db.Events.AsNoTracking().SingleAsync(e => e.Id == ev.Id, ct);
        Assert.Equal(inputJson, readBack.Data);
    }
}
