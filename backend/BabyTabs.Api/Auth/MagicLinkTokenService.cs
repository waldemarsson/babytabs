namespace BabyTabs.Api.Auth;

using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;

/// <summary>
/// Issues and validates single-use magic-link login tokens.
/// Raw tokens are cryptographically random and only ever exist client-side and in transit;
/// the DB stores just their SHA-256 hash, so no one who reads the DB can log in as a user.
/// </summary>
public class MagicLinkTokenService(AppDbContext db, TimeProvider timeProvider)
{
    private static readonly TimeSpan TokenLifetime = TimeSpan.FromMinutes(15);

    /// <summary>Finds the user by (normalized) email, creating an account if none exists yet,
    /// then issues a fresh raw token for it. Returns the raw token — caller decides how to
    /// deliver it (MVP: return to the client to display; later: email it).</summary>
    public async Task<string> IssueTokenAsync(string email, CancellationToken cancellationToken = default)
    {
        var normalizedEmail = Normalize(email);

        var user = await db.Users.SingleOrDefaultAsync(u => u.Email == normalizedEmail, cancellationToken);
        if (user is null)
        {
            user = new User { Email = normalizedEmail };
            _ = db.Users.Add(user);
        }

        var rawToken = GenerateRawToken();
        var now = timeProvider.GetUtcNow();

        _ = db.MagicLinkTokens.Add(new MagicLinkToken
        {
            UserId = user.Id,
            User = user,
            TokenHash = Hash(rawToken),
            ExpiresAt = now + TokenLifetime,
            CreatedAt = now,
        });

        _ = await db.SaveChangesAsync(cancellationToken);

        return rawToken;
    }

    /// <summary>Validates a raw token: must exist, be unexpired, and unconsumed. Marks it
    /// consumed on success so it cannot be replayed. Returns the associated user, or null if
    /// the token is invalid/expired/already used.</summary>
    public async Task<User?> ConsumeTokenAsync(string rawToken, CancellationToken cancellationToken = default)
    {
        var tokenHash = Hash(rawToken);
        var token = await db.MagicLinkTokens
            .Include(t => t.User)
            .SingleOrDefaultAsync(t => t.TokenHash == tokenHash, cancellationToken);

        var now = timeProvider.GetUtcNow();
        if (token is null || token.IsConsumed || token.IsExpired(now))
        {
            return null;
        }

        token.ConsumedAt = now;
        _ = await db.SaveChangesAsync(cancellationToken);

        return token.User;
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
