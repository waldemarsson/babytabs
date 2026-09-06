namespace BabyTabs.Infrastructure;

using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Email;
using BabyTabs.Domain.Events;
using BabyTabs.Domain.Households;
using BabyTabs.Domain.Leaps;
using BabyTabs.Infrastructure.Auth;
using BabyTabs.Infrastructure.Email;
using BabyTabs.Infrastructure.Events;
using BabyTabs.Infrastructure.Extensions;
using BabyTabs.Infrastructure.Households;
using BabyTabs.Infrastructure.Leaps;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

/// <summary>Registers the infrastructure layer: persistence, options, and data-backed services.</summary>
public static class DependencyInjection
{
    /// <summary>Adds EF Core (SQLite), login-code options, and the login-code service.</summary>
    public static IServiceCollection AddInfrastructure(
        this IServiceCollection services,
        IConfiguration configuration)
    {
        // Resolve the connection string per DbContext instance (not captured up front) so test
        // hosts (WebApplicationFactory) can override configuration after the host is built.
        _ = services.AddDbContext<AppDbContext>((serviceProvider, options) =>
            options.UseSqlite(
                serviceProvider.GetRequiredService<IConfiguration>().GetConnectionString("Default"))
                .AddInterceptors(new SqliteConnectionInterceptor()));

        // Persist the Data Protection key ring (encrypts the auth cookie + antiforgery tokens) to
        // the same SQLite database every instance already talks to, so a cookie minted by one
        // container/instance stays valid after a deploy or restart.
        _ = services
            .AddDataProtection()
            .PersistKeysToDbContext<AppDbContext>()
            .SetApplicationName("BabyTabs");

        _ = services.AddAndValidateOptions<LoginCodeOptions>(configuration, LoginCodeOptions.SectionKey);
        AddEmailSender(services, configuration);

        _ = services.AddSingleton(TimeProvider.System);
        _ = services.AddScoped<ILoginCodeService, EfLoginCodeService>();
        _ = services.AddScoped<IUserService, EfUserService>();
        _ = services.AddScoped<IHouseholdService, EfHouseholdService>();
        _ = services.AddScoped<IEventService, EfEventService>();
        _ = services.AddScoped<ILeapService, EfLeapService>();
        _ = services.AddScoped<IDatabaseHealthChecker, EfDatabaseHealthChecker>();

        return services;
    }

    /// <summary>
    /// Picks the email sender from configuration alone: a Resend key means real mail, its absence
    /// means the log-only sender. Deliberately *not* keyed on the environment name — an
    /// environment check would make a production misconfiguration silently print login codes to
    /// the log and answer callers as though the mail had gone out.
    /// </summary>
    private static void AddEmailSender(IServiceCollection services, IConfiguration configuration)
    {
        _ = services.AddAndValidateOptions<EmailOptions>(configuration, EmailOptions.SectionKey);

        var email = configuration.GetSection(EmailOptions.SectionKey).Get<EmailOptions>() ?? new EmailOptions();
        if (!email.IsConfigured)
        {
            _ = services.AddScoped<IEmailSender, LoggingEmailSender>();
            return;
        }

        // Only the transport concerns live here; the bearer token is attached per request inside
        // ResendEmailSender, where a test can see it.
        _ = services.AddHttpClient<IEmailSender, ResendEmailSender>(client =>
        {
            client.BaseAddress = new Uri("https://api.resend.com/");

            // The send is awaited inside the request that triggered it, so a hung provider must
            // not be able to hold that request open indefinitely.
            client.Timeout = TimeSpan.FromSeconds(10);
        })

            // HttpClientFactory logs request headers verbatim at Trace and redacts nothing by
            // default, so without this the API key is one log-level change away from the app log.
            .RedactLoggedHeaders(["Authorization"]);
    }
}
