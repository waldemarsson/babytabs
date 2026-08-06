namespace BabyTabs.Infrastructure.Tests;

using BabyTabs.Domain.Email;
using BabyTabs.Infrastructure;
using BabyTabs.Infrastructure.Email;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

/// <summary>
/// Which sender gets registered is a security decision, not a convenience: with a key present the
/// log-only sender must be unreachable, because it writes a live credential to the log.
/// </summary>
public class EmailSenderRegistrationTests
{
    /// <summary>No API key selects the log-only sender, so local dev and tests need no secret.</summary>
    [Fact]
    public void AddInfrastructure_Should_RegisterLoggingSender_When_NoApiKey()
    {
        using var provider = BuildProvider([]);

        _ = Assert.IsType<LoggingEmailSender>(provider.GetRequiredService<IEmailSender>());
    }

    /// <summary>A blank key is the same as no key, not a half-configured provider.</summary>
    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void AddInfrastructure_Should_RegisterLoggingSender_When_ApiKeyIsBlank(string apiKey)
    {
        using var provider = BuildProvider(new Dictionary<string, string?>
        {
            ["Email:ApiKey"] = apiKey
        });

        _ = Assert.IsType<LoggingEmailSender>(provider.GetRequiredService<IEmailSender>());
    }

    /// <summary>A configured key selects the real transport.</summary>
    [Fact]
    public void AddInfrastructure_Should_RegisterResendSender_When_ApiKeyIsPresent()
    {
        using var provider = BuildProvider(new Dictionary<string, string?>
        {
            ["Email:ApiKey"] = "re_test_key",
            ["Email:FromAddress"] = "noreply@baby.example.com"
        });

        _ = Assert.IsType<ResendEmailSender>(provider.GetRequiredService<IEmailSender>());
    }

    /// <summary>
    /// A key without a sender address fails validation at startup rather than at the first send —
    /// Resend would reject every message, and a boot failure is far easier to diagnose.
    /// </summary>
    [Fact]
    public void EmailOptions_Should_FailValidation_When_ApiKeySetWithoutFromAddress()
    {
        using var provider = BuildProvider(new Dictionary<string, string?>
        {
            ["Email:ApiKey"] = "re_test_key"
        });

        _ = Assert.Throws<Microsoft.Extensions.Options.OptionsValidationException>(
            () => provider.GetRequiredService<Microsoft.Extensions.Options.IOptions<EmailOptions>>().Value);
    }

    private static ServiceProvider BuildProvider(Dictionary<string, string?> settings)
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>(settings)
            {
                // AddInfrastructure wires the DbContext; a connection string is enough to register
                // it, and nothing in these tests opens a connection.
                ["ConnectionStrings:Default"] = "Host=localhost;Database=none"
            })
            .Build();

        var services = new ServiceCollection();
        _ = services.AddLogging();
        _ = services.AddInfrastructure(configuration);

        return services.BuildServiceProvider();
    }
}
