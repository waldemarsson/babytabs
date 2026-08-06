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
using Testcontainers.PostgreSql;

/// <summary>
/// Spins up a real Postgres (via Testcontainers) and points the app at it, so auth integration
/// tests exercise the real EF Core + Npgsql path (migrations included) rather than a fake.
/// Exposes a <see cref="FakeTimeProvider"/> so tests can deterministically expire tokens.
/// </summary>
public class AuthApiFactory : WebApplicationFactory<Program>, IAsyncLifetime
{
    private readonly PostgreSqlContainer _container = new PostgreSqlBuilder("postgres:16-alpine")
        .Build();

    /// <summary>
    /// Client-side mirror of the API's <c>AddHttpJsonOptions</c> enum converter registration
    /// (see <c>ServiceCollectionExtensions</c>). <c>HttpContent.ReadFromJsonAsync&lt;T&gt;()</c>
    /// doesn't know about the server's configured options by default, so any test deserializing
    /// a response containing an enum (e.g. <c>AvatarColor</c>, <c>EventType</c>) must pass this
    /// explicitly or the read throws a <see cref="JsonException"/>.
    /// </summary>
    public static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        Converters = { new JsonStringEnumConverter(JsonNamingPolicy.CamelCase) }
    };

    public FakeTimeProvider TimeProvider { get; } = new(DateTimeOffset.UtcNow);

    /// <summary>
    /// Connection string of the Testcontainers Postgres backing this factory. Lets tests boot a
    /// second, independent host pointed at the same database (e.g. to prove state persisted by
    /// one host instance -- like Data Protection keys -- is visible to another).
    /// </summary>
    public string ConnectionString => _container.GetConnectionString();

    /// <summary>Captures the login codes the app "sends", so tests can read them back.</summary>
    public CapturingEmailSender Emails { get; } = new();

    /// <summary>
    /// Login-code request rate-limit permit ceiling. Defaults high so the shared client IP doesn't
    /// get throttled across the suite; the dedicated rate-limit test lowers it.
    /// </summary>
    protected virtual int LoginCodeRequestPermitLimit => 10_000;

    /// <summary>
    /// Login-code verification permit ceiling. Same reasoning as the request-side ceiling: nearly
    /// every test in the suite signs in, and the production default of 10/minute would throttle
    /// them against each other.
    /// </summary>
    protected virtual int LoginCodeVerifyPermitLimit => 10_000;

    /// <summary>
    /// Codes allowed per address per window. Defaults high because several tests request two or
    /// three codes for the same address on purpose; the dedicated test lowers it.
    /// </summary>
    protected virtual int LoginCodeAddressPermitLimit => 10_000;

    public async ValueTask InitializeAsync() => await _container.StartAsync();

    public override async ValueTask DisposeAsync()
    {
        await _container.DisposeAsync();
        await base.DisposeAsync();
        GC.SuppressFinalize(this);
    }

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        // Force Development so the auth cookie's SecurePolicy relaxes to SameAsRequest and the
        // test client (plain http) can round-trip the session cookie.
        _ = builder.UseEnvironment("Development");

        _ = builder.ConfigureAppConfiguration((context, config) =>
            _ = config.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["ConnectionStrings:Default"] = _container.GetConnectionString(),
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

            // Every sign-in in the suite reads its code from here. No Email:ApiKey is configured,
            // so the app would otherwise resolve LoggingEmailSender and the code would only exist
            // in log output.
            _ = services.RemoveAll<IEmailSender>();
            _ = services.AddSingleton<IEmailSender>(Emails);
        });
    }
}

/// <summary>
/// Records outbound mail instead of sending it, and hands tests the login code back. The database
/// stores only a hash and the API returns nothing, so this is the only route from a code request
/// to the code itself — exactly the position a real user is in.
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
