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
    /// Applies any pending EF Core migrations. Single instance, no staging: applying
    /// migrations on startup is the simplest correct choice.
    /// </summary>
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
                "is a valid SQLite connection string (e.g. Data Source=/data/babytabs.db) and the " +
                "path is writable.",
                ex.GetType().Name);
            throw new InvalidOperationException("Database migration failed. See preceding log entry for details.");
        }
    }
}
