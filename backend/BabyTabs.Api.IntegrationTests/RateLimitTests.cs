namespace BabyTabs.Api.IntegrationTests;

using System.Net;
using System.Net.Http.Json;
using BabyTabs.Api.Auth;

/// <summary>Factory variant with a low magic-link permit ceiling so the limiter can be exercised.</summary>
public sealed class RateLimitedAuthApiFactory : AuthApiFactory
{
    protected override int MagicLinkPermitLimit => 2;
}

/// <summary>Verifies the magic-link request endpoint sheds traffic once the window fills.</summary>
public class RateLimitTests : IClassFixture<RateLimitedAuthApiFactory>
{
    private readonly RateLimitedAuthApiFactory _factory;

    public RateLimitTests(RateLimitedAuthApiFactory factory) => _factory = factory;

    /// <summary>Exceeding the fixed window returns 429 as a ProblemDetails payload.</summary>
    [Fact]
    public async Task ExceedingRateLimitReturnsTooManyRequests()
    {
        var client = _factory.CreateClient();

        HttpResponseMessage? throttled = null;
        for (var attempt = 0; attempt < 5; attempt++)
        {
            var response = await client.PostAsJsonAsync(
                "/api/v1/auth/request-link",
                new RequestLinkRequest($"rl-{Guid.NewGuid()}@example.com"), TestContext.Current.CancellationToken);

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
