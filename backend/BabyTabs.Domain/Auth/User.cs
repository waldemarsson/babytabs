namespace BabyTabs.Domain.Auth;

/// <summary>An account identified solely by email; no password (magic-link only).</summary>
public sealed record User
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>Normalized (lower-cased, trimmed) email; unique per account.</summary>
    public required string Email { get; init; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;
}
