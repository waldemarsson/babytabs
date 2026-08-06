namespace BabyTabs.Api.Options;

using System.ComponentModel.DataAnnotations;

/// <summary>
/// Tunable settings for the login-code verification rate limiter, bound from the
/// <c>RateLimit:LoginCodeVerify</c> config section.
/// </summary>
/// <remarks>
/// This limiter is a brute-force control, not just anti-spam. The per-code attempt cap only bounds
/// guessing against a single issued code; without a limit here an attacker could request codes for
/// many addresses and guess across all of them. Raising <see cref="PermitLimit"/> weakens that.
/// </remarks>
public sealed class LoginCodeVerifyRateLimitOptions
{
    /// <summary>Configuration section these options bind to.</summary>
    public const string SectionKey = "RateLimit:LoginCodeVerify";

    /// <summary>Attempts allowed per <see cref="WindowSeconds"/> window per client IP. Defaults to 10.</summary>
    [Range(1, 10_000)]
    public int PermitLimit { get; init; } = 10;

    /// <summary>Length of the fixed window in seconds. Defaults to 60.</summary>
    [Range(1, 3600)]
    public int WindowSeconds { get; init; } = 60;

    /// <summary>Requests queued once the limit is hit. Defaults to 0 (reject immediately).</summary>
    [Range(0, 1000)]
    public int QueueLimit { get; init; }
}
