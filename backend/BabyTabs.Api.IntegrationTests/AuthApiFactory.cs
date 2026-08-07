namespace BabyTabs.Api.IntegrationTests;

using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using BabyTabs.Domain.Email;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Time.Testing;

/// <summary>
/// Uses a file-backed SQLite database per fixture instance so auth integration tests exercise
/// the real EF Core + SQLite path (migrations included) rather than a fake.
/// Exposes a <see cref="FakeTimeProvider"/> so tests can deterministically expire tokens.
/// </summary>
public class AuthApiFactory : WebApplicationFactory<Program>, IAsyncLifetime
{
    private readonly string _dbPath = Path.Combine(
        Path.GetTempPath(),
        $"babytabs-test-{Guid.NewGuid():N}.db");

    /// <summary>
    /// Client-side mirror of the API's <c>AddHttpJsonOptions</c> enum converter registration.
    /// </summary>
    public static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        Converters = { new JsonStringEnumConverter(JsonNamingPolicy.CamelCase) }
    };

    public FakeTimeProvider TimeProvider { get; } = new(DateTimeOffset.UtcNow);

    /// <summary>
    /// Connection string of the SQLite database backing this factory. Lets tests boot a second,
    /// independent host pointed at the same database.
    /// </summary>
    public string ConnectionString => $"Data Source={_dbPath}";

    /// <summary>Captures the login codes the app "sends", so tests can read them back.</summary>
    public CapturingEmailSender Emails { get; } = new();

    /// <summary>
    /// Login-code request rate-limit permit ceiling. Defaults high so the shared client IP doesn't
    /// get throttled across the suite.
    /// </summary>
    protected virtual int LoginCodeRequestPermitLimit => 10_000;

    /// <summary>
    /// Login-code verification permit ceiling.
    /// </summary>
    protected virtual int LoginCodeVerifyPermitLimit => 10_000;

    /// <summary>
    /// Codes allowed per address per window.
    /// </summary>
    protected virtual int LoginCodeAddressPermitLimit => 10_000;

    public ValueTask InitializeAsync() => ValueTask.CompletedTask;

    public override async ValueTask DisposeAsync()
    {
        await base.DisposeAsync();

        // Clean up SQLite files
        foreach (var file in new[] { _dbPath, $"{_dbPath}-wal", $"{_dbPath}-shm" })
        {
            if (File.Exists(file))
            {
                File.Delete(file);
            }
        }

        GC.SuppressFinalize(this);
    }

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        // Force Development so the auth cookie's SecurePolicy relaxes to SameAsRequest.
        _ = builder.UseEnvironment("Development");

        _ = builder.ConfigureAppConfiguration((context, config) =>
            _ = config.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["ConnectionStrings:Default"] = ConnectionString,
                ["RateLimit:LoginCodeRequest:PermitLimit"] =
                    LoginCodeRequestPermitLimit.ToString(CultureInfo.InvariantCulture),
                ["RateLimit:LoginCodeVerify:PermitLimit"] =
                    LoginCodeVerifyPermitLimit.ToString(CultureInfo.InvariantCulture),
                ["RateLimit:LoginCodeAddress:PermitLimit"] =
                    LoginCodeAddressPermitLimit.ToString(CultureInfo.InvariantCulture)
            }));

        _ = builder.ConfigureTestServices(services =>
        {
            _ = services.AddSingleton<TimeProvider>(TimeProvider);

            _ = services.RemoveAll<IEmailSender>();
            _ = services.AddSingleton<IEmailSender>(Emails);
        });
    }
}

/// <summary>
/// Records outbound mail instead of sending it, and hands tests the login code back.
/// </summary>
public sealed partial class CapturingEmailSender : IEmailSender
{
    private readonly List<EmailMessage> _messages = [];
    private readonly Lock _gate = new();

    /// <summary>Every message sent so far, oldest first.</summary>
    public IReadOnlyList<EmailMessage> Messages
    {
        get
        {
            lock (_gate)
            {
                return [.. _messages];
            }
        }
    }

    /// <inheritdoc />
    public Task SendAsync(EmailMessage message, CancellationToken cancellationToken = default)
    {
        lock (_gate)
        {
            _messages.Add(message);
        }

        return Task.CompletedTask;
    }

    /// <summary>The most recent message sent to <paramref name="email"/>.</summary>
    public EmailMessage LastMessageTo(string email) =>
        Messages.LastOrDefault(m => string.Equals(m.To, email, StringComparison.OrdinalIgnoreCase))
        ?? throw new InvalidOperationException($"No email was sent to {email}.");

    /// <summary>The six-digit code from the most recent message sent to <paramref name="email"/>.</summary>
    public string LastCodeTo(string email)
    {
        var message = LastMessageTo(email);
        var match = CodePattern().Match(message.TextBody);
        return match.Success
            ? match.Value
            : throw new InvalidOperationException($"No six-digit code found in the email to {email}.");
    }

    [GeneratedRegex(@"\b\d{6}\b")]
    private static partial Regex CodePattern();
}
