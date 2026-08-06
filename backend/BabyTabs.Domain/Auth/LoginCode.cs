namespace BabyTabs.Domain.Auth;

/// <summary>
/// A single-use, time-limited login code emailed to the user. Only the SHA-256 hash of the raw
/// code is persisted.
/// </summary>
/// <remarks>
/// Unlike the 256-bit token this replaced, a six-digit code carries ~20 bits of entropy, so its
/// hash is not a meaningful barrier to anyone who can read the database — the whole keyspace
/// enumerates in microseconds, and the matching address sits in <c>Users</c>. That trade was made
/// knowingly (see the trail spec); the controls that actually bound the risk are the short
/// lifetime, single use, and the <see cref="Attempts"/> cap — all three are load-bearing.
/// </remarks>
public sealed record LoginCode
{
    /// <summary>Surrogate primary key.</summary>
    public Guid Id { get; init; } = Guid.NewGuid();

    /// <summary>Owning user's id.</summary>
    public required Guid UserId { get; init; }

    /// <summary>Owning user; navigation property.</summary>
    public User? User { get; init; }

    /// <summary>SHA-256 hash (hex) of the raw six-digit code.</summary>
    public required string CodeHash { get; init; }

    /// <summary>UTC instant after which the code is no longer valid.</summary>
    public DateTimeOffset ExpiresAt { get; init; }

    /// <summary>
    /// Set when the code has been successfully exchanged; null while still valid. Mutated after
    /// creation (marking consumption), so it keeps a regular setter.
    /// </summary>
    public DateTimeOffset? ConsumedAt { get; set; }

    /// <summary>
    /// Count of failed verification attempts against this code. Mutated after creation (once per
    /// wrong guess), so it keeps a regular setter; guessing past the cap burns the code.
    /// </summary>
    public int Attempts { get; set; }

    /// <summary>UTC creation timestamp.</summary>
    public DateTimeOffset CreatedAt { get; init; } = DateTimeOffset.UtcNow;

    /// <summary>True once <paramref name="now"/> reaches or passes <see cref="ExpiresAt"/>.</summary>
    public bool IsExpired(DateTimeOffset now) => now >= ExpiresAt;

    /// <summary>True once the code has been exchanged and can no longer be replayed.</summary>
    public bool IsConsumed => ConsumedAt is not null;

    /// <summary>
    /// True while this code may still be guessed against. Turns false on the
    /// <paramref name="maxAttempts"/>th failure, retiring the code even though it has neither
    /// expired nor been consumed.
    /// </summary>
    /// <param name="maxAttempts">The configured ceiling on failed attempts.</param>
    public bool HasAttemptsRemaining(int maxAttempts) => Attempts < maxAttempts;
}
