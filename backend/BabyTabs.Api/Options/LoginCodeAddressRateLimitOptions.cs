namespace BabyTabs.Api.Options;

using System.ComponentModel.DataAnnotations;

/// <summary>
/// Tunable settings for the per-address login-code request limiter, bound from the
/// <c>RateLimit:LoginCodeAddress</c> config section.
/// </summary>
/// <remarks>
/// This limiter protects a mailbox, not the service. The per-IP limiter caps how fast one client
/// can ask; nothing without this caps how much mail a single address can be sent, since an
/// attacker with many source addresses gets a fresh per-IP budget from each one. The window is
/// deliberately long — minutes, not seconds — because the harm being bounded is a flooded inbox
/// and a burnt sending reputation, both of which accumulate over hours.
/// </remarks>
public sealed class LoginCodeAddressRateLimitOptions
{
    /// <summary>Configuration section these options bind to.</summary>
    public const string SectionKey = "RateLimit:LoginCodeAddress";

    /// <summary>
    /// Codes that may be sent to one address per <see cref="WindowSeconds"/> window. Defaults to 5
    /// — enough for a first request plus several "send a new code" presses, while capping a flood
    /// at 20 messages an hour to any one mailbox.
    /// </summary>
    [Range(1, 10_000)]
    public int PermitLimit { get; init; } = 5;

    /// <summary>Length of the fixed window in seconds. Defaults to 900 (15 minutes).</summary>
    [Range(1, 86_400)]
    public int WindowSeconds { get; init; } = 900;
}
