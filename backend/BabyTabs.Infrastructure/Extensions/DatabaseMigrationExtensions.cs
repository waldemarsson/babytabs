namespace BabyTabs.Infrastructure.Extensions;

using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

/// <summary>Startup-time database maintenance helpers exposed to hosts that can't (and
/// shouldn't) reference <c>AppDbContext</c> directly.</summary>
public static class DatabaseMigrationExtensions
{
    /// <summary>
    /// Applies any pending EF Core migrations. Single prod environment, no staging: applying
    /// migrations on startup is the simplest correct choice (no separate migration
    /// step/pipeline to keep in sync).
    /// </summary>
    /// <remarks>
    /// Npgsql/EF exceptions here (bad connection string, unreachable host, auth failure) embed
    /// the offending connection string - including credentials - in <see cref="Exception.Message"/>.
    /// Left unhandled, that string reaches stdout/Cloud Logging verbatim. Catch it, log a
    /// sanitized summary instead, and fail fast with a fresh exception that carries no inner
    /// exception (so nothing downstream re-logs the original message).
    /// </remarks>
    public static void MigrateDatabase(this IServiceProvider services)
    {
        using var scope = services.CreateScope();
        var logger = scope.ServiceProvider.GetRequiredService<ILoggerFactory>()
            .CreateLogger(typeof(DatabaseMigrationExtensions).FullName!);

        try
        {
            scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.Migrate();
        }
        catch (Exception ex)
        {
            logger.LogCritical(
                "Database migration failed ({ExceptionType}). Verify ConnectionStrings__Default " +
                "is a valid Npgsql keyword=value string (not a postgres:// URI) and the database " +
                "is reachable.",
                ex.GetType().Name);
            throw new InvalidOperationException("Database migration failed. See preceding log entry for details.");
        }
    }
}
