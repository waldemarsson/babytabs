namespace BabyTabs.Domain.Tests;

using BabyTabs.Domain.Auth;

/// <summary>Unit tests for <see cref="MagicLinkToken"/> expiry/consumption logic.</summary>
public class MagicLinkTokenTests
{
    private static readonly DateTimeOffset Now = new(2026, 1, 1, 12, 0, 0, TimeSpan.Zero);

    /// <summary>A token is not expired before its expiry instant.</summary>
    [Fact]
    public void IsExpired_Should_BeFalse_When_BeforeExpiry()
    {
        var token = NewToken(expiresAt: Now.AddMinutes(5));

        Assert.False(token.IsExpired(Now));
    }

    /// <summary>A token is expired at and after its expiry instant.</summary>
    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    public void IsExpired_Should_BeTrue_When_AtOrAfterExpiry(int minutesPast)
    {
        var token = NewToken(expiresAt: Now);

        Assert.True(token.IsExpired(Now.AddMinutes(minutesPast)));
    }

    /// <summary>A token with no consumed timestamp is not consumed.</summary>
    [Fact]
    public void IsConsumed_Should_BeFalse_When_ConsumedAtNull()
    {
        var token = NewToken(expiresAt: Now.AddMinutes(5));

        Assert.False(token.IsConsumed);
    }

    /// <summary>A token with a consumed timestamp is consumed.</summary>
    [Fact]
    public void IsConsumed_Should_BeTrue_When_ConsumedAtSet()
    {
        var token = NewToken(expiresAt: Now.AddMinutes(5));
        token.ConsumedAt = Now;

        Assert.True(token.IsConsumed);
    }

    private static MagicLinkToken NewToken(DateTimeOffset expiresAt) => new()
    {
        UserId = Guid.NewGuid(),
        TokenHash = "hash",
        ExpiresAt = expiresAt,
    };
}
