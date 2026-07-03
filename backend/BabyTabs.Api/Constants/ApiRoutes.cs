namespace BabyTabs.Api.Constants;

/// <summary>Centralized route prefixes to avoid magic strings.</summary>
public static class ApiRoutes
{
    /// <summary>Root of the versioned API surface. Resolves to <c>/api/v1</c> etc.</summary>
    public const string VersionedApiPrefix = "/api/v{version:apiVersion}";

    /// <summary>Prefix all API routes share (used by the SPA fallback guard).</summary>
    public const string ApiPrefix = "/api";
}
