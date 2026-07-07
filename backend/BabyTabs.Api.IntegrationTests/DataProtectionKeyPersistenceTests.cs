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
/// Verifies the Data Protection key ring is persisted to Postgres rather than kept per-container:
/// a cookie minted by one host instance must still authenticate against a second, independent
/// host instance backed by the same database -- the scenario that reproduces the production
/// mid-session logout (a deploy/scale-out swaps which instance serves the next request).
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

        var linkResponse = await firstClient.PostAsJsonAsync(
            "/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;

        var verifyResponse = await firstClient.PostAsJsonAsync(
            "/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);
        Assert.Equal(HttpStatusCode.OK, verifyResponse.StatusCode);

        var setCookie = verifyResponse.Headers
            .GetValues("Set-Cookie")
            .First(value => value.StartsWith("babytabs_auth", StringComparison.Ordinal));
        var cookieValue = setCookie.Split(';')[0];

        // Both WebApplicationFactory hosts run as the same OS user in this test process, so
        // ASP.NET Core's *ephemeral-fallback* key storage (~/.aspnet/DataProtection-Keys) would
        // itself be shared between them -- unlike separate Cloud Run containers, which share
        // nothing. If the DB-backed key repository were somehow not actually wired up, this
        // shared fallback could let the second host silently read a key written to disk by the
        // first host, producing a false pass that has nothing to do with Postgres.
        //
        // Rather than deleting the real, shared ~/.aspnet/DataProtection-Keys directory (which
        // would be a destructive side effect on the host machine -- it could clobber any other
        // locally-running ASP.NET Core app's own key ring), redirect *only the second host's*
        // fallback target to a private, per-test temp directory via the HOME env var that
        // Environment.SpecialFolder.UserProfile resolves from on Linux/macOS. Both
        // WebApplicationFactory hosts run in-process (TestServer), so this env var override is
        // visible to the second host's DI container without spawning a separate process. That
        // isolated directory starts empty and is never shared with the first host's real
        // fallback location (if it were ever used) or with any other locally-running app, so the
        // only way the second host can find a matching key is by reading it back from Postgres --
        // exactly what this test needs to prove.
        var isolatedHomeDirectory = Directory.CreateTempSubdirectory("babytabs-dp-test-").FullName;
        var originalHome = Environment.GetEnvironmentVariable("HOME");
        HttpResponseMessage meResponse;
        try
        {
            Environment.SetEnvironmentVariable("HOME", isolatedHomeDirectory);

            // Boot a second, independent host against the *same* database -- simulating a fresh
            // container instance picking up the next request after a deploy/scale-out.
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
    /// <remarks>
    /// Deviates from this repo's "test client-visible behavior, not internal state" convention
    /// (see backend/CLAUDE.md -&gt; dotnet-backend testing reference) by querying
    /// <see cref="AppDbContext.DataProtectionKeys"/> directly: key-ring persistence has no HTTP-
    /// observable surface of its own, so asserting on the row count is the only way to prove this
    /// mechanism works. <see cref="Me_Should_ReturnOk_When_CookieFromOneInstanceIsUsedOnAnotherInstance"/>
    /// above already covers the client-visible behavior this exists to enable.
    /// </remarks>
    [Fact]
    public async Task DataProtectionKeys_Should_HaveAtLeastOneRow_When_ACookieHasBeenIssued()
    {
        var email = $"dp-row-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();
        var linkResponse = await client.PostAsJsonAsync(
            "/api/v1/auth/request-link", new RequestLinkRequest(email), TestContext.Current.CancellationToken);
        var token = (await linkResponse.Content.ReadFromJsonAsync<RequestLinkResponse>(TestContext.Current.CancellationToken))!.Token;
        _ = await client.PostAsJsonAsync(
            "/api/v1/auth/verify", new VerifyRequest(token), TestContext.Current.CancellationToken);

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

        var keyCount = await db.DataProtectionKeys.CountAsync(TestContext.Current.CancellationToken);
        Assert.True(keyCount > 0);
    }
}

/// <summary>
/// A second host pointed at an already-running Postgres database, to prove a Data Protection
/// key ring loaded fresh from the database (not kept in-process) can decrypt a cookie minted by
/// a different host instance.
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
