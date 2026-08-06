namespace BabyTabs.Infrastructure.Auth;

using System.ComponentModel.DataAnnotations;

/// <summary>Tunable settings for login-code issuance, bound from the <c>LoginCode</c> config section.</summary>
public sealed class LoginCodeOptions
{
    /// <summary>Configuration section these options bind to.</summary>
    public const string SectionKey = "LoginCode";

    /// <summary>How long an issued code stays valid before it expires. Defaults to 15 minutes.</summary>
    [Range(typeof(TimeSpan), "00:01:00", "24:00:00")]
    public TimeSpan CodeLifetime { get; init; } = TimeSpan.FromMinutes(15);

    /// <summary>
    /// Failed verification attempts a single code tolerates before it is retired. Defaults to 5,
    /// which exposes 5 of the 10^6 possible codes per issuance. Raising this materially weakens a
    /// six-digit secret — the ceiling is deliberately low.
    /// </summary>
    [Range(1, 10)]
    public int MaxAttempts { get; init; } = 5;
}
