namespace BabyTabs.Domain.Auth;

using BabyTabs.Domain.Common;

/// <summary>Issues and validates single-use magic-link login tokens.</summary>
public interface IMagicLinkTokenService
{
    /// <summary>
    /// Finds the user by (normalized) email, creating an account if none exists yet, then issues
    /// a fresh raw token for it. Returns the raw token — the caller decides how to deliver it.
    /// </summary>
    public Task<string> IssueTokenAsync(string email, CancellationToken cancellationToken = default);

    /// <summary>
    /// Validates a raw token (must exist, be unexpired, and unconsumed) and marks it consumed so
    /// it cannot be replayed. Returns the associated user, or an <see cref="ErrorCode.Unauthorized"/>
    /// error when the token is invalid/expired/already used.
    /// </summary>
    public Task<Result<User>> ConsumeTokenAsync(string rawToken, CancellationToken cancellationToken = default);
}
