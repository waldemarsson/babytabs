namespace BabyTabs.Domain.Auth;

/// <summary>
/// A single-use, time-limited login token sent (for MVP: displayed) to the user's email.
/// Only the SHA-256 hash of the raw token is persisted so a DB leak can't be used to log in.
/// </summary>
public sealed record MagicLinkToken
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>Owning user's id.</summary>
    public required Guid UserId { get; init; }

    /// <summary>Owning user; navigation property.</summary>
    public User? User { get; init; }

    /// <summary>SHA-256 hash (hex) of the raw, cryptographically-random token.</summary>
    public required string TokenHash { get; init; }

    /// <summary>UTC instant after which the token is no longer valid.</summary>
    public DateTimeOffset ExpiresAt { get; init; }

    /// <summary>
    /// Set when the token has been successfully exchanged; null while still valid. The one field
    /// genuinely mutated after creation (marking consumption), so it keeps a regular setter.
    /// </summary>
    public DateTimeOffset? ConsumedAt { get; set; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;

    /// <summary>True once <paramref name="now"/> reaches or passes <see cref="ExpiresAt"/>.</summary>
    public bool IsExpired(DateTimeOffset now) => now >= ExpiresAt;

    /// <summary>True once the token has been exchanged and can no longer be replayed.</summary>
    public bool IsConsumed => ConsumedAt is not null;
}
