namespace BabyTabs.Infrastructure;

using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Infrastructure.Auth;
using BabyTabs.Infrastructure.Events;
using BabyTabs.Infrastructure.Extensions;
using BabyTabs.Infrastructure.Households;
using BabyTabs.Infrastructure.Persistence;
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
