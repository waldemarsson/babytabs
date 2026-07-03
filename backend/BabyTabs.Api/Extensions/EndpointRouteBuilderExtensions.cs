namespace BabyTabs.Api.Extensions;

using BabyTabs.Api.Auth;

/// <summary>
/// Maps the <c>/api/*</c> endpoints and the SPA fallback.
/// </summary>
public static class EndpointRouteBuilderExtensions
{
    /// <summary>
    /// Maps <c>GET /api/health</c> (backed by <see cref="Microsoft.Extensions.Diagnostics.HealthChecks.IHealthCheck"/>,
    /// default response writer: plain-text status, 200 when healthy), <c>/api/auth/*</c>
    /// (magic-link signup/login) and the SPA fallback: any other <c>/api/*</c> route 404s,
    /// everything else serves <c>index.html</c> for client-side routing.
    /// </summary>
    public static IEndpointRouteBuilder MapApi(this IEndpointRouteBuilder endpoints)
    {
        _ = endpoints.MapHealthChecks("/api/health");

        _ = endpoints.MapAuthEndpoints();

        _ = endpoints.MapFallback(HandleFallbackAsync);

        return endpoints;
    }

    private static async Task HandleFallbackAsync(HttpContext context)
    {
        if (context.Request.Path.StartsWithSegments("/api"))
        {
            context.Response.StatusCode = StatusCodes.Status404NotFound;
            return;
        }

        var environment = context.RequestServices.GetRequiredService<IWebHostEnvironment>();
        var webRoot = string.IsNullOrEmpty(environment.WebRootPath)
            ? Path.Combine(AppContext.BaseDirectory, "wwwroot")
            : environment.WebRootPath;

        context.Response.ContentType = "text/html";
        await context.Response.SendFileAsync(Path.Combine(webRoot, "index.html"));
    }
}
