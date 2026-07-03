namespace BabyTabs.Infrastructure.Auth;

using System.ComponentModel.DataAnnotations;

/// <summary>Tunable settings for magic-link issuance, bound from the <c>MagicLink</c> config section.</summary>
public sealed class MagicLinkOptions
{
    /// <summary>Configuration section these options bind to.</summary>
    public const string SectionKey = "MagicLink";

    /// <summary>How long an issued token stays valid before it expires. Defaults to 15 minutes.</summary>
    [Range(typeof(TimeSpan), "00:01:00", "24:00:00")]
    public TimeSpan TokenLifetime { get; init; } = TimeSpan.FromMinutes(15);
}
