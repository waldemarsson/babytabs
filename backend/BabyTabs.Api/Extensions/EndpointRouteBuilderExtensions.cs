namespace BabyTabs.Api.Extensions;

using Asp.Versioning;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Babies;
using BabyTabs.Api.Constants;
using BabyTabs.Api.Diapers;
using BabyTabs.Api.Events;
using BabyTabs.Api.Feeds;
using BabyTabs.Api.Growth;
using BabyTabs.Api.Households;
using BabyTabs.Api.Leaps;
using BabyTabs.Api.Sleep;
using BabyTabs.Api.VitaminD;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;

/// <summary>
/// Maps the versioned <c>/api/v{version}/*</c> endpoints and the SPA fallback.
/// </summary>
public static class EndpointRouteBuilderExtensions
{
    /// <summary>
    /// Maps the v1 API surface — health probes (<c>/health/live</c>, <c>/health/ready</c>),
    /// <c>/auth/*</c> (login-code signup/login), <c>/households/*</c>, <c>/babies/*</c>,
    /// <c>/babies/{babyId}/today</c> + <c>/babies/{babyId}/events</c>,
    /// <c>/babies/{babyId}/diapers</c>, <c>/babies/{babyId}/weights</c> (growth tracking), and
    /// <c>/babies/{babyId}/vitamin-d</c> — under <c>/api/v1</c>, plus the SPA fallback: any other
    /// <c>/api/*</c> route 404s, everything
    /// else serves <c>index.html</c> for client-side routing.
    /// </summary>
    public static IEndpointRouteBuilder MapApi(this IEndpointRouteBuilder endpoints)
    {
        var versionSet = endpoints
            .NewApiVersionSet()
            .HasApiVersion(new ApiVersion(1))
            .ReportApiVersions()
            .Build();

        var v1 = endpoints
            .MapGroup(ApiRoutes.VersionedApiPrefix)
            .WithApiVersionSet(versionSet)
            .HasApiVersion(new ApiVersion(1));

        _ = v1.MapHealthChecks("/health/live", new HealthCheckOptions
        {
            Predicate = registration => registration.Tags.Contains("live")
        });
        _ = v1.MapHealthChecks("/health/ready", new HealthCheckOptions
        {
            Predicate = registration => registration.Tags.Contains("ready")
        });

        _ = v1.MapAuthEndpoints();
        _ = v1.MapHouseholdEndpoints();
        _ = v1.MapBabyEndpoints();
        _ = v1.MapEventsEndpoints();
        _ = v1.MapDiaperEndpoints();
        _ = v1.MapBottleEndpoints();
        _ = v1.MapBreastEndpoints();
        _ = v1.MapSleepEndpoints();
        _ = v1.MapWeightEndpoints();
        _ = v1.MapVitaminDEndpoints();
        _ = v1.MapLeapEndpoints();

        _ = endpoints.MapFallback(HandleFallbackAsync);

        return endpoints;
    }

    private static async Task HandleFallbackAsync(HttpContext context)
    {
        if (context.Request.Path.StartsWithSegments(ApiRoutes.ApiPrefix))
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
