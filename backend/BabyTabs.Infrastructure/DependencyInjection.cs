namespace BabyTabs.Infrastructure;

using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Auth;
using BabyTabs.Infrastructure.Events;
using BabyTabs.Infrastructure.Extensions;
using BabyTabs.Infrastructure.Households;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

/// <summary>Registers the infrastructure layer: persistence, options, and data-backed services.</summary>
public static class DependencyInjection
{
    /// <summary>Adds EF Core (Postgres), magic-link options, and the magic-link token service.</summary>
    public static IServiceCollection AddInfrastructure(
        this IServiceCollection services,
        IConfiguration configuration)
    {
        // Resolve the connection string per DbContext instance (not captured up front) so test
        // hosts (WebApplicationFactory) can override configuration after the host is built.
        _ = services.AddDbContext<AppDbContext>((serviceProvider, options) =>
            options.UseNpgsql(
                serviceProvider.GetRequiredService<IConfiguration>().GetConnectionString("Default"),
                npgsql => npgsql.EnableRetryOnFailure(
                    maxRetryCount: 5,
                    maxRetryDelay: TimeSpan.FromSeconds(10),
                    errorCodesToAdd: null)));

        // Persist the Data Protection key ring (encrypts the auth cookie + antiforgery tokens) to
        // the same Postgres database every instance already talks to, so a cookie minted by one
        // container/instance stays valid after a deploy or scale-out swaps it for another.
        //
        // Known, self-healing first-boot race: EF Core's built-in key repository does no
        // locking/upsert, so if multiple instances start concurrently against an empty
        // DataProtectionKeys table, each may independently insert its own "default" key. This
        // only affects the very first boot against an empty table (the steady-state case this
        // fix targets requires an already-populated table); the framework detects the mismatch on
        // unprotect failure and refreshes its key-ring cache from the database, so it resolves
        // itself. Extra key rows after an initial deploy are expected, not a bug.
        _ = services
            .AddDataProtection()
            .PersistKeysToDbContext<AppDbContext>()
            .SetApplicationName("BabyTabs");

        _ = services.AddAndValidateOptions<MagicLinkOptions>(configuration, MagicLinkOptions.SectionKey);

        _ = services.AddSingleton(TimeProvider.System);
        _ = services.AddScoped<IMagicLinkTokenService, EfMagicLinkTokenService>();
        _ = services.AddScoped<IUserService, EfUserService>();
        _ = services.AddScoped<IHouseholdService, EfHouseholdService>();
        _ = services.AddScoped<IEventService, EfEventService>();
        _ = services.AddScoped<IDatabaseHealthChecker, EfDatabaseHealthChecker>();

        return services;
    }
}
