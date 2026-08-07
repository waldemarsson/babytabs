namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;
using BabyTabs.Infrastructure.Persistence;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

/// <summary>
/// Verifies the Data Protection key ring is persisted to SQLite rather than kept per-container:
/// a cookie minted by one host instance must still authenticate against a second, independent
/// host instance backed by the same database.
/// </summary>
public class DataProtectionKeyPersistenceTests : IClassFixture<AuthApiFactory>
{
    private readonly AuthApiFactory _factory;

    public DataProtectionKeyPersistenceTests(AuthApiFactory factory) => _factory = factory;

    /// <summary>A cookie issued by one host is still valid on a second host sharing the same DB.</summary>
    [Fact]
    public async Task Me_Should_ReturnOk_When_CookieFromOneInstanceIsUsedOnAnotherInstance()
    {
        var email = $"dp-persist-{Guid.NewGuid()}@example.com";
        var firstClient = _factory.CreateClient();

        var verifyResponse = await firstClient.SignInAsync(_factory, email, TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, verifyResponse.StatusCode);

        var setCookie = verifyResponse.Headers
            .GetValues("Set-Cookie")
            .First(value => value.StartsWith("babytabs_auth", StringComparison.Ordinal));
        var cookieValue = setCookie.Split(';')[0];

        // Redirect the second host's fallback Data Protection key storage to an isolated
        // temp directory so the only way it can read the key is from the shared SQLite DB.
        var isolatedHomeDirectory = Directory.CreateTempSubdirectory("babytabs-dp-test-").FullName;
        var originalHome = Environment.GetEnvironmentVariable("HOME");
        HttpResponseMessage meResponse;
        try
        {
            Environment.SetEnvironmentVariable("HOME", isolatedHomeDirectory);

            await using var secondInstance = new SecondInstanceAuthApiFactory(_factory.ConnectionString);
            var secondClient = secondInstance.CreateClient();
            secondClient.DefaultRequestHeaders.Add("Cookie", cookieValue);

            meResponse = await secondClient.GetAsync("/api/v1/auth/me", TestContext.Current.CancellationToken);
        }
        finally
        {
            Environment.SetEnvironmentVariable("HOME", originalHome);
            Directory.Delete(isolatedHomeDirectory, recursive: true);
        }

        Assert.Equal(HttpStatusCode.OK, meResponse.StatusCode);
        var me = await meResponse.Content.ReadFromJsonAsync<MeResponse>(TestContext.Current.CancellationToken);
        Assert.Equal(email, me!.Email);
    }

    /// <summary>
    /// Issuing a cookie writes at least one Data Protection key row to the database.
    /// </summary>
    [Fact]
    public async Task DataProtectionKeys_Should_HaveAtLeastOneRow_When_ACookieHasBeenIssued()
    {
        var email = $"dp-row-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        _ = await client.SignInAsync(_factory, email, TestContext.Current.CancellationToken);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var keyCount = await db.DataProtectionKeys.CountAsync(TestContext.Current.CancellationToken);
        Assert.True(keyCount > 0);
    }
}

/// <summary>
/// A second host pointed at the same SQLite database, to prove a Data Protection key ring loaded
/// fresh from the database can decrypt a cookie minted by a different host instance.
/// </summary>
public sealed class SecondInstanceAuthApiFactory(string connectionString) : WebApplicationFactory<Program>
{
    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        _ = builder.UseEnvironment("Development");

        _ = builder.ConfigureAppConfiguration((context, config) =>
            _ = config.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["ConnectionStrings:Default"] = connectionString
            }));
    }
}
