namespace BabyTabs.Infrastructure.Auth;

using System.Security.Cryptography;
using System.Text;
using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Common;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;

/// <summary>
/// EF Core-backed <see cref="IMagicLinkTokenService"/>: issues and validates single-use
/// magic-link login tokens against <see cref="AppDbContext"/>. Raw tokens are cryptographically
/// random and only ever exist client-side and in transit; the DB stores just their SHA-256 hash,
/// so no one who reads the DB can log in as a user.
/// </summary>
internal sealed class EfMagicLinkTokenService(
    AppDbContext db,
    TimeProvider timeProvider,
    IOptions<MagicLinkOptions> options) : IMagicLinkTokenService
{
    private readonly TimeSpan _tokenLifetime = options.Value.TokenLifetime;

    /// <inheritdoc />
    public async Task<string> IssueTokenAsync(string email, CancellationToken cancellationToken = default)
    {
        var normalizedEmail = Normalize(email);
        var rawToken = GenerateRawToken();
        var now = timeProvider.GetUtcNow();

        // Wrap the delete-prior-tokens + insert-new-token steps in a single transaction (via the
        // retry-aware execution strategy, since the DbContext is configured with
        // EnableRetryOnFailure) so a concurrent issuance for the same user can't observe a state
        // where both the old and new token are briefly live.
        var strategy = db.Database.CreateExecutionStrategy();
        await strategy.ExecuteAsync(async () =>
        {
            await using var transaction = await db.Database.BeginTransactionAsync(cancellationToken);

            var user = await db.Users.SingleOrDefaultAsync(u => u.Email == normalizedEmail, cancellationToken);
            if (user is null)
            {
                user = new User { Email = normalizedEmail };
                _ = db.Users.Add(user);
            }

            _ = await db.MagicLinkTokens
                .Where(token => token.UserId == user.Id && token.ConsumedAt == null)
                .ExecuteDeleteAsync(cancellationToken);

            _ = db.MagicLinkTokens.Add(new MagicLinkToken
            {
                UserId = user.Id,
                User = user,
                TokenHash = Hash(rawToken),
                ExpiresAt = now + _tokenLifetime,
                CreatedAt = now
            });

            _ = await db.SaveChangesAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
        });

        return rawToken;
    }

    /// <inheritdoc />
    public async Task<Result<User>> ConsumeTokenAsync(string rawToken, CancellationToken cancellationToken = default)
    {
        var tokenHash = Hash(rawToken);
        var token = await db.MagicLinkTokens
            .Include(t => t.User)
            .SingleOrDefaultAsync(t => t.TokenHash == tokenHash, cancellationToken);

        var now = timeProvider.GetUtcNow();
        if (token is null || token.IsConsumed || token.IsExpired(now))
        {
            return new UnauthorizedException("The login link is invalid or has expired.");
        }

        token.ConsumedAt = now;
        _ = await db.SaveChangesAsync(cancellationToken);

        return token.User!;
    }

    private static string Normalize(string email) => email.Trim().ToLowerInvariant();

    private static string GenerateRawToken() => Base64UrlEncode(RandomNumberGenerator.GetBytes(32));

    private static string Hash(string rawToken)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(rawToken));
        return Convert.ToHexString(bytes);
    }

    private static string Base64UrlEncode(byte[] bytes) =>
        Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');
}
