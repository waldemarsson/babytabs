namespace BabyTabs.Domain.Auth;

using BabyTabs.Domain.Common;

/// <summary>Issues and validates single-use login codes.</summary>
public interface ILoginCodeService
{
    /// <summary>
    /// Finds the user by (normalized) email, creating an account if none exists yet, then issues a
    /// fresh raw code for it, replacing any outstanding one. Returns the raw code — the caller
    /// decides how to deliver it.
    /// </summary>
    public Task<string> IssueCodeAsync(string email, CancellationToken cancellationToken = default);

    /// <summary>
    /// Validates a raw code against the outstanding code for that email and marks it consumed so
    /// it cannot be replayed. Codes are matched per-user rather than globally, since six digits
    /// are not unique across accounts.
    /// </summary>
    /// <returns>
    /// The associated user, or an <see cref="UnauthorizedException"/> when the email is unknown or
    /// the code is wrong, expired, already used, or has exhausted its attempts. Every failure
    /// yields the same error, so neither the caller nor a client can tell them apart.
    /// </returns>
    public Task<Result<User>> ConsumeCodeAsync(
        string email,
        string code,
        CancellationToken cancellationToken = default);
}
