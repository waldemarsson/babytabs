namespace BabyTabs.Api.Extensions;

using BabyTabs.Api.Auth;
using BabyTabs.Api.HealthChecks;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;

/// <summary>
/// Registers services backing the <c>/api/*</c> seam (health checks, magic-link auth; grows as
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

        // Resolve the connection string from IConfiguration at DbContext-creation time (not
        // captured up front) so test hosts (WebApplicationFactory) can override it after
        // Program.cs has already run past WebApplication.CreateBuilder.
        _ = services.AddDbContext<AppDbContext>((serviceProvider, options) =>
            options.UseNpgsql(serviceProvider.GetRequiredService<IConfiguration>().GetConnectionString("Default")));
        _ = services.AddSingleton(TimeProvider.System);
        _ = services.AddScoped<MagicLinkTokenService>();

        _ = services
            .AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme)
            .AddCookie(options =>
            {
                options.Cookie.HttpOnly = true;
                options.Cookie.SameSite = SameSiteMode.Lax;
                options.ExpireTimeSpan = TimeSpan.FromDays(30);
                options.SlidingExpiration = true;

                // This is an API, not an MVC app: on missing/invalid auth, return a plain status
                // code instead of redirecting to a (non-existent) login page.
                options.Events.OnRedirectToLogin = context =>
                {
                    context.Response.StatusCode = StatusCodes.Status401Unauthorized;
                    return Task.CompletedTask;
                };
                options.Events.OnRedirectToAccessDenied = context =>
                {
                    context.Response.StatusCode = StatusCodes.Status403Forbidden;
                    return Task.CompletedTask;
                };
            });
        _ = services.AddAuthorization();

        return services;
    }
}
