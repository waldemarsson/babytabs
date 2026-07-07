namespace BabyTabs.Domain.Auth;

/// <summary>An account identified solely by email; no password (magic-link only).</summary>
public sealed record User
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>Normalized (lower-cased, trimmed) email; unique per account.</summary>
    public required string Email { get; init; }

    /// <summary>
    /// Optional display name collected after first login. Mutable so onboarding can set it after
    /// account creation.
    /// </summary>
    public string? Name { get; set; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;

    /// <summary>
    /// Preferred UI language (BCP-47-ish locale code, e.g. <c>"en"</c>). Defaults to <c>"en"</c>
    /// and is mutable so the Account settings screen can update it.
    /// </summary>
    public string Language { get; set; } = "en";

    /// <summary>
    /// Preferred IANA timezone name (e.g. <c>"Europe/Stockholm"</c>). Defaults to <c>"UTC"</c>
    /// and is mutable so the Account settings screen can update it.
    /// </summary>
    public string Timezone { get; set; } = "UTC";
}
