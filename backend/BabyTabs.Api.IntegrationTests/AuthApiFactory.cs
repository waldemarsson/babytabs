namespace BabyTabs.Api.IntegrationTests;

using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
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

    /// <summary>
    /// Magic-link rate-limit permit ceiling. Defaults high so the shared client IP doesn't get
    /// throttled across the suite; the dedicated rate-limit test lowers it.
    /// </summary>
    protected virtual int MagicLinkPermitLimit => 10_000;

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
                ["RateLimit:MagicLink:PermitLimit"] = MagicLinkPermitLimit.ToString(System.Globalization.CultureInfo.InvariantCulture)
            }));

        _ = builder.ConfigureTestServices(services =>
            _ = services.AddSingleton<TimeProvider>(TimeProvider));
    }
}
