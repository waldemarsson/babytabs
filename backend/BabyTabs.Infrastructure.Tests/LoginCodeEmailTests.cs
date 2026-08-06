namespace BabyTabs.Infrastructure.Tests;

using BabyTabs.Infrastructure.Email;

/// <summary>Unit tests for the login-code email copy.</summary>
public class LoginCodeEmailTests
{
    private static readonly TimeSpan Lifetime = TimeSpan.FromMinutes(15);

    /// <summary>
    /// iOS offers a one-time code as a keyboard suggestion only when the mail matches its expected
    /// phrasing. Reword this sentence and autofill silently disappears, with nothing failing — so
    /// the shape is pinned here.
    /// </summary>
    [Fact]
    public void Build_Should_LeadWithTheAutofillPhrasing()
    {
        var message = LoginCodeEmail.Build("someone@example.com", "432918", Lifetime);

        Assert.StartsWith("432918 is your BabyTabs sign-in code.", message.TextBody, StringComparison.Ordinal);
    }

    /// <summary>The code is emailed, not linked — a link would sign in the wrong browser context.</summary>
    [Fact]
    public void Build_Should_ContainNoUrl()
    {
        var message = LoginCodeEmail.Build("someone@example.com", "432918", Lifetime);

        Assert.DoesNotContain("http", message.TextBody, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("http", message.HtmlBody, StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>The stated expiry follows configuration rather than a hardcoded 15 minutes.</summary>
    [Theory]
    [InlineData(5, "5 minutes")]
    [InlineData(15, "15 minutes")]
    public void Build_Should_StateTheConfiguredLifetime(int minutes, string expected)
    {
        var message = LoginCodeEmail.Build("someone@example.com", "432918", TimeSpan.FromMinutes(minutes));

        Assert.Contains(expected, message.TextBody, StringComparison.Ordinal);
        Assert.Contains(expected, message.HtmlBody, StringComparison.Ordinal);
    }

    /// <summary>Requesting again invalidates the previous code, so the copy has to say which works.</summary>
    [Fact]
    public void Build_Should_SayTheNewestCodeWins()
    {
        var message = LoginCodeEmail.Build("someone@example.com", "432918", Lifetime);

        Assert.Contains("only the newest one works", message.TextBody, StringComparison.Ordinal);
    }

    /// <summary>Codes below 100000 keep their leading zeros through rendering.</summary>
    [Fact]
    public void Build_Should_PreserveLeadingZeros()
    {
        var message = LoginCodeEmail.Build("someone@example.com", "042918", Lifetime);

        Assert.Contains("042918", message.TextBody, StringComparison.Ordinal);
        Assert.Contains("042918", message.HtmlBody, StringComparison.Ordinal);
    }

    /// <summary>The message is addressed to the requested recipient.</summary>
    [Fact]
    public void Build_Should_AddressTheRecipient()
    {
        var message = LoginCodeEmail.Build("someone@example.com", "432918", Lifetime);

        Assert.Equal("someone@example.com", message.To);
        Assert.Equal(LoginCodeEmail.Subject, message.Subject);
    }

    /// <summary>The subject omits the code: lock-screen previews are shoulder-surfable.</summary>
    [Fact]
    public void Subject_Should_NotContainACode() => Assert.DoesNotMatch(@"\d", LoginCodeEmail.Subject);
}
