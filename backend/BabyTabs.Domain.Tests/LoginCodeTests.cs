namespace BabyTabs.Domain.Tests;

using BabyTabs.Domain.Auth;

/// <summary>Unit tests for <see cref="LoginCode"/> expiry, consumption, and attempt-cap logic.</summary>
public class LoginCodeTests
{
    private static readonly DateTimeOffset Now = new(2026, 1, 1, 12, 0, 0, TimeSpan.Zero);

    /// <summary>A code is not expired before its expiry instant.</summary>
    [Fact]
    public void IsExpired_Should_BeFalse_When_BeforeExpiry()
    {
        var code = NewCode(expiresAt: Now.AddMinutes(5));

        Assert.False(code.IsExpired(Now));
    }

    /// <summary>A code is expired at and after its expiry instant.</summary>
    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    public void IsExpired_Should_BeTrue_When_AtOrAfterExpiry(int minutesPast)
    {
        var code = NewCode(expiresAt: Now);

        Assert.True(code.IsExpired(Now.AddMinutes(minutesPast)));
    }

    /// <summary>A code with no consumed timestamp is not consumed.</summary>
    [Fact]
    public void IsConsumed_Should_BeFalse_When_ConsumedAtNull()
    {
        var code = NewCode(expiresAt: Now.AddMinutes(5));

        Assert.False(code.IsConsumed);
    }

    /// <summary>A code with a consumed timestamp is consumed.</summary>
    [Fact]
    public void IsConsumed_Should_BeTrue_When_ConsumedAtSet()
    {
        var code = NewCode(expiresAt: Now.AddMinutes(5));
        code.ConsumedAt = Now;

        Assert.True(code.IsConsumed);
    }

    /// <summary>A freshly issued code has its full attempt budget.</summary>
    [Fact]
    public void HasAttemptsRemaining_Should_BeTrue_When_Unattempted()
    {
        var code = NewCode(expiresAt: Now.AddMinutes(5));

        Assert.True(code.HasAttemptsRemaining(maxAttempts: 5));
    }

    /// <summary>Attempts below the cap leave the code guessable.</summary>
    [Theory]
    [InlineData(1)]
    [InlineData(4)]
    public void HasAttemptsRemaining_Should_BeTrue_When_BelowCap(int attempts)
    {
        var code = NewCode(expiresAt: Now.AddMinutes(5));
        code.Attempts = attempts;

        Assert.True(code.HasAttemptsRemaining(maxAttempts: 5));
    }

    /// <summary>Reaching (or somehow passing) the cap retires the code.</summary>
    [Theory]
    [InlineData(5)]
    [InlineData(6)]
    public void HasAttemptsRemaining_Should_BeFalse_When_AtOrAboveCap(int attempts)
    {
        var code = NewCode(expiresAt: Now.AddMinutes(5));
        code.Attempts = attempts;

        Assert.False(code.HasAttemptsRemaining(maxAttempts: 5));
    }

    private static LoginCode NewCode(DateTimeOffset expiresAt) => new()
    {
        UserId = Guid.NewGuid(),
        CodeHash = "hash",
        ExpiresAt = expiresAt
    };
}
