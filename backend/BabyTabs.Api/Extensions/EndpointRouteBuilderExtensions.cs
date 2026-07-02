namespace BabyTabs.Api.Extensions;

using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.Extensions.Diagnostics.HealthChecks;

/// <summary>
/// Maps the <c>/api/*</c> endpoints and the SPA fallback.
/// </summary>
public static class EndpointRouteBuilderExtensions
{
    /// <summary>
    /// Maps <c>GET /api/health</c> (backed by <see cref="Microsoft.Extensions.Diagnostics.HealthChecks.IHealthCheck"/>)
    /// and the SPA fallback: any other <c>/api/*</c> route 404s, everything else serves
    /// <c>index.html</c> for client-side routing.
    /// </summary>
    public static IEndpointRouteBuilder MapApi(this IEndpointRouteBuilder endpoints)
    {
        _ = endpoints.MapHealthChecks("/api/health", new HealthCheckOptions
        {
            ResponseWriter = WriteHealthResponseAsync,
        });

        _ = endpoints.MapFallback(HandleFallbackAsync);

        return endpoints;
    }

    private static Task WriteHealthResponseAsync(HttpContext context, HealthReport report)
    {
        // Healthy -> "ok" (the contract in docs/foundation-roadmap.md); anything else
        // reports the real health-check status so a failing dependency is visible.
        var status = report.Status == HealthStatus.Healthy ? "ok" : report.Status.ToString().ToLowerInvariant();

        context.Response.ContentType = "application/json";
        return context.Response.WriteAsync($"{{\"status\":\"{status}\"}}");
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
