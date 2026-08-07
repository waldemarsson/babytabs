namespace BabyTabs.Infrastructure.Persistence;

using System.Data.Common;
using Microsoft.EntityFrameworkCore.Diagnostics;

/// <summary>
/// Initializes every opened SQLite connection with required pragmas: WAL mode, foreign keys,
/// busy timeout, and validates the minimum SQLite version (3.45+).
/// </summary>
internal sealed class SqliteConnectionInterceptor : DbConnectionInterceptor
{
    /// <summary>Minimum SQLite version required for strict JSONB support.</summary>
    internal static readonly Version MinimumVersion = new(3, 45, 0);

    public override void ConnectionOpened(DbConnection connection, ConnectionEndEventData eventData) =>
        InitializeConnection(connection);

    public override Task ConnectionOpenedAsync(
        DbConnection connection,
        ConnectionEndEventData eventData,
        CancellationToken cancellationToken = default)
    {
        InitializeConnection(connection);
        return Task.CompletedTask;
    }

    private static void InitializeConnection(DbConnection connection)
    {
        using var command = connection.CreateCommand();

        // Validate SQLite version
        command.CommandText = "SELECT sqlite_version();";
        var versionString = (string)command.ExecuteScalar()!;
        if (Version.Parse(versionString) < MinimumVersion)
        {
            throw new InvalidOperationException(
                $"SQLite {MinimumVersion} or later is required (found {versionString}). " +
                "The bundled Microsoft.Data.Sqlite should satisfy this — verify no system override is active.");
        }

        // WAL mode for concurrent reads during writes
        command.CommandText = "PRAGMA journal_mode = WAL;";
        _ = command.ExecuteNonQuery();

        // Enforce foreign keys (off by default in SQLite)
        command.CommandText = "PRAGMA foreign_keys = ON;";
        _ = command.ExecuteNonQuery();

        // Busy timeout: wait up to 30 seconds for a write lock.
        command.CommandText = "PRAGMA busy_timeout = 30000;";
        _ = command.ExecuteNonQuery();

        // FULL synchronous: flushes WAL frames to disk before reporting commit complete — the
        // approved durability guarantee for NAS-local storage (spec §Constraints).
        command.CommandText = "PRAGMA synchronous = FULL;";
        _ = command.ExecuteNonQuery();
    }
}
