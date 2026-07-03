namespace BabyTabs.Api.Auth;

/// <summary>An account identified solely by email; no password (magic-link only).</summary>
public class User
{
    public Guid Id { get; set; } = Guid.NewGuid();

    /// <summary>Normalized (lower-cased, trimmed) email; unique per account.</summary>
    public required string Email { get; set; }

    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
}
