namespace BabyTabs.Api.Auth;

/// <summary>
/// A single-use, time-limited login token sent (for MVP: displayed) to the user's email.
/// Only the SHA-256 hash of the raw token is persisted so a DB leak can't be used to log in.
/// </summary>
public class MagicLinkToken
{
    public Guid Id { get; set; } = Guid.NewGuid();

    public required Guid UserId { get; set; }

    public User? User { get; set; }

    /// <summary>SHA-256 hash (hex) of the raw, cryptographically-random token.</summary>
    public required string TokenHash { get; set; }

    public DateTimeOffset ExpiresAt { get; set; }

    /// <summary>Set when the token has been successfully exchanged; null while still valid.</summary>
    public DateTimeOffset? ConsumedAt { get; set; }

    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;

    public bool IsExpired(DateTimeOffset now) => now >= ExpiresAt;

    public bool IsConsumed => ConsumedAt is not null;
}
