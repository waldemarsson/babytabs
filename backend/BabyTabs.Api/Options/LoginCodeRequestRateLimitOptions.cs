namespace BabyTabs.Api.Options;

using System.ComponentModel.DataAnnotations;

/// <summary>
/// Tunable settings for the login-code request rate limiter, bound from the
/// <c>RateLimit:LoginCodeRequest</c> config section.
/// </summary>
public sealed class LoginCodeRequestRateLimitOptions
{
    /// <summary>Configuration section these options bind to.</summary>
    public const string SectionKey = "RateLimit:LoginCodeRequest";

    /// <summary>Requests allowed per <see cref="WindowSeconds"/> window per client IP. Defaults to 5.</summary>
    [Range(1, 10_000)]
    public int PermitLimit { get; init; } = 5;

    /// <summary>Length of the fixed window in seconds. Defaults to 60.</summary>
    [Range(1, 3600)]
    public int WindowSeconds { get; init; } = 60;

    /// <summary>Requests queued once the limit is hit. Defaults to 0 (reject immediately).</summary>
    [Range(0, 1000)]
    public int QueueLimit { get; init; }
}
