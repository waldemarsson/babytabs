namespace BabyTabs.Infrastructure.Extensions;

using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

/// <summary>Startup-time database maintenance helpers exposed to hosts that can't (and
/// shouldn't) reference <c>AppDbContext</c> directly.</summary>
public static class DatabaseMigrationExtensions
{
    /// <summary>
    /// Applies any pending EF Core migrations. Single prod environment, no staging: applying
    /// migrations on startup is the simplest correct choice (no separate migration
    /// step/pipeline to keep in sync).
    /// </summary>
    public static void MigrateDatabase(this IServiceProvider services)
    {
        using var scope = services.CreateScope();
        scope.ServiceProvider.GetRequiredService<AppDbContext>().Database.Migrate();
    }
}
