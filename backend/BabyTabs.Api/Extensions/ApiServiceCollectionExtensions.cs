namespace BabyTabs.Api.Extensions;

/// <summary>
/// Registers services backing the <c>/api/*</c> seam (health checks today; grows as
/// real endpoints land).
/// </summary>
public static class ApiServiceCollectionExtensions
{
    /// <summary>Adds the services the API layer depends on.</summary>
    public static IServiceCollection AddApi(this IServiceCollection services)
    {
        _ = services.AddHealthChecks();

        return services;
    }
}
