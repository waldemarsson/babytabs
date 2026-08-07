namespace BabyTabs.Api.Auth;

using System.Threading.RateLimiting;
using BabyTabs.Api.Options;
using BabyTabs.Domain.Auth;
using Microsoft.Extensions.Options;

/// <summary>
/// Caps how often a login code can be sent to one address, whoever asks for it.
/// </summary>
/// <remarks>
/// <para>
/// Not a rate-limiting middleware policy, because the address it partitions on is in the request
/// body: a policy's partitioner runs before model binding, so keying on it there would mean
/// buffering and parsing the body twice. It is applied inside the endpoint instead, after the
/// address has been validated and before any mail is sent.
/// </para>
/// <para>
/// State is per instance and in memory, so it resets on restart and would allow N times the
/// configured permits if the app were ever scaled past one container. That is the same limitation
/// the per-IP limiters already carry, and it still turns an unbounded flood into a bounded one; a
/// shared store is the fix if this ever needs to be exact.
/// </para>
/// </remarks>
internal sealed class LoginCodeAddressLimiter : IDisposable
{
    private readonly PartitionedRateLimiter<string> _limiter;

    public LoginCodeAddressLimiter(IOptions<LoginCodeAddressRateLimitOptions> options)
    {
        var limits = options.Value;

        // Idle partitions are reclaimed by the limiter's own timer, so an attacker cycling through
        // addresses grows this for a window rather than forever.
        _limiter = PartitionedRateLimiter.Create<string, string>(address =>
            RateLimitPartition.GetFixedWindowLimiter(
                partitionKey: address,
                factory: _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = limits.PermitLimit,
                    Window = TimeSpan.FromSeconds(limits.WindowSeconds),
                    QueueLimit = 0
                }));
    }

    /// <summary>
    /// Takes a permit for <paramref name="email"/>, returning false once the address is over its
    /// budget. Counted whether or not an account exists, so the answer reveals nothing about which
    /// addresses are registered.
    /// </summary>
    public async ValueTask<bool> TryAcquireAsync(string email, CancellationToken cancellationToken = default)
    {
        using var lease = await _limiter.AcquireAsync(
            EmailAddress.Normalize(email),
            permitCount: 1,
            cancellationToken);

        return lease.IsAcquired;
    }

    public void Dispose() => _limiter.Dispose();
}
