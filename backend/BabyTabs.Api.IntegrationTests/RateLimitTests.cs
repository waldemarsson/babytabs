namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;

/// <summary>Factory variant with low login permit ceilings so both limiters can be exercised.</summary>
public sealed class RateLimitedAuthApiFactory : AuthApiFactory
{
    protected override int LoginCodeRequestPermitLimit => 2;

    protected override int LoginCodeVerifyPermitLimit => 3;
}

/// <summary>Verifies both unauthenticated login endpoints shed traffic once their window fills.</summary>
public class RateLimitTests : IClassFixture<RateLimitedAuthApiFactory>
{
    private readonly RateLimitedAuthApiFactory _factory;

    public RateLimitTests(RateLimitedAuthApiFactory factory) => _factory = factory;

    /// <summary>Exceeding the fixed window on code requests returns 429.</summary>
    [Fact]
    public async Task ExceedingRateLimitReturnsTooManyRequests()
    {
        var client = _factory.CreateClient();

        HttpResponseMessage? throttled = null;
        for (var attempt = 0; attempt < 5; attempt++)
        {
            var response = await client.PostAsJsonAsync(
                "/api/v1/auth/request-code",
                new RequestCodeRequest($"rl-{Guid.NewGuid()}@example.com"), TestContext.Current.CancellationToken);

            if (response.StatusCode == HttpStatusCode.TooManyRequests)
            {
                throttled = response;
                break;
            }
        }

        Assert.NotNull(throttled);
        Assert.Equal(HttpStatusCode.TooManyRequests, throttled.StatusCode);
    }

    /// <summary>
    /// Verification is throttled too. Without this, the per-code attempt cap could be sidestepped
    /// by requesting codes for many addresses and guessing across all of them.
    /// </summary>
    [Fact]
    public async Task Verify_Should_ReturnTooManyRequests_When_WindowIsExceeded()
    {
        var client = _factory.CreateClient();

        HttpResponseMessage? throttled = null;
        for (var attempt = 0; attempt < 6; attempt++)
        {
            var response = await client.PostAsJsonAsync(
                "/api/v1/auth/verify",
                new VerifyRequest($"rl-verify-{Guid.NewGuid()}@example.com", "123456"),
                TestContext.Current.CancellationToken);

            if (response.StatusCode == HttpStatusCode.TooManyRequests)
            {
                throttled = response;
                break;
            }
        }

        Assert.NotNull(throttled);
        Assert.Equal(HttpStatusCode.TooManyRequests, throttled.StatusCode);
    }
}

/// <summary>
/// Factory variant with a tight request ceiling but a generous verify ceiling, so exhausting one
/// budget can be observed without the other being near its own limit.
/// </summary>
public sealed class SplitBudgetAuthApiFactory : AuthApiFactory
{
    protected override int LoginCodeRequestPermitLimit => 2;
}

/// <summary>
/// Lives in its own class — and therefore on its own factory — because the fixed windows are 60
/// seconds long and every test sharing a factory shares their state.
/// </summary>
public class RateLimitPartitioningTests : IClassFixture<SplitBudgetAuthApiFactory>
{
    private readonly SplitBudgetAuthApiFactory _factory;

    public RateLimitPartitioningTests(SplitBudgetAuthApiFactory factory) => _factory = factory;

    /// <summary>
    /// The two limiters hold separate budgets: exhausting the request window must not also lock
    /// the user out of typing the code they already received. Both key on the same client IP, so
    /// this is what holds the framework to scoping partitions per policy.
    /// </summary>
    [Fact]
    public async Task Limiters_Should_NotShareABudget()
    {
        var client = _factory.CreateClient();

        // Burn the request window well past its ceiling of 2.
        for (var attempt = 0; attempt < 4; attempt++)
        {
            _ = await client.PostAsJsonAsync(
                "/api/v1/auth/request-code",
                new RequestCodeRequest($"rl-split-{Guid.NewGuid()}@example.com"),
                TestContext.Current.CancellationToken);
        }

        var verify = await client.PostAsJsonAsync(
            "/api/v1/auth/verify",
            new VerifyRequest($"rl-split-{Guid.NewGuid()}@example.com", "123456"),
            TestContext.Current.CancellationToken);

        Assert.NotEqual(HttpStatusCode.TooManyRequests, verify.StatusCode);
    }
}

/// <summary>
/// Factory variant with a tight per-address ceiling and generous per-IP ceilings, so the mailbox
/// limiter is the only one that can fire.
/// </summary>
public sealed class AddressLimitedAuthApiFactory : AuthApiFactory
{
    protected override int LoginCodeAddressPermitLimit => 2;
}

/// <summary>Verifies one mailbox cannot be flooded with codes, however many clients ask.</summary>
public class LoginCodeAddressRateLimitTests : IClassFixture<AddressLimitedAuthApiFactory>
{
    private readonly AddressLimitedAuthApiFactory _factory;

    public LoginCodeAddressRateLimitTests(AddressLimitedAuthApiFactory factory) => _factory = factory;

    /// <summary>
    /// Past the ceiling the address stops receiving mail. The per-IP limiter cannot substitute for
    /// this: an attacker with a pool of source addresses gets a fresh per-IP budget from each.
    /// </summary>
    [Fact]
    public async Task RequestCode_Should_ReturnTooManyRequests_When_OneAddressIsOverItsBudget()
    {
        var email = $"rl-address-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        for (var attempt = 0; attempt < 2; attempt++)
        {
            var allowed = await RequestAsync(client, email);
            Assert.Equal(HttpStatusCode.OK, allowed.StatusCode);
        }

        var throttled = await RequestAsync(client, email);

        Assert.Equal(HttpStatusCode.TooManyRequests, throttled.StatusCode);
        Assert.Equal(2, _factory.Emails.Messages.Count(m => m.To == email));
    }

    /// <summary>
    /// The budget is per address, not global: one address hitting its ceiling must not stop
    /// everyone else signing in from the same instance.
    /// </summary>
    [Fact]
    public async Task RequestCode_Should_StillServeOtherAddresses_When_OneIsOverItsBudget()
    {
        var flooded = $"rl-flooded-{Guid.NewGuid()}@example.com";
        var bystander = $"rl-bystander-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        for (var attempt = 0; attempt < 3; attempt++)
        {
            _ = await RequestAsync(client, flooded);
        }

        var response = await RequestAsync(client, bystander);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    /// <summary>
    /// Casing is not a way around the cap — the limiter keys on the same normalized address the
    /// account itself is stored under.
    /// </summary>
    [Fact]
    public async Task RequestCode_Should_CountCasingVariantsAsOneAddress()
    {
        var email = $"rl-casing-{Guid.NewGuid()}@example.com";
        var client = _factory.CreateClient();

        _ = await RequestAsync(client, email);
        _ = await RequestAsync(client, email.ToUpperInvariant());

        var throttled = await RequestAsync(client, $"  {email}  ");

        Assert.Equal(HttpStatusCode.TooManyRequests, throttled.StatusCode);
    }

    private static Task<HttpResponseMessage> RequestAsync(HttpClient client, string email) =>
        client.PostAsJsonAsync(
            "/api/v1/auth/request-code",
            new RequestCodeRequest(email),
            TestContext.Current.CancellationToken);
}
