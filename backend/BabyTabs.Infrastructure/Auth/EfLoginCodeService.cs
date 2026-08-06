namespace BabyTabs.Infrastructure.Auth;

using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using BabyTabs.Domain.Auth;
using BabyTabs.Domain.Common;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;

/// <summary>
/// EF Core-backed <see cref="ILoginCodeService"/>: issues and validates single-use login codes
/// against <see cref="AppDbContext"/>. The DB stores only the SHA-256 hash of a code, but at six
/// digits that hash is not a real barrier (see <see cref="LoginCode"/>) — expiry, single use, and
/// the attempt cap are what bound guessing, so each is enforced here in a way that survives
/// concurrent requests.
/// </summary>
internal sealed class EfLoginCodeService(
    AppDbContext db,
    TimeProvider timeProvider,
    IOptions<LoginCodeOptions> options) : ILoginCodeService
{
    private readonly TimeSpan _codeLifetime = options.Value.CodeLifetime;
    private readonly int _maxAttempts = options.Value.MaxAttempts;

    /// <inheritdoc />
    public async Task<string> IssueCodeAsync(string email, CancellationToken cancellationToken = default)
    {
        var normalizedEmail = EmailAddress.Normalize(email);
        var rawCode = GenerateRawCode();
        var now = timeProvider.GetUtcNow();

        // Wrap the delete-prior-codes + insert-new-code steps in a single transaction (via the
        // retry-aware execution strategy, since the DbContext is configured with
        // EnableRetryOnFailure) so a concurrent issuance for the same user can't observe a state
        // where both the old and new code are briefly live.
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

            _ = await db.LoginCodes
                .Where(code => code.UserId == user.Id && code.ConsumedAt == null)
                .ExecuteDeleteAsync(cancellationToken);

            _ = db.LoginCodes.Add(new LoginCode
            {
                UserId = user.Id,
                User = user,
                CodeHash = Hash(rawCode),
                ExpiresAt = now + _codeLifetime,
                CreatedAt = now
            });

            _ = await db.SaveChangesAsync(cancellationToken);
            await transaction.CommitAsync(cancellationToken);
        });

        return rawCode;
    }

    /// <inheritdoc />
    public async Task<Result<User>> ConsumeCodeAsync(
        string email,
        string code,
        CancellationToken cancellationToken = default)
    {
        var normalizedEmail = EmailAddress.Normalize(email);
        var now = timeProvider.GetUtcNow();

        // Matched per-user: six digits are not unique across accounts, so a global hash lookup
        // would authenticate whoever happened to hold the same digits. Issuance leaves at most one
        // unconsumed code per user; the ordering is belt-and-braces.
        var loginCode = await db.LoginCodes
            .Include(c => c.User)
            .Where(c => c.User!.Email == normalizedEmail && c.ConsumedAt == null)
            .OrderByDescending(c => c.CreatedAt)
            .FirstOrDefaultAsync(cancellationToken);

        if (loginCode is null || loginCode.IsExpired(now) || !loginCode.HasAttemptsRemaining(_maxAttempts))
        {
            return InvalidCode();
        }

        if (!string.Equals(loginCode.CodeHash, Hash(code), StringComparison.Ordinal))
        {
            // Increment in the database rather than on the tracked entity: concurrent guesses
            // would otherwise each read the same count and write back the same value, letting an
            // attacker spend far more than MaxAttempts by simply firing requests in parallel.
            _ = await db.LoginCodes
                .Where(c => c.Id == loginCode.Id)
                .ExecuteUpdateAsync(
                    setters => setters.SetProperty(c => c.Attempts, c => c.Attempts + 1),
                    cancellationToken);

            return InvalidCode();
        }

        // Guard on ConsumedAt inside the UPDATE so exactly one of two racing requests carrying the
        // same correct code wins; the loser sees zero rows affected and is rejected like any other
        // replay.
        var consumed = await db.LoginCodes
            .Where(c => c.Id == loginCode.Id && c.ConsumedAt == null)
            .ExecuteUpdateAsync(
                setters => setters.SetProperty(c => c.ConsumedAt, now),
                cancellationToken);

        return consumed == 0 ? InvalidCode() : loginCode.User!;
    }

    // One message for every failure — wrong code, unknown email, expired, replayed, or attempts
    // exhausted. Distinguishing them would tell an attacker which addresses have accounts and
    // which codes are still live.
    private static UnauthorizedException InvalidCode() =>
        new("The login code is invalid or has expired.");

    // Uniform over the full six-digit space (RandomNumberGenerator.GetInt32 rejects biased
    // samples rather than taking a modulus), and formatted so codes below 100000 keep their
    // leading zeros instead of arriving as a shorter string the user can't reproduce.
    private static string GenerateRawCode() =>
        RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6", CultureInfo.InvariantCulture);

    private static string Hash(string rawCode)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(rawCode.Trim()));
        return Convert.ToHexString(bytes);
    }
}
