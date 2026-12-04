namespace BabyTabs.Api.Extensions;

using System.Text.Json;
using System.Text.Json.Serialization;
using System.Threading.RateLimiting;
using Asp.Versioning;
using BabyTabs.Api.Auth;
using BabyTabs.Api.Constants;
using BabyTabs.Api.HealthChecks;
using BabyTabs.Api.OpenApi;
using BabyTabs.Api.Http;
using BabyTabs.Api.Options;
using BabyTabs.Infrastructure;
using BabyTabs.Infrastructure.Extensions;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.ResponseCompression;
using Microsoft.Extensions.Options;

/// <summary>
/// Registers services backing the <c>/api/*</c> seam (API defaults, error handling, security,
/// health checks, versioning, OpenAPI and login-code auth).
/// </summary>
public static class ServiceCollectionExtensions
{
    /// <summary>Adds the services the API layer depends on.</summary>
    public static IServiceCollection AddApi(
        this IServiceCollection services,
        IConfiguration configuration,
        IHostEnvironment environment)
    {
        _ = services.AddInfrastructure(configuration);
        _ = services.AddAndValidateOptions<SupportedLanguagesOptions>(configuration, SupportedLanguagesOptions.SectionKey);

        AddApiDefaults(services);
        AddErrorHandling(services);
        AddSecurity(services, configuration, environment);
        AddHealthChecks(services);
        AddVersioningAndDocs(services);

        return services;
    }

    private static void AddRateLimiting(IServiceCollection services, IConfiguration configuration)
    {
        _ = services.AddAndValidateOptions<LoginCodeRequestRateLimitOptions>(
            configuration,
            LoginCodeRequestRateLimitOptions.SectionKey);
        _ = services.AddAndValidateOptions<LoginCodeVerifyRateLimitOptions>(
            configuration,
            LoginCodeVerifyRateLimitOptions.SectionKey);
        _ = services.AddAndValidateOptions<LoginCodeAddressRateLimitOptions>(
            configuration,
            LoginCodeAddressRateLimitOptions.SectionKey);

        // Singleton: the per-address budget only means anything if it outlives the request that
        // spent from it. Applied inside the endpoint rather than as a policy — see the class.
        _ = services.AddSingleton<LoginCodeAddressLimiter>();

        // Shed abusive traffic on both unauthenticated login endpoints. AddPolicy scopes each
        // policy's partitions to that policy, so the two limiters hold independent budgets even
        // though they key on the same client IP — a user who over-requests codes can still type
        // the one they already received. RateLimitPartitioningTests holds that guarantee.
        _ = services.AddRateLimiter(options =>
        {
            options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;

            _ = options.AddPolicy(RateLimitPolicies.LoginCodeRequest, httpContext =>
            {
                var limits = httpContext.RequestServices
                    .GetRequiredService<IOptions<LoginCodeRequestRateLimitOptions>>().Value;
                return PerClientFixedWindow(
                    httpContext,
                    limits.PermitLimit,
                    limits.WindowSeconds,
                    limits.QueueLimit);
            });

            _ = options.AddPolicy(RateLimitPolicies.LoginCodeVerify, httpContext =>
            {
                var limits = httpContext.RequestServices
                    .GetRequiredService<IOptions<LoginCodeVerifyRateLimitOptions>>().Value;
                return PerClientFixedWindow(
                    httpContext,
                    limits.PermitLimit,
                    limits.WindowSeconds,
                    limits.QueueLimit);
            });
        });
    }

    // Keyed on the client IP alone: AddPolicy already qualifies the key with the policy name, so
    // adding it here again would only make the key longer.
    private static RateLimitPartition<string> PerClientFixedWindow(
        HttpContext httpContext,
        int permitLimit,
        int windowSeconds,
        int queueLimit) =>
        RateLimitPartition.GetFixedWindowLimiter(
            partitionKey: httpContext.Connection.RemoteIpAddress?.ToString() ?? "unknown",
            factory: _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = permitLimit,
                Window = TimeSpan.FromSeconds(windowSeconds),
                QueueLimit = queueLimit
            });

    private static void AddApiDefaults(IServiceCollection services)
    {
        // Lowercase REST URIs.
        _ = services.Configure<RouteOptions>(options => options.LowercaseUrls = true);
        _ = services.Configure<RouteHandlerOptions>(options => options.ThrowOnBadRequest = false);
        _ = services.AddHttpContextAccessor();

        // Serialize enums as strings so clients never see magic numbers.
        _ = services.ConfigureHttpJsonOptions(options =>
            options.SerializerOptions.Converters.Add(new JsonStringEnumConverter(JsonNamingPolicy.CamelCase)));

        // Compress JSON + static assets (BREACH-safe: responses never mix secrets with
        // attacker-reflected content).
        _ = services.AddResponseCompression(options =>
        {
            options.EnableForHttps = true;
            options.Providers.Add<BrotliCompressionProvider>();
            options.Providers.Add<GzipCompressionProvider>();
        });
    }

    private static void AddErrorHandling(IServiceCollection services)
    {
        _ = services.AddExceptionHandler<GlobalExceptionHandler>();
        _ = services.AddProblemDetails(options =>
            options.CustomizeProblemDetails = context =>
            {
                var request = context.HttpContext.Request;
                context.ProblemDetails.Instance = $"{request.Method} {request.Path}";

                // Prefer the distributed-trace id so errors correlate across services.
                var traceId = System.Diagnostics.Activity.Current?.Id ?? context.HttpContext.TraceIdentifier;
                context.ProblemDetails.Extensions["traceId"] = traceId;
            });
    }

    private static void AddSecurity(
        IServiceCollection services,
        IConfiguration configuration,
        IHostEnvironment environment)
    {
        // Trust the reverse proxy's TLS edge so request scheme/host reflect the original HTTPS
        // request.
        _ = services.Configure<ForwardedHeadersOptions>(options =>
        {
            options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
            options.KnownIPNetworks.Clear();
            options.KnownProxies.Clear();
        });

        _ = services
            .AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme)
            .AddCookie(options =>
            {
                // Default (".AspNetCore.Cookies") advertises the stack to anyone poking at
                // Set-Cookie headers; use an app-specific name instead.
                options.Cookie.Name = AuthCookie.Name;
                options.Cookie.HttpOnly = true;
                options.Cookie.SameSite = SameSiteMode.Lax;

                // Secure in every real deployment; relaxed locally so http://localhost dev works.
                options.Cookie.SecurePolicy = environment.IsDevelopment()
                    ? CookieSecurePolicy.SameAsRequest
                    : CookieSecurePolicy.Always;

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

        // CSRF defense-in-depth for cookie-authenticated, state-changing endpoints.
        _ = services.AddAntiforgery(options => options.HeaderName = Antiforgery.HeaderName);
        _ = services.AddScoped<AntiforgeryEndpointFilter>();

        AddRateLimiting(services, configuration);
    }

    private static void AddHealthChecks(IServiceCollection services) =>
        _ = services
            .AddHealthChecks()
            .AddCheck<ApiHealthCheck>("api", tags: ["live"])
            .AddCheck<DatabaseReadyHealthCheck>("database", tags: ["ready"]);

    private static void AddVersioningAndDocs(IServiceCollection services)
    {
        _ = services
            .AddApiVersioning(options =>
            {
                // DefaultApiVersion is deliberately not set: 1.0 is already the library default,
                // and restating it trips the AV0011 analyzer, which is an error here because the
                // repo treats warnings as errors.
                options.AssumeDefaultVersionWhenUnspecified = true;
                options.ReportApiVersions = true;
                options.ApiVersionReader = new UrlSegmentApiVersionReader();
            });

        _ = services.AddOpenApi(options =>
        {
            _ = options.AddDocumentTransformer<ContractDocumentTransformer>();
            _ = options.AddOperationTransformer<ContractOperationTransformer>();
            _ = options.AddSchemaTransformer<IntegerSchemaTransformer>();
        });
    }
}
