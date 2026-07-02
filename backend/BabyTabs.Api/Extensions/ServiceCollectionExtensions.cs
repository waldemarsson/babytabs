namespace BabyTabs.Api.Extensions;

using BabyTabs.Api.HealthChecks;

/// <summary>
/// Registers services backing the <c>/api/*</c> seam (health checks today; grows as
/// real endpoints land).
/// </summary>
public static class ServiceCollectionExtensions
{
    /// <summary>Adds the services the API layer depends on.</summary>
    public static IServiceCollection AddApi(this IServiceCollection services)
    {
        _ = services
            .AddHealthChecks()
            .AddCheck<ApiHealthCheck>("api", tags: ["live"]);

        return services;
    }
}
