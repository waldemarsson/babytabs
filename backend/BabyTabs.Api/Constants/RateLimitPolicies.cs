namespace BabyTabs.Api.Constants;

/// <summary>Named rate-limiting policies.</summary>
public static class RateLimitPolicies
{
    /// <summary>Throttles the unauthenticated magic-link request endpoint (anti-spam/enumeration).</summary>
    public const string MagicLinkRequest = "magic-link-request";
}
