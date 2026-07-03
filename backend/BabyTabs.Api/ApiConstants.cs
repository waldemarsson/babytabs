namespace BabyTabs.Api;

/// <summary>Centralized route/policy/scheme names to avoid magic strings.</summary>
public static class ApiRoutes
{
    /// <summary>Root of the versioned API surface. Resolves to <c>/api/v1</c> etc.</summary>
    public const string VersionedApiPrefix = "/api/v{version:apiVersion}";

    /// <summary>Prefix all API routes share (used by the SPA fallback guard).</summary>
    public const string ApiPrefix = "/api";
}

/// <summary>Named rate-limiting policies.</summary>
public static class RateLimitPolicies
{
    /// <summary>Throttles the unauthenticated magic-link request endpoint (anti-spam/enumeration).</summary>
    public const string MagicLinkRequest = "magic-link-request";
}

/// <summary>Antiforgery configuration constants.</summary>
public static class Antiforgery
{
    /// <summary>Header the SPA sends the antiforgery request token in.</summary>
    public const string HeaderName = "X-CSRF-TOKEN";

    /// <summary>Cookie the antiforgery request token is mirrored into for the SPA to read.</summary>
    public const string RequestTokenCookie = "XSRF-TOKEN";
}
