namespace BabyTabs.Api.Tests;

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
    private readonly PostgreSqlContainer _container = new PostgreSqlBuilder()
        .WithImage("postgres:16-alpine")
        .Build();

    public FakeTimeProvider TimeProvider { get; } = new(DateTimeOffset.UtcNow);

    public async Task InitializeAsync() => await _container.StartAsync();

    async Task IAsyncLifetime.DisposeAsync() => await _container.DisposeAsync();

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        _ = builder.ConfigureAppConfiguration((context, config) =>
            _ = config.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["ConnectionStrings:Default"] = _container.GetConnectionString(),
            }));

        _ = builder.ConfigureTestServices(services =>
            _ = services.AddSingleton<TimeProvider>(TimeProvider));
    }
}
